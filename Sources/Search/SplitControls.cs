using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private sealed record PaneToolbar(Tab Tab, Button Back, Button Forward, Button Reload, Button Address)
    {
        internal NavigationState? Navigation;
    }
    private sealed record SplitDrag(GridSplitter Divider, SplitShape Shape, SplitSeam Seam, double Origin, double[] Start)
    {
        internal double[] Widths = Start;
        internal bool Snapped = Math.Abs(Start[Seam.Index] - Start[Seam.Index + 1]) < .01;
    }

    private readonly Dictionary<Guid, PaneToolbar> paneToolbars = [];
    private readonly Dictionary<Guid, Border> splitCapsules = [];
    private readonly Dictionary<Guid, (Tab Tab, Border Surface, TextBlock Host)> splitIdentities = [];
    private static readonly ControlTemplate splitDividerUpright = SplitDividerTemplate(true);
    private static readonly ControlTemplate splitDividerAcross = SplitDividerTemplate(false);
    private SplitDrag? splitDrag;
    private Guid? soloSplitPane;
    private Guid? hoveredSplitPane;
    private Canvas? splitCanvas;

    private bool PaneToolbarsShown => !little && Prefs.PaneToolbarsFor(browser.Space.Panes.Count);
    private Button? PaneAddressAnchor => peek == null && Active is { } tab && PaneToolbarsShown
        ? paneToolbars.GetValueOrDefault(tab.Id)?.Address : null;

    private void ClearPaneToolbars()
    {
        CancelSplitResize(refresh: false);
        soloSplitPane = null;
        hoveredSplitPane = null;
        splitCanvas = null;
        RegisterSplitStageDrop();
        paneToolbars.Clear();
        splitCapsules.Clear();
        splitIdentities.Clear();
    }

    private FrameworkElement SplitPaneHost(Tab tab, Border border, int index, int count)
    {
        if (count < 2) return border;
        // The original border still owns only the document. Its home view,
        // zoom transform, preview and Find coordinates remain page-relative.
        var host = new Grid { ClipToBounds = true, Tag = tab.Id };
        host.Children.Add(border);
        if (tab.Url == Address.Blank && border.Child is Grid home) AddSplitOpenTabs(tab, home);
        var name = Design.Text("", "Muted", 11.5);
        name.VerticalAlignment = VerticalAlignment.Center;
        var identity = new Border
        {
            Child = name, Padding = new Thickness(10, 0, 10, 0), Margin = new Thickness(10),
            Height = 22, CornerRadius = new CornerRadius(11), BorderThickness = new Thickness(1),
            HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top,
            IsHitTestVisible = false, Visibility = Visibility.Collapsed
        };
        Design.Use(identity, Border.BackgroundProperty, "Ground");
        Design.Use(identity, Border.BorderBrushProperty, "Hairline");
        splitIdentities[tab.Id] = (tab, identity, name);
        host.Children.Add(identity);
        host.MouseEnter += (_, _) => HoverSplitPane(tab);
        host.MouseLeave += (_, _) => HoverSplitPane(null);
        host.PreviewMouseMove += (_, args) =>
        {
            if (args.LeftButton == MouseButtonState.Released && hoveredSplitPane != tab.Id) HoverSplitPane(tab);
        };
        if (PaneToolbarsShown)
        {
            host.RowDefinitions.Add(new RowDefinition { Height = new GridLength(40) });
            host.RowDefinitions.Add(new RowDefinition());
            Grid.SetRow(border, 1);
            Grid.SetRow(identity, 1);
            host.Children.Add(MakePaneToolbar(tab));
        }
        else if (Prefs.SplitControls)
        {
            var capsule = MakeSplitCapsule(tab, index, count);
            splitCapsules[tab.Id] = capsule;
            host.Children.Add(capsule);
        }
        if (!Prefs.DrawPageCard(top, barHidden, fullScreen)) return host;
        var card = new CardEdge { Child = host, Tag = tab.Id };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        card.SetCard(Design.CardRadius, softShadow: true);
        return card;
    }

    internal void HoverSplitPane(Tab? tab)
    {
        hoveredSplitPane = tab?.Id;
        foreach (var (id, capsule) in splitCapsules)
            capsule.Visibility = soloSplitPane == null && hoveredSplitPane == id && PageSelection == null && peek == null &&
                overlay.Visibility != Visibility.Visible ? Visibility.Visible : Visibility.Collapsed;
        RefreshSplitIdentities();
    }

    private void RefreshSplitIdentities()
    {
        foreach (var (tab, surface, name) in splitIdentities.Values)
        {
            if (soloSplitPane == null && tab != Active && (hoveredSplitPane == tab.Id || RestingFolded) &&
                Uri.TryCreate(tab.Url, UriKind.Absolute, out var url) && url.Host.Length > 0)
            {
                name.Text = url.IdnHost.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? url.IdnHost[4..] : url.IdnHost;
                surface.Visibility = Visibility.Visible;
            }
            else surface.Visibility = Visibility.Collapsed;
        }
    }

    private void AddSplitOpenTabs(Tab blank, Grid home)
    {
        if (home.Tag is not Button field) return;
        var candidates = browser.Space.Tabs.Where(tab => tab.Private == blank.Private && tab.Url != Address.Blank &&
                !Address.IsInternal(tab.Url) && !browser.Space.Panes.Contains(tab.Id))
            .OrderByDescending(tab => tab.LastUsed).Take(6).ToArray();
        if (candidates.Length == 0) return;
        var list = new StackPanel();
        var label = Design.Text("Or bring in an open tab", "Muted", 11.5);
        label.Margin = new Thickness(10, 0, 10, 4);
        list.Children.Add(label);
        foreach (var tab in candidates)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal };
            row.Children.Add(MakeTabBadge(tab));
            var name = Design.Text(tab.Label, "Ink", 12.5);
            name.Margin = new Thickness(8, 0, 0, 0);
            row.Children.Add(name);
            var item = Design.Button(row, "Bring " + tab.Label + " into Split View", () =>
            {
                if (!browser.FillSplitPane(blank, tab)) return;
                DismissOverlay();
                ReleasePage(blank);
                Draw();
                ActivePage?.FocusPage();
                app.Dirty();
            });
            item.HorizontalContentAlignment = HorizontalAlignment.Left;
            item.MinHeight = 28;
            item.Padding = new Thickness(10, 0, 10, 0);
            item.Tag = new CornerRadius(8);
            list.Children.Add(item);
        }
        var scroll = new ScrollViewer
        {
            Content = list, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, VerticalAlignment = VerticalAlignment.Top,
            HorizontalAlignment = HorizontalAlignment.Center
        };
        home.Children.Add(scroll);
        var sites = home.Children.OfType<SitesPanel>().FirstOrDefault();
        void Place()
        {
            var top = Math.Max(home.ActualHeight / 2 + 10, field.Margin.Top + field.ActualHeight + 10);
            if (sites is { IsVisible: true } && sites.ActualHeight > 0)
                top = Math.Max(top, sites.Margin.Top + sites.ActualHeight + 10);
            scroll.Width = field.Width;
            scroll.Margin = new Thickness(0, top, 0, 0);
            scroll.MaxHeight = Math.Max(0, home.ActualHeight - top - 8);
            scroll.Visibility = field.IsVisible && blank.Draft.Length == 0 && scroll.MaxHeight >= 32
                ? Visibility.Visible : Visibility.Collapsed;
        }
        home.SizeChanged += (_, _) => Place();
        field.IsVisibleChanged += (_, _) => Place();
        if (sites != null) sites.SizeChanged += (_, _) => Place();
        Place();
    }

    private Border MakeSplitCapsule(Tab tab, int index, int count)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        void Add(string glyph, string title, Action run, bool enabled = true)
        {
            var button = Design.Button(Design.Icon(glyph, "Ink", 11), title, run);
            button.Width = button.Height = button.MinHeight = 26;
            button.Padding = new Thickness(0);
            button.Margin = new Thickness(row.Children.Count > 0 ? 2 : 0, 0, 0, 0);
            button.Tag = new CornerRadius(13);
            button.IsEnabled = enabled;
            row.Children.Add(button);
        }
        Add("\uE76B", "Move Left", () => ChangeSplit(() => browser.MoveInSplit(tab, -1)), index > 0);
        Add("\uE76C", "Move Right", () => ChangeSplit(() => browser.MoveInSplit(tab, 1)), index + 1 < count);
        Add("\uE8A7", "Remove from Split View", () => ChangeSplit(() => browser.LeaveSplit(tab)));
        Add("\uE711", "Close Tab", () => CloseSplitPane(tab));
        var pill = new Border
        {
            Child = row, CornerRadius = new CornerRadius(16), BorderThickness = new Thickness(1),
            Padding = new Thickness(3, 1, 3, 1), Margin = new Thickness(0, 8, 0, 0),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top,
            Visibility = Visibility.Collapsed, Effect = new System.Windows.Media.Effects.DropShadowEffect
                { BlurRadius = 6, ShadowDepth = 2, Opacity = .12 }
        };
        AutomationProperties.SetAutomationId(pill, "SplitControls-" + tab.Id);
        Design.Use(pill, Border.BackgroundProperty, "Ground");
        Design.Use(pill, Border.BorderBrushProperty, "Hairline");
        return pill;
    }

    private FrameworkElement MakePaneToolbar(Tab tab)
    {
        var bar = new DockPanel { LastChildFill = true, Margin = new Thickness(8, 0, 8, 0) };
        Button ActionButton(FrameworkElement icon, string label, Action run, Dock side)
        {
            var button = Design.Button(icon, label, run);
            button.Width = button.Height = button.MinHeight = 26;
            button.Padding = new Thickness(0);
            DockPanel.SetDock(button, side);
            bar.Children.Add(button);
            return button;
        }
        var close = ActionButton(Design.Icon("\uE711"), "Close Tab", () => CloseSplitPane(tab), Dock.Right);
        close.Margin = new Thickness(6, 0, 0, 0);
        var back = ActionButton(Symbols.Draw("chevron.left", size: 14), "Back", () => StepPane(tab, back: true), Dock.Left);
        var forward = ActionButton(Symbols.Draw("chevron.right", size: 14), "Forward", () => StepPane(tab, back: false), Dock.Left);
        var reload = ActionButton(Symbols.Draw("arrow.clockwise", size: 14), "Reload", () => PressReload(tab), Dock.Left);
        reload.Margin = new Thickness(0, 0, 6, 0);
        ContextMenuService.SetShowOnDisabled(reload, true);
        var field = MakeRestingAddress(pane: tab);
        AutomationProperties.SetAutomationId(field, "PaneAddress-" + tab.Id);
        bar.Children.Add(field);
        paneToolbars[tab.Id] = new(tab, back, forward, reload, field);
        bar.SizeChanged += (_, args) =>
        {
            // Leave room for the address and close action even in a narrow
            // four-way split. The navigation menu remains available there.
            forward.Visibility = Prefs.ShowForward && args.NewSize.Width >= 170 ? Visibility.Visible : Visibility.Collapsed;
            back.Visibility = Prefs.ShowBack && args.NewSize.Width >= 144 ? Visibility.Visible : Visibility.Collapsed;
            reload.Visibility = Prefs.ShowReload && args.NewSize.Width >= 110 ? Visibility.Visible : Visibility.Collapsed;
        };
        var strip = new Border { Child = bar, BorderThickness = new Thickness(0, 0, 0, 1) };
        AutomationProperties.SetAutomationId(strip, "PaneToolbar-" + tab.Id);
        Design.Use(strip, Border.BackgroundProperty, "Ground");
        Design.Use(strip, Border.BorderBrushProperty, "Hairline");
        AttachPageTint(strip, tab);
        return strip;
    }

    private void StepPane(Tab tab, bool back)
    {
        var nav = NavigationFor(tab);
        if (!browser.Space.Panes.Contains(tab.Id) || !(back ? nav.Back : nav.Forward)) return;
        FocusPane(tab);
        _ = StepPage(back, peek ?? ActivePage);
    }

    private void RefreshPaneToolbars()
    {
        RefreshSplitIdentities();
        RefreshPaneNavigation();
        foreach (var row in paneToolbars.Values) RefreshRestingAddress(row.Address);
    }

    private void RefreshPaneNavigation()
    {
        foreach (var row in paneToolbars.Values)
        {
            var tab = row.Tab;
            var nav = NavigationFor(tab);
            if (row.Navigation == nav) continue;
            row.Navigation = nav;
            SetNavigationEnabled(row.Back, nav.Back);
            SetNavigationEnabled(row.Forward, nav.Forward);
            SetNavigationEnabled(row.Reload, nav.ReloadEnabled);
            var title = nav.Loading ? "Stop loading" : "Reload";
            row.Reload.ToolTip = title;
            row.Reload.Content = Symbols.Draw(nav.Loading ? "xmark" : "arrow.clockwise", size: 14);
            AutomationProperties.SetName(row.Reload, title);
            row.Reload.ContextMenu = MakeReloadMenu(nav, tab);

            var commands = new List<(string Name, Action? Run)>();
            if (Prefs.ShowBack && nav.Back) commands.Add(("Back", () => StepPane(tab, back: true)));
            if (Prefs.ShowForward && nav.Forward) commands.Add(("Forward", () => StepPane(tab, back: false)));
            if (Prefs.ShowReload)
            {
                if (nav.Loading && nav.ReloadEnabled) commands.Add(("Stop loading", () => PressReload(tab)));
                if (!nav.Loading) commands.AddRange(ReloadMenuCommands(nav.ReloadEnabled, nav.FromOrigin, tab));
            }
            commands.Add(("Copy address", () => CopyTabAddresses(tab)));
            row.Address.ContextMenu = Design.Menu(commands);
        }
    }

    private void CloseSplitPane(Tab tab)
    {
        if (browser.Space.Tabs.Contains(tab) && !PutAway(tab)) CloseTab(tab, single: true);
    }

    private void ChangeSplit(Func<bool> change)
    {
        if (!change()) return;
        Draw();
        app.Dirty();
    }

    private void AddSplitTabMenu(ContextMenu menu, Tab tab)
    {
        var count = browser.SplitSelectionCount(tab);
        if (count > 1)
        {
            var command = new MenuItem { Header = $"Open {count} Tabs in Split View" };
            command.Click += (_, _) => ChangeSplit(() => browser.SplitSelection(tab));
            menu.Items.Insert(0, command);
        }
        if (tab.IsPin || browser.Space.Splits.Find(group => group.Contains(tab.Id)) is not { } split) return;
        var index = split.IndexOf(tab.Id);
        var place = Math.Max(0, menu.Items.Count - 1);
        void Add(string title, bool enabled, Action action)
        {
            var item = new MenuItem { Header = title, IsEnabled = enabled };
            item.Click += (_, _) => action();
            menu.Items.Insert(place++, item);
        }
        Add("Move Left", index > 0, () => ChangeSplit(() => browser.MoveInSplit(tab, -1)));
        Add("Move Right", index + 1 < split.Count, () => ChangeSplit(() => browser.MoveInSplit(tab, 1)));
        Add("Remove from Split View", true, () => ChangeSplit(() => browser.LeaveSplit(tab)));
    }

    private bool SplitPaneIsVisible(Guid id) => soloSplitPane is { } solo ? solo == id : browser.Space.Panes.Contains(id);

    private void RefreshSplitStage(bool syncPages = false)
    {
        var panes = browser.Space.Panes;
        if (panes.Count > 1)
        {
            if (splitCanvas == null && stage.Children.Count == panes.Count * 2 - 1)
            {
                var children = stage.Children.OfType<FrameworkElement>().ToArray();
                stage.Children.Clear();
                stage.ColumnDefinitions.Clear();
                splitCanvas = new Canvas { Background = Brushes.Transparent };
                foreach (var child in children) splitCanvas.Children.Add(child);
                stage.Children.Add(splitCanvas);
            }
            if (splitCanvas is { } canvas && canvas.Children.Count == panes.Count * 2 - 1)
            {
                var width = stage.ActualWidth;
                var height = stage.ActualHeight;
                var shape = ActiveSplitShape();
                var solo = shape.Fits(width, height) ? null : Active?.Id;
                var soloChanged = soloSplitPane != solo;
                syncPages |= soloChanged;
                soloSplitPane = solo;
                var geometry = shape.Geometry(width, height);
                for (var index = 0; index < canvas.Children.Count; index++)
                {
                    var element = (FrameworkElement)canvas.Children[index];
                    var divider = index % 2 != 0;
                    var visible = solo == null || !divider && panes[index / 2] == solo;
                    element.Visibility = visible ? Visibility.Visible : Visibility.Collapsed;
                    if (!visible) continue;
                    var frame = solo != null ? new SplitFrame(0, 0, width, height)
                        : divider ? geometry.Seams[index / 2].Frame : geometry.Pages[index / 2];
                    PlaceSplitElement(element, frame);
                }
                if (soloChanged) HoverSplitPane(null);
            }
        }
        if (syncPages)
            foreach (var (id, target) in web) target.SetVisible(SplitPaneIsVisible(id));
    }

    private SplitShape ActiveSplitShape() => splitDrag is { } drag
        ? drag.Shape.Resize(drag.Seam, drag.Widths) : browser.Space.ShapeFor(browser.Space.Panes);

    private static void PlaceSplitElement(FrameworkElement element, SplitFrame frame)
    {
        Canvas.SetLeft(element, frame.X);
        Canvas.SetTop(element, frame.Y);
        element.Width = frame.Width;
        element.Height = frame.Height;
    }

    private bool CancelSplitResize(bool refresh = true)
    {
        if (splitDrag is not { } drag) return false;
        splitDrag = null;
        if (drag.Divider.IsMouseCaptured) drag.Divider.ReleaseMouseCapture();
        if (refresh) RefreshSplitStage();
        return true;
    }

    private void CommitSplitSize(SplitShape shape)
    {
        if (browser.ResizeSplit(shape)) app.Dirty();
        RefreshSplitStage();
    }

    internal bool UndoSplitSize()
    {
        if (!browser.UndoSplitSize()) return false;
        RefreshSplitStage();
        Status("Size undone");
        app.Dirty();
        return true;
    }

    internal bool UndoSplitChange()
    {
        if (browser.UndoSplitEdit() is not { } removed) return UndoSplitSize();
        DismissOverlay();
        foreach (var tab in removed) ReleasePage(tab);
        Draw();
        ActivePage?.FocusPage();
        Status("Split undone");
        app.Dirty();
        return true;
    }

    private bool TakeSplitUndo()
    {
        if (peek != null || ActivePage?.View.IsKeyboardFocusWithin == true) return false;
        if (address is { IsKeyboardFocusWithin: true, Text.Length: 0, CanUndo: false } && browser.CanUndoNewSplitPane)
            return UndoSplitChange();
        return overlay.Visibility != Visibility.Visible &&
            Keyboard.FocusedElement is not (TextBoxBase or PasswordBox) && UndoSplitChange();
    }

    private GridSplitter MakeSplitDivider(int index)
    {
        SplitShape Shape() => browser.Space.ShapeFor(browser.Space.Panes);
        var seam = Shape().Geometry(2000, 1200).Seams[index];
        var upright = seam.Upright;
        var divider = new GridSplitter
        {
            Cursor = upright ? Cursors.SizeWE : Cursors.SizeNS,
            ResizeDirection = upright ? GridResizeDirection.Columns : GridResizeDirection.Rows,
            ResizeBehavior = GridResizeBehavior.PreviousAndNext, Background = Brushes.Transparent,
            Template = upright ? splitDividerUpright : splitDividerAcross
        };
        if (!Prefs.DrawPageCard(top, barHidden, fullScreen)) Design.Use(divider, Control.BorderBrushProperty, "Hairline");
        AutomationProperties.SetName(divider, "Resize split pages");
        AutomationProperties.SetHelpText(divider, upright
            ? "Use Left and Right to resize. Press Home to make the two sides equal."
            : "Use Up and Down to resize. Press Home to make the two sides equal.");
        var least = upright ? SplitLayout.MinimumPaneWidth : SplitLayout.MinimumPaneHeight;
        double[] Widths(SplitShape shape)
        {
            var shares = shape.SharesAt(seam);
            var room = (upright ? stage.ActualWidth : stage.ActualHeight) - (shares.Count - 1) * SplitLayout.Gutter;
            return SplitLayout.VisibleWidths(shares, room, least);
        }
        double Position(MouseEventArgs args) => upright ? args.GetPosition(stage).X : args.GetPosition(stage).Y;
        void EvenNeighbours()
        {
            var shape = Shape();
            CommitSplitSize(shape.Resize(seam, SplitLayout.EvenNeighbours(shape.SharesAt(seam), seam.Index)));
        }
        void ClosePages()
        {
            var members = browser.Space.Panes.Select(id => browser.Space.Tabs.Find(tab => tab.Id == id)).OfType<Tab>().ToArray();
            if (members.Length < 2 || !members.All(CanCloseDocument)) return;
            browser.CloseTogether(() =>
            {
                foreach (var tab in members.OrderBy(tab => tab == Active))
                    if (!closed) CloseSplitPane(tab);
            }, TabCloseAction.Selected);
        }

        divider.PreviewMouseDown += (_, args) =>
        {
            if (args.ChangedButton != MouseButton.Left) return;
            args.Handled = true;
            if (args.ClickCount == 2) { EvenNeighbours(); return; }
            if (!divider.CaptureMouse()) return;
            var shape = Shape();
            splitDrag = new(divider, shape, seam, Position(args), Widths(shape));
            HoverSplitPane(null);
        };
        divider.PreviewMouseMove += (_, args) =>
        {
            if (splitDrag is not { } drag || drag.Divider != divider) return;
            var delta = Position(args) - drag.Origin;
            var widths = SplitLayout.ResizeNeighbours(drag.Start, seam.Index, delta, snap: true, ref drag.Snapped, least);
            if (Math.Abs(widths[seam.Index] - drag.Widths[seam.Index]) < .01) return;
            drag.Widths = widths;
            RefreshSplitStage();
            args.Handled = true;
        };
        divider.PreviewMouseUp += (_, args) =>
        {
            if (args.ChangedButton != MouseButton.Left || splitDrag is not { } drag || drag.Divider != divider) return;
            splitDrag = null;
            divider.ReleaseMouseCapture();
            if (Math.Abs(drag.Widths[seam.Index] - drag.Start[seam.Index]) >= .01)
                CommitSplitSize(drag.Shape.Resize(seam, drag.Widths));
            else RefreshSplitStage();
            args.Handled = true;
        };
        divider.LostMouseCapture += (_, _) =>
        {
            if (splitDrag?.Divider == divider) CancelSplitResize();
        };
        divider.PreviewKeyDown += (_, args) =>
        {
            var earlier = upright ? Key.Left : Key.Up;
            var later = upright ? Key.Right : Key.Down;
            if (args.Key != Key.Home && args.Key != earlier && args.Key != later) return;
            args.Handled = true;
            if (Keyboard.Modifiers != ModifierKeys.None) return;
            if (args.Key == Key.Home) EvenNeighbours();
            else
            {
                var shape = Shape();
                var widths = Widths(shape);
                var step = (widths[seam.Index] + widths[seam.Index + 1]) * .05;
                var snapped = false;
                var next = SplitLayout.ResizeNeighbours(widths, seam.Index, args.Key == earlier ? -step : step,
                    snap: false, ref snapped, least);
                if (Math.Abs(next[seam.Index] - widths[seam.Index]) >= .01) CommitSplitSize(shape.Resize(seam, next));
            }
        };
        divider.ContextMenu = Design.Menu([
            ("Swap Pages", () => ChangeSplit(() => Active != null && browser.SwapSplit(Active))),
            ("Even Out", () => CommitSplitSize(Shape().EvenOut())),
            ("Undo Resize", () => UndoSplitSize()),
            ("Separate Split Tabs", () => ChangeSplit(() => Active != null && browser.SeparateSplit(Active))),
            (browser.Space.Panes.Count == 2 ? "Close Both" : "Close All", ClosePages)
        ]);
        var undo = divider.ContextMenu.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Undo Resize"));
        divider.ContextMenu.Opened += (_, _) => undo.IsEnabled = browser.CanUndoSplitSize;
        return divider;
    }

    private static ControlTemplate SplitDividerTemplate(bool upright)
    {
        var surface = new FrameworkElementFactory(typeof(Grid));
        surface.SetValue(Panel.BackgroundProperty, Brushes.Transparent);
        surface.SetValue(UIElement.ClipToBoundsProperty, true);
        var seam = new FrameworkElementFactory(typeof(Border));
        var thickness = upright ? FrameworkElement.WidthProperty : FrameworkElement.HeightProperty;
        var length = upright ? FrameworkElement.HeightProperty : FrameworkElement.WidthProperty;
        seam.SetValue(thickness, 1d);
        if (upright) seam.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        else seam.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        seam.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BorderBrushProperty));
        surface.AppendChild(seam);
        var grip = new FrameworkElementFactory(typeof(Border), "Grip");
        grip.SetValue(thickness, 4d);
        grip.SetValue(length, 28d);
        grip.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        grip.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        grip.SetValue(Border.CornerRadiusProperty, new CornerRadius(2));
        grip.SetResourceReference(Border.BackgroundProperty, "Faint");
        surface.AppendChild(grip);
        var template = new ControlTemplate(typeof(GridSplitter)) { VisualTree = surface };
        foreach (var property in new[] { IsMouseOverProperty, IsMouseCapturedProperty, IsKeyboardFocusedProperty })
        {
            var lit = new Trigger { Property = property, Value = true };
            lit.Setters.Add(new Setter(length, 40d, "Grip"));
            lit.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("Muted"), "Grip"));
            template.Triggers.Add(lit);
        }
        return template;
    }
}

internal sealed partial class TabPage
{
    internal const string SplitSizeUndoKey = """
        listen('keydown', e => {
          if (!e.isTrusted || e.defaultPrevented || e.isComposing || e.repeat || !e.ctrlKey ||
              e.shiftKey || e.altKey || e.metaKey || e.key.toLowerCase() !== 'z' || document.designMode === 'on' ||
              e.composedPath().some(el => el.isContentEditable ||
                /^(INPUT|TEXTAREA|SELECT|IFRAME)$/.test(el.tagName ?? '') || el.getAttribute?.('role') === 'textbox')) return;
          const revision = input.revision;
          setTimeout(() => {
            if (!e.defaultPrevented && input.revision === revision) postCommand({key: 'undoSplitSize', revision});
          }, 0);
        }, false);
        """;
}
