using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private sealed record PaneToolbar(Tab Tab, Button Back, Button Forward, Button Reload, Button Address);
    private sealed record SplitDrag(GridSplitter Divider, int Index, double Origin, double[] Start)
    {
        internal double[] Widths = Start;
        internal bool Snapped = Math.Abs(Start[Index] - Start[Index + 1]) < .01;
    }

    private readonly Dictionary<Guid, PaneToolbar> paneToolbars = [];
    private readonly Dictionary<Guid, Border> splitCapsules = [];
    private static readonly ControlTemplate splitDividerTemplate = SplitDividerTemplate();
    private SplitDrag? splitDrag;
    private Guid? soloSplitPane;

    private bool PaneToolbarsShown => !little && Prefs.PaneToolbarsFor(browser.Space.Panes.Count);
    private Button? PaneAddressAnchor => peek == null && Active is { } tab && PaneToolbarsShown
        ? paneToolbars.GetValueOrDefault(tab.Id)?.Address : null;

    private void ClearPaneToolbars()
    {
        CancelSplitResize();
        soloSplitPane = null;
        paneToolbars.Clear();
        splitCapsules.Clear();
    }

    private FrameworkElement SplitPaneHost(Tab tab, Border border, int index, int count)
    {
        if (count < 2 || !PaneToolbarsShown && !Prefs.SplitControls) return border;
        // The original border still owns only the document. Its home view,
        // zoom transform, preview and Find coordinates remain page-relative.
        var host = new Grid { ClipToBounds = true };
        host.Children.Add(border);
        if (PaneToolbarsShown)
        {
            host.RowDefinitions.Add(new RowDefinition { Height = new GridLength(40) });
            host.RowDefinitions.Add(new RowDefinition());
            Grid.SetRow(border, 1);
            host.Children.Add(MakePaneToolbar(tab));
        }
        else
        {
            var capsule = MakeSplitCapsule(tab, index, count);
            splitCapsules[tab.Id] = capsule;
            host.Children.Add(capsule);
            host.MouseEnter += (_, _) => HoverSplitPane(tab);
            host.MouseLeave += (_, _) => HoverSplitPane(null);
            host.PreviewDragOver += (_, _) => HoverSplitPane(null);
            host.PreviewMouseMove += (_, args) =>
            {
                if (args.LeftButton == MouseButtonState.Released && !capsule.IsVisible) HoverSplitPane(tab);
            };
        }
        return host;
    }

    internal void HoverSplitPane(Tab? tab)
    {
        foreach (var (id, capsule) in splitCapsules)
            capsule.Visibility = tab?.Id == id && PageSelection == null && peek == null &&
                overlay.Visibility != Visibility.Visible ? Visibility.Visible : Visibility.Collapsed;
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
        void Run(string command)
        {
            if (!browser.Space.Panes.Contains(tab.Id)) return;
            FocusPane(tab);
            if (command == "reload" && (ActivePage?.Loading == true || MarkdownOpening)) StopLoading();
            else ExecuteCommand(command);
        }

        Button ActionButton(string glyph, string label, Action run, Dock side)
        {
            var button = Design.Button(Design.Icon(glyph, "Muted", 12), label, run);
            button.Width = button.Height = button.MinHeight = 26;
            button.Padding = new Thickness(0);
            DockPanel.SetDock(button, side);
            bar.Children.Add(button);
            return button;
        }
        var close = ActionButton("\uE711", "Close Tab", () => CloseSplitPane(tab), Dock.Right);
        close.Margin = new Thickness(6, 0, 0, 0);
        var back = ActionButton("\uE72B", "Back", () => Run("back"), Dock.Left);
        var forward = ActionButton("\uE72A", "Forward", () => Run("forward"), Dock.Left);
        var reload = ActionButton("\uE72C", "Reload", () => Run("reload"), Dock.Left);
        reload.Margin = new Thickness(0, 0, 6, 0);
        reload.ContextMenu = Design.Menu([("Reload from origin", () => Run("reloadOrigin"))]);
        var field = MakeRestingAddress(pane: tab);
        AutomationProperties.SetAutomationId(field, "PaneAddress-" + tab.Id);
        bar.Children.Add(field);
        paneToolbars[tab.Id] = new(tab, back, forward, reload, field);
        bar.SizeChanged += (_, args) =>
        {
            // Leave room for the address and close action even in a narrow
            // four-way split. The navigation menu remains available there.
            forward.Visibility = args.NewSize.Width >= 170 ? Visibility.Visible : Visibility.Collapsed;
            back.Visibility = args.NewSize.Width >= 144 ? Visibility.Visible : Visibility.Collapsed;
            reload.Visibility = args.NewSize.Width >= 110 ? Visibility.Visible : Visibility.Collapsed;
        };
        field.ContextMenu = Design.Menu([
            ("Back", () => Run("back")), ("Forward", () => Run("forward")),
            ("Reload", () => Run("reload")), ("Copy address", () => CopyTabAddresses(tab))
        ]);
        var strip = new Border { Child = bar, BorderThickness = new Thickness(0, 0, 0, 1) };
        AutomationProperties.SetAutomationId(strip, "PaneToolbar-" + tab.Id);
        Design.Use(strip, Border.BackgroundProperty, "Ground");
        Design.Use(strip, Border.BorderBrushProperty, "Hairline");
        AttachPageTint(strip, tab);
        return strip;
    }

    private void RefreshPaneToolbars()
    {
        foreach (var row in paneToolbars.Values)
        {
            var tab = row.Tab;
            var target = web.GetValueOrDefault(tab.Id);
            markdownStates.TryGetValue(tab, out var history);
            row.Back.IsEnabled = target?.Core?.CanGoBack == true || history?.Steps(true).Count > 0;
            row.Forward.IsEnabled = target?.Core?.CanGoForward == true || history?.Steps(false).Count > 0;
            var busy = target?.Loading == true || tab == Active && MarkdownOpening;
            var title = busy ? "Stop loading" : "Reload";
            if (!Equals(row.Reload.ToolTip, title))
            {
                row.Reload.ToolTip = title;
                row.Reload.Content = Design.Icon(busy ? "\uE711" : "\uE72C", "Muted", 12);
                AutomationProperties.SetName(row.Reload, title);
            }
            RefreshRestingAddress(row.Address);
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
        if (panes.Count * 2 - 1 == stage.ColumnDefinitions.Count)
        {
            var minimum = panes.Count * SplitLayout.MinimumPaneWidth + (panes.Count - 1) * SplitLayout.Gutter;
            var solo = panes.Count > 1 && stage.ActualWidth > 0 && stage.ActualWidth < minimum ? Active?.Id : null;
            syncPages |= soloSplitPane != solo;
            soloSplitPane = solo;
            var shares = panes.Select(browser.Space.PaneShare).ToArray();
            var room = stage.ActualWidth - (panes.Count - 1) * SplitLayout.Gutter;
            // Constrain the shares without imposing a desired width on the window itself.
            var widths = splitDrag?.Widths ?? (panes.Count > 1 && room >= panes.Count * SplitLayout.MinimumPaneWidth
                ? SplitLayout.VisibleWidths(shares, room) : shares);
            for (var index = 0; index < stage.ColumnDefinitions.Count; index++)
            {
                var column = stage.ColumnDefinitions[index];
                var gutter = index % 2 != 0;
                var visible = solo == null || !gutter && panes[index / 2] == solo;
                column.Width = !visible ? new GridLength(0) : gutter ? new GridLength(SplitLayout.Gutter) :
                    new GridLength(widths[index / 2], GridUnitType.Star);
            }
            foreach (UIElement element in stage.Children)
            {
                var index = Grid.GetColumn(element);
                element.Visibility = solo == null || index % 2 == 0 && panes[index / 2] == solo
                    ? Visibility.Visible : Visibility.Collapsed;
            }
        }
        if (syncPages)
            foreach (var (id, target) in web) target.SetVisible(SplitPaneIsVisible(id));
    }

    private bool CancelSplitResize()
    {
        if (splitDrag is not { } drag) return false;
        splitDrag = null;
        if (drag.Divider.IsMouseCaptured) drag.Divider.ReleaseMouseCapture();
        RefreshSplitStage();
        return true;
    }

    private void CommitSplitSize(IReadOnlyList<double> widths)
    {
        if (browser.ResizeSplit(widths)) app.Dirty();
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
        var divider = new GridSplitter
        {
            Width = SplitLayout.Gutter, HorizontalAlignment = HorizontalAlignment.Stretch,
            VerticalAlignment = VerticalAlignment.Stretch, Cursor = Cursors.SizeWE,
            ResizeDirection = GridResizeDirection.Columns, ResizeBehavior = GridResizeBehavior.PreviousAndNext,
            Background = Brushes.Transparent, Template = splitDividerTemplate
        };
        if (!Prefs.DrawPageCard(top, barHidden, fullScreen)) Design.Use(divider, Control.BorderBrushProperty, "Hairline");
        AutomationProperties.SetName(divider, "Resize split pages");
        AutomationProperties.SetHelpText(divider, "Use Left and Right to resize. Press Home to make the two pages equal.");
        double[] Shares() => browser.Space.Panes.Select(browser.Space.PaneShare).ToArray();
        double[] Widths() => browser.Space.Panes.Select((_, pane) => stage.ColumnDefinitions[pane * 2].ActualWidth).ToArray();
        void EvenNeighbours() => CommitSplitSize(SplitLayout.EvenNeighbours(Shares(), index));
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
            splitDrag = new(divider, index, args.GetPosition(stage).X, Widths());
            HoverSplitPane(null);
        };
        divider.PreviewMouseMove += (_, args) =>
        {
            if (splitDrag is not { } drag || drag.Divider != divider) return;
            var delta = args.GetPosition(stage).X - drag.Origin;
            var widths = SplitLayout.ResizeNeighbours(drag.Start, index, delta, snap: true, ref drag.Snapped);
            if (Math.Abs(widths[index] - drag.Widths[index]) < .01) return;
            drag.Widths = widths;
            RefreshSplitStage();
            args.Handled = true;
        };
        divider.PreviewMouseUp += (_, args) =>
        {
            if (args.ChangedButton != MouseButton.Left || splitDrag is not { } drag || drag.Divider != divider) return;
            splitDrag = null;
            divider.ReleaseMouseCapture();
            if (Math.Abs(drag.Widths[index] - drag.Start[index]) >= .01) CommitSplitSize(drag.Widths);
            else RefreshSplitStage();
            args.Handled = true;
        };
        divider.LostMouseCapture += (_, _) =>
        {
            if (splitDrag?.Divider == divider) CancelSplitResize();
        };
        divider.PreviewKeyDown += (_, args) =>
        {
            if (args.Key is not (Key.Home or Key.Left or Key.Right)) return;
            args.Handled = true;
            if (Keyboard.Modifiers != ModifierKeys.None) return;
            if (args.Key == Key.Home) EvenNeighbours();
            else
            {
                var widths = Widths();
                var step = (widths[index] + widths[index + 1]) * .05;
                var snapped = false;
                var next = SplitLayout.ResizeNeighbours(widths, index, args.Key == Key.Left ? -step : step,
                    snap: false, ref snapped);
                if (Math.Abs(next[index] - widths[index]) >= .01) CommitSplitSize(next);
            }
        };
        divider.ContextMenu = Design.Menu([
            ("Swap Pages", () => ChangeSplit(() => Active != null && browser.SwapSplit(Active))),
            ("Even Out", () => CommitSplitSize(Enumerable.Repeat(1d, browser.Space.Panes.Count).ToArray())),
            ("Undo Resize", () => UndoSplitSize()),
            ("Separate Split Tabs", () => ChangeSplit(() => Active != null && browser.SeparateSplit(Active))),
            (browser.Space.Panes.Count == 2 ? "Close Both" : "Close All", ClosePages)
        ]);
        var undo = divider.ContextMenu.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Undo Resize"));
        divider.ContextMenu.Opened += (_, _) => undo.IsEnabled = browser.CanUndoSplitSize;
        return divider;
    }

    private static ControlTemplate SplitDividerTemplate()
    {
        var surface = new FrameworkElementFactory(typeof(Grid));
        surface.SetValue(Panel.BackgroundProperty, Brushes.Transparent);
        surface.SetValue(UIElement.ClipToBoundsProperty, true);
        var seam = new FrameworkElementFactory(typeof(Border));
        seam.SetValue(FrameworkElement.WidthProperty, 1d);
        seam.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        seam.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BorderBrushProperty));
        surface.AppendChild(seam);
        var grip = new FrameworkElementFactory(typeof(Border), "Grip");
        grip.SetValue(FrameworkElement.WidthProperty, 4d);
        grip.SetValue(FrameworkElement.HeightProperty, 28d);
        grip.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        grip.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        grip.SetValue(Border.CornerRadiusProperty, new CornerRadius(2));
        grip.SetResourceReference(Border.BackgroundProperty, "Faint");
        surface.AppendChild(grip);
        var template = new ControlTemplate(typeof(GridSplitter)) { VisualTree = surface };
        foreach (var property in new[] { IsMouseOverProperty, IsMouseCapturedProperty, IsKeyboardFocusedProperty })
        {
            var lit = new Trigger { Property = property, Value = true };
            lit.Setters.Add(new Setter(FrameworkElement.HeightProperty, 40d, "Grip"));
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
