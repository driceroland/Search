using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private sealed record PaneToolbar(Tab Tab, Button Back, Button Forward, Button Reload, Button Address, TextBlock Text);
    private readonly Dictionary<Guid, PaneToolbar> paneToolbars = [];
    private readonly Dictionary<Guid, Border> splitCapsules = [];

    private bool PaneToolbarsShown => !little && Prefs.PaneToolbarsFor(browser.Space.Panes.Count);
    private Button? PaneAddressAnchor => peek == null && Active is { } tab && PaneToolbarsShown
        ? paneToolbars.GetValueOrDefault(tab.Id)?.Address : null;

    private void ClearPaneToolbars()
    {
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
        var text = Design.Text("", "Muted", 12.5);
        var field = Design.Button(text, "Address (Ctrl+L)", () =>
        {
            if (!browser.Space.Panes.Contains(tab.Id)) return;
            FocusPane(tab);
            FocusAddress(Prefs.FloatingAddressOnClick);
        }, "Tile");
        field.Height = 28;
        field.HorizontalContentAlignment = HorizontalAlignment.Left;
        field.Padding = new Thickness(8, 0, 8, 0);
        AutomationProperties.SetAutomationId(field, "PaneAddress-" + tab.Id);
        bar.Children.Add(field);
        paneToolbars[tab.Id] = new(tab, back, forward, reload, field, text);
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
            var shown = Uri.TryCreate(tab.Url, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https"
                ? Address.Displayed(uri, siteOnly: !Prefs.ShowFullAddress) : Address.Display(tab.Url, Prefs.ShowFullAddress);
            row.Text.Text = shown.Length == 0 ? "Search or enter an address" : shown;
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

    private void SetupSplitDivider(GridSplitter divider)
    {
        AutomationProperties.SetName(divider, "Resize split pages");
        void ApplyShares()
        {
            var members = browser.Space.Panes;
            if (members.Count * 2 - 1 != stage.ColumnDefinitions.Count) return;
            for (var i = 0; i < members.Count; i++)
                stage.ColumnDefinitions[i * 2].Width = new GridLength(browser.Space.PaneShare(members[i]), GridUnitType.Star);
        }
        void Resize(bool even)
        {
            var members = browser.Space.Panes;
            if (members.Count * 2 - 1 != stage.ColumnDefinitions.Count) return;
            var sizes = members.Select((_, index) => even ? 1d : stage.ColumnDefinitions[index * 2].ActualWidth).ToArray();
            if (browser.Space.SetSplitWidths(members, sizes)) app.Dirty();
            ApplyShares();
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
        divider.DragCompleted += (_, _) => Resize(false);
        divider.KeyUp += (_, args) => { if (args.Key is Key.Left or Key.Right) Resize(false); };
        divider.MouseDoubleClick += (_, args) => { Resize(true); args.Handled = true; };
        divider.ContextMenu = Design.Menu([
            ("Swap Pages", () => ChangeSplit(() => Active != null && browser.SwapSplit(Active))),
            ("Even Out", () => Resize(true)),
            ("Separate Split Tabs", () => { browser.Separate(); Draw(); app.Dirty(); }),
            (browser.Space.Panes.Count == 2 ? "Close Both" : "Close All", ClosePages)
        ]);
    }
}
