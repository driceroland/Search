using System.Diagnostics;
using System.Globalization;
using System.Windows.Automation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed class DownloadsPanel : DockPanel
{
    private readonly App app;
    private readonly BrowserWindow owner;
    private readonly bool floating;
    private readonly TextBlock? footerNote;
    private readonly Button clear;
    private readonly TextBox? filter;
    private readonly StackPanel rows = new();
    private readonly ScrollViewer scroll;
    private readonly StackPanel footer;
    private readonly List<(Transfer Transfer, TextBlock Detail, TextBlock Speed, Border Bar, ScaleTransform Fill, DockPanel Row)> meters = [];
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(400) };

    internal string Profile { get; }
    internal event Action? ListChanged;

    internal DownloadsPanel(App app, BrowserWindow owner, string profile, Action close, bool floating = false, bool fullPage = false)
    {
        this.app = app;
        this.owner = owner;
        this.floating = floating;
        Profile = profile;
        UseLayoutRounding = true;
        Design.Use(this, BackgroundProperty, "Ground");

        var header = new DockPanel { Margin = new Thickness(12, 8, 12, 8) };
        var closeButton = SmallButton(Symbols.Draw("xmark"), "Close downloads", close, icon: true);
        DockPanel.SetDock(closeButton, Dock.Right);
        header.Children.Add(closeButton);
        var folderButton = SmallButton(Symbols.Draw("folder"), "Open downloads folder", () => Launch(app.Fetches.FolderFor(owner)), icon: true);
        DockPanel.SetDock(folderButton, Dock.Right);
        header.Children.Add(folderButton);
        var title = Design.Text("Downloads", "Ink", 12.5);
        title.FontWeight = FontWeights.SemiBold;
        header.Children.Add(title);
        DockPanel.SetDock(header, Dock.Top);
        Children.Add(header);
        AddRule(this, Dock.Top);

        if (!floating)
        {
            filter = Design.Entry("Search downloads");
            filter.Margin = new Thickness(12, 12, 12, 0);
            DockPanel.SetDock(filter, Dock.Top);
            Children.Add(filter);
            filter.TextChanged += (_, _) => Render();
        }

        footer = new StackPanel();
        AddRule(footer);
        clear = SmallButton("Clear list", "Clear finished downloads", () =>
        {
            app.Library(Profile).Downloads.Clear();
            app.Dirty();
            app.Fetches.Refresh(Profile);
        }, fill: "Tile");
        clear.HorizontalAlignment = HorizontalAlignment.Right;
        var footerActions = new DockPanel { Margin = new Thickness(12, 8, 12, 8) };
        DockPanel.SetDock(clear, Dock.Right);
        footerActions.Children.Add(clear);
        if (fullPage)
        {
            footerNote = Design.Text("", "Muted", 12);
            footerNote.VerticalAlignment = VerticalAlignment.Center;
            footerNote.TextWrapping = TextWrapping.Wrap;
            footerNote.Margin = new Thickness(0, 0, 8, 0);
            footerActions.Children.Add(footerNote);
        }
        footer.Children.Add(footerActions);
        DockPanel.SetDock(footer, Dock.Bottom);
        Children.Add(footer);

        scroll = new ScrollViewer
        {
            Content = rows, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Margin = new Thickness(12), Focusable = false, IsTabStop = false,
        };
        ScrollbarAdorner.UseColumnRail(scroll);
        scroll.ScrollChanged += (_, _) => FadeScrollEdges();
        Children.Add(scroll);
        Render();
        Loaded += (_, _) => { app.Fetches.Changed += Changed; Render(); };
        Unloaded += (_, _) => { app.Fetches.Changed -= Changed; timer.Stop(); };
        timer.Tick += (_, _) => RefreshMeters();
    }

    private void Changed(string profile)
    {
        if (profile != Profile) return;
        if (filter is { Text.Length: > 0 } search &&
            app.Fetches.Listed(Profile).Any(item => item.Spotlit && !Matches(item.Record, search.Text.Trim())))
            search.Clear();
        else Render();
    }

    private void Render()
    {
        meters.Clear();
        rows.Children.Clear();
        var query = filter?.Text.Trim() ?? "";
        var completed = app.Library(Profile).Downloads;
        clear.Visibility = completed.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        footer.Visibility = footerNote is not null || completed.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        if (footerNote is not null)
        {
            var folder = Path.TrimEndingDirectorySeparator(app.Fetches.FolderFor(owner));
            var name = Path.GetFileName(folder);
            footerNote.Text = completed.Count > 0 ? "Clearing the list leaves the files where they are" :
                $"Files land in {(name.Length == 0 ? folder : name)}";
        }
        AddGroup("Current downloads", app.Fetches.Listed(Profile).Where(item => Matches(item.Record, query)).Select(ActiveRow));
        AddGroup("Completed", completed.Where(item => Matches(item, query)).Select(FinishedRow));
        if (rows.Children.Count == 0)
        {
            var message = Design.Text(query.Length == 0 ? "Nothing downloaded yet." : "No matching downloads", "Muted", 12);
            message.Margin = new Thickness(14, 12, 14, 12);
            rows.Children.Add(GroupCard(message));
        }

        RefreshMeters();
        if (meters.Any(row => row.Transfer.IsRunning || row.Transfer.Spotlit) && IsLoaded) timer.Start();
        else timer.Stop();
        ListChanged?.Invoke();
    }

    private void AddGroup(string name, IEnumerable<FrameworkElement> items)
    {
        var contents = new StackPanel();
        foreach (var item in items)
        {
            if (contents.Children.Count > 0) AddRule(contents);
            contents.Children.Add(item);
        }
        if (contents.Children.Count == 0) return;
        var caption = Design.Text(name, "Muted", 11.5);
        caption.Margin = new Thickness(2, rows.Children.Count > 0 ? 10 : 0, 2, 6);
        rows.Children.Add(caption);
        rows.Children.Add(GroupCard(contents));
    }

    private static CardEdge GroupCard(FrameworkElement content)
    {
        var card = new CardEdge { Child = content };
        Design.Use(card, Border.BackgroundProperty, "Frame");
        card.SetCard(8);
        return card;
    }

    private static void AddRule(Panel panel, Dock? dock = null)
    {
        var rule = new Border { Height = 1 };
        Design.Use(rule, Border.BackgroundProperty, "Hairline");
        if (dock is { } edge) DockPanel.SetDock(rule, edge);
        panel.Children.Add(rule);
    }

    private void FadeScrollEdges()
    {
        if (SystemParameters.HighContrast || scroll.ScrollableHeight <= 0 || scroll.ViewportHeight <= 0)
        {
            scroll.OpacityMask = null;
            return;
        }
        const double fade = 24;
        var edge = Math.Min(.5, fade / scroll.ViewportHeight);
        var mask = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(0, 1) };
        Color End(double hidden) => Color.FromArgb((byte)(255 * (1 - Math.Clamp(hidden / fade, 0, 1))), 0, 0, 0);
        mask.GradientStops.Add(new GradientStop(End(scroll.VerticalOffset), 0));
        mask.GradientStops.Add(new GradientStop(Colors.Black, edge));
        mask.GradientStops.Add(new GradientStop(Colors.Black, 1 - edge));
        mask.GradientStops.Add(new GradientStop(End(scroll.ScrollableHeight - scroll.VerticalOffset), 1));
        mask.Freeze();
        scroll.OpacityMask = mask;
    }

    private FrameworkElement ActiveRow(Transfer transfer)
    {
        var state = transfer.State switch
        {
            TransferState.Paused => StatusIcon(Design.Icon("\uE769", "Muted", 6)),
            TransferState.Failed => StatusIcon(new TextBlock
            {
                Text = "!", FontSize = 9, HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            }),
            _ => Symbols.Draw("arrow.down.circle", "Muted", 14)
        };
        var row = NewRow(state, transfer.Record.Name, "Ink", out var beside, out var content);
        var tools = new WrapPanel { Margin = new Thickness(0, 4, 0, 0) };
        var iconsBeside = app.Prefs.DownloadIcons && !transfer.IsRunning;
        if (transfer.CanPause)
            tools.Children.Add(ActionButton("Pause", "\uE769", () => app.Fetches.Pause(transfer)));
        else if (transfer.CanResume)
            (iconsBeside ? beside : tools).Children.Add(ActionButton("Resume", "\uE768", () => app.Fetches.Resume(transfer)));
        else if (transfer.State is TransferState.Pausing or TransferState.Resuming)
        {
            var pending = transfer.State == TransferState.Pausing ? "Pausing…" : "Resuming…";
            var action = SmallButton(pending, pending, () => { });
            action.IsEnabled = false;
            tools.Children.Add(action);
        }

        var dismiss = ActionButton(transfer.IsRunning ? "Cancel" : "Remove", "\uE711", () => app.Fetches.Dismiss(transfer), destructive: !transfer.IsRunning);
        (iconsBeside ? beside : tools).Children.Add(dismiss);

        var detail = Design.Text("", "Muted", 11.5);
        detail.Margin = new Thickness(0, 2, 0, 0);
        var rate = Design.Text("", "Muted", 11.5);
        rate.Margin = new Thickness(6, 2, 0, 0);
        var status = new DockPanel();
        DockPanel.SetDock(rate, Dock.Right);
        status.Children.Add(rate);
        status.Children.Add(detail);
        content.Children.Add(status);

        var fraction = new ScaleTransform(0, 1);
        var fill = new Border { CornerRadius = new CornerRadius(1.5), Opacity = .6, RenderTransform = fraction };
        Design.Use(fill, Border.BackgroundProperty, "Ink");
        var bar = new Border
        {
            Width = 68, Height = 3, HorizontalAlignment = HorizontalAlignment.Left,
            CornerRadius = new CornerRadius(1.5), Margin = new Thickness(0, 5, 0, 0), Child = fill
        };
        Design.Use(bar, Border.BackgroundProperty, "Hairline");
        content.Children.Add(bar);
        if (transfer.Failure is { } reason)
        {
            var message = Design.Text(reason, "Muted", 11.5);
            message.TextWrapping = TextWrapping.Wrap;
            message.Margin = new Thickness(0, 4, 0, 0);
            content.Children.Add(message);
        }
        if (transfer.CanRetry)
        {
            var retry = SmallButton("Retry", "Retry", () => _ = app.Fetches.Retry(owner, transfer), fill: "Tile");
            retry.ToolTip = "Start the download again from the beginning";
            tools.Children.Add(retry);
        }
        if (tools.Children.Count > 0) content.Children.Add(tools);
        if (transfer.Spotlit)
        {
            Design.Use(row, BackgroundProperty, "Wash");
            row.Loaded += (_, _) => row.BringIntoView();
        }
        meters.Add((transfer, detail, rate, bar, fraction, row));
        AddAddressMenu(row, transfer.Record.Url);
        return row;
    }

    private static Grid StatusIcon(TextBlock mark)
    {
        var icon = new Grid { Width = 14, Height = 14 };
        Design.Use(mark, TextBlock.ForegroundProperty, "Muted");
        icon.Children.Add(Symbols.Draw("circle", "Muted", 14));
        icon.Children.Add(mark);
        return icon;
    }

    private FrameworkElement FinishedRow(Download record)
    {
        var exists = File.Exists(record.Path);
        var playable = exists && record.Status == "Completed";
        var icon = Design.Icon(exists ? "\uE8A5" : "\uE7C3", exists ? "Muted" : "Faint", 13);
        var row = NewRow(icon, record.Name, exists ? "Ink" : "Faint", out var beside, out var content);
        var tools = beside;
        if (exists)
            tools.Children.Add(ActionButton("Show in File Explorer", "\uE8B7", () => Reveal(owner, record.Path)));
        tools.Children.Add(ActionButton("Remove", "\uE711", () =>
        {
            app.Library(Profile).Downloads.Remove(record);
            app.Dirty();
            app.Fetches.Refresh(Profile);
        }, destructive: true));

        var details = new List<string>();
        if (!exists) details.Add("File missing");
        if (record.Status != "Completed") details.Add(record.Status);
        if (record.IsScreenshot) details.Add("Screenshot");
        else if (Uri.TryCreate(Loot.AddressOf(record.Url), UriKind.Absolute, out var source))
            details.Add(Address.Displayed(source, siteOnly: true));
        if (record.At != default) details.Add(record.At.LocalDateTime.ToString("g"));
        var detail = Design.Text(string.Join(" · ", details), "Muted", 11.5);
        detail.Margin = new Thickness(0, 2, 0, 0);
        content.Children.Add(detail);
        row.Focusable = !floating;
        AutomationProperties.SetName(row, record.Name);
        row.MouseEnter += (_, _) => ShowActions();
        row.MouseLeave += (_, _) => ShowActions();
        row.IsKeyboardFocusWithinChanged += (_, _) => ShowActions();
        ShowActions();
        void ShowActions()
        {
            var showing = row.IsMouseOver || row.IsKeyboardFocusWithin;
            tools.Visibility = showing ? Visibility.Visible : Visibility.Collapsed;
            if (showing) Design.Use(row, BackgroundProperty, "Hover");
            else row.Background = Brushes.Transparent;
        }

        AddAddressMenu(row, record.Url, playable ? () => Launch(record.Path) : null);
        if (playable)
        {
            EnableOpenAndDrag(row, tools, record);
            row.KeyDown += (_, args) =>
            {
                if (args.OriginalSource != row || args.Key != Key.Enter) return;
                args.Handled = true;
                Launch(record.Path);
            };
        }
        return row;
    }

    private static DockPanel NewRow(FrameworkElement icon, string name, string ink, out WrapPanel tools, out StackPanel content)
    {
        var row = new DockPanel { Background = Brushes.Transparent };
        var mark = new Border
        {
            Child = icon, Width = 18, Margin = new Thickness(14, 11, 12, 0),
            VerticalAlignment = VerticalAlignment.Top
        };
        DockPanel.SetDock(mark, Dock.Left);
        row.Children.Add(mark);
        tools = new WrapPanel { VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 10, 10, 0) };
        DockPanel.SetDock(tools, Dock.Right);
        row.Children.Add(tools);
        content = new StackPanel { Margin = new Thickness(0, 9, 12, 9), Background = Brushes.Transparent };
        content.Children.Add(FileName(name, ink));
        row.Children.Add(content);
        return row;
    }

    private static TextBlock FileName(string name, string ink)
    {
        var label = Design.Text(name, ink);
        label.ToolTip = name;
        AutomationProperties.SetName(label, name);
        var characters = StringInfo.ParseCombiningCharacters(name);
        if (characters.Length < 3) return label;
        label.SizeChanged += (_, args) =>
        {
            var width = args.NewSize.Width;
            if (width <= 0) return;
            var typeface = new Typeface(label.FontFamily, label.FontStyle, label.FontWeight, label.FontStretch);
            var dpi = VisualTreeHelper.GetDpi(label).PixelsPerDip;
            double Width(string text) => new FormattedText(text, CultureInfo.CurrentCulture, label.FlowDirection,
                typeface, label.FontSize, Brushes.Black, dpi).WidthIncludingTrailingWhitespace;
            if (Width(name) <= width)
            {
                label.Text = name;
                return;
            }
            var low = 2;
            var high = characters.Length - 1;
            var fitted = "…";
            while (low <= high)
            {
                var count = (low + high) / 2;
                var candidate = name[..characters[(count + 1) / 2]] + "…" + name[characters[characters.Length - count / 2]..];
                if (Width(candidate) <= width)
                {
                    fitted = candidate;
                    low = count + 1;
                }
                else high = count - 1;
            }
            label.Text = fitted;
        };
        return label;
    }

    private Button SmallButton(object content, string label, Action click, bool icon = false, string? fill = null)
    {
        var button = Design.Button(content, label, click, fill);
        button.MinHeight = button.Height = icon ? 22 : 23;
        if (icon) button.Width = 22;
        button.Padding = new Thickness(icon ? 0 : 6, 0, icon ? 0 : 6, 0);
        button.Tag = new CornerRadius(6);
        button.FontSize = 11.5;
        button.Focusable = !floating;
        return button;
    }

    private Button ActionButton(string name, string glyph, Action action, bool destructive = false)
    {
        var icons = app.Prefs.DownloadIcons;
        var label = icons ? Design.Icon(glyph) : Design.Text(name, "Muted", 11.5);
        if (destructive && !SystemParameters.HighContrast)
            label.Foreground = Design.IsDark(app.Prefs.Look) ? Brushes.LightCoral : Brushes.Firebrick;
        return SmallButton(label, name, action, icon: icons);
    }

    private void AddAddressMenu(FrameworkElement row, string candidate, Action? open = null)
    {
        var address = Loot.AddressOf(candidate);
        var actions = new List<(string Name, Action? Run)>();
        if (open != null) actions.Add(("Open file", open));
        if (address.Length != 0) actions.Add(("Copy address", () => owner.CopyDownloadAddress(address)));
        if (actions.Count == 0) return;
        row.ContextMenu = Design.Menu(actions);
        row.ContextMenuOpening += (_, _) =>
        {
            if (row.TryFindResource("Ground") is Brush ground) row.ContextMenu.Background = ground;
            if (row.TryFindResource("Ink") is Brush ink) row.ContextMenu.Foreground = ink;
            if (row.TryFindResource("Hairline") is Brush edge) row.ContextMenu.BorderBrush = edge;
        };
    }

    private void RefreshMeters()
    {
        var watch = false;
        foreach (var (transfer, detail, speed, bar, fill, row) in meters)
        {
            if (!transfer.Spotlit && row.Background != Brushes.Transparent) row.Background = Brushes.Transparent;
            watch |= transfer.IsRunning || transfer.Spotlit;
            var label = transfer.Label(app.Prefs.ShowDownloadSpeed);
            var separator = label.LastIndexOf(" · ", StringComparison.Ordinal);
            var showsRate = separator >= 0 && label.EndsWith("/s", StringComparison.Ordinal);
            detail.Text = showsRate ? label[..separator] : label;
            speed.Text = showsRate ? label[(separator + 3)..] : "";
            speed.Visibility = showsRate ? Visibility.Visible : Visibility.Collapsed;
            var fraction = transfer.Fraction;
            bar.Visibility = fraction.HasValue ? Visibility.Visible : Visibility.Collapsed;
            fill.ScaleX = fraction ?? 0;
        }
        if (!watch) timer.Stop();
    }

    private void EnableOpenAndDrag(FrameworkElement row, FrameworkElement tools, Download record)
    {
        Point? pressed = null;
        bool OnAction(MouseButtonEventArgs args) => args.OriginalSource is DependencyObject source &&
            (source == tools || tools.IsAncestorOf(source));
        row.PreviewMouseLeftButtonDown += (_, args) =>
        {
            if (!OnAction(args) && row.CaptureMouse()) pressed = args.GetPosition(row);
        };
        row.PreviewMouseLeftButtonUp += (_, args) =>
        {
            if (pressed == null) return;
            pressed = null;
            row.ReleaseMouseCapture();
            if (!OnAction(args) && new Rect(row.RenderSize).Contains(args.GetPosition(row))) Launch(record.Path);
        };
        row.LostMouseCapture += (_, _) => pressed = null;
        row.MouseMove += (_, args) =>
        {
            if (pressed is not { } start || args.LeftButton != MouseButtonState.Pressed) return;
            var point = args.GetPosition(row);
            if (Math.Abs(point.X - start.X) < SystemParameters.MinimumHorizontalDragDistance &&
                Math.Abs(point.Y - start.Y) < SystemParameters.MinimumVerticalDragDistance) return;
            pressed = null;
            row.ReleaseMouseCapture();
            owner.DragDownload(row, record);
        };
    }

    private static bool Matches(Download item, string query) => item.Name.Contains(query, StringComparison.OrdinalIgnoreCase) ||
        item.Url.Contains(query, StringComparison.OrdinalIgnoreCase) ||
        item.IsScreenshot && "Screenshot".Contains(query, StringComparison.OrdinalIgnoreCase);

    private void Launch(string path)
    {
        if (!File.Exists(path) && !Directory.Exists(path))
        {
            owner.Status("This file is no longer in its original folder.");
            return;
        }
        try { App.OpenSystem(path); }
        catch (System.ComponentModel.Win32Exception error) { owner.Status(error.Message); }
    }

    internal static void Reveal(BrowserWindow owner, string path)
    {
        if (!File.Exists(path)) return;
        try
        {
            var start = new ProcessStartInfo("explorer.exe");
            start.ArgumentList.Add("/select," + path);
            Process.Start(start)?.Dispose();
        }
        catch (System.ComponentModel.Win32Exception error) { owner.Status(error.Message); }
    }
}
