using System.Diagnostics;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed class DownloadsPanel : DockPanel
{
    private readonly App app;
    private readonly BrowserWindow owner;
    private readonly TextBox filter = Design.Entry("Search downloads");
    private readonly StackPanel rows = new() { Margin = new Thickness(5) };
    private readonly List<(Transfer Transfer, TextBlock Detail, ProgressBar Bar, DockPanel Row)> meters = [];
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(400) };

    internal string Profile { get; }

    internal DownloadsPanel(App app, BrowserWindow owner, string profile, Action close)
    {
        this.app = app;
        this.owner = owner;
        Profile = profile;
        Design.Use(this, BackgroundProperty, "Ground");

        var header = new DockPanel { Margin = new Thickness(10, 5, 6, 3) };
        var closeButton = Design.Button("×", "Close downloads", close);
        DockPanel.SetDock(closeButton, Dock.Right);
        header.Children.Add(closeButton);
        var title = Design.Text("Downloads", "Ink", 16);
        title.FontWeight = FontWeights.SemiBold;
        header.Children.Add(title);
        DockPanel.SetDock(header, Dock.Top);
        Children.Add(header);

        filter.Margin = new Thickness(9, 4, 9, 4);
        DockPanel.SetDock(filter, Dock.Top);
        Children.Add(filter);
        filter.TextChanged += (_, _) => Render();

        var tools = new WrapPanel { Margin = new Thickness(5, 0, 5, 3) };
        tools.Children.Add(Design.Button("Open downloads folder", "Open downloads folder", () =>
        {
            if (Directory.Exists(app.Fetches.DefaultFolder))
                Launch(app.Fetches.DefaultFolder);
        }));
        tools.Children.Add(Design.Button("Clear finished", "Clear finished downloads", () =>
        {
            app.Library(Profile).Downloads.Clear();
            app.Dirty();
            app.Fetches.Refresh(Profile);
        }));
        DockPanel.SetDock(tools, Dock.Top);
        Children.Add(tools);

        Children.Add(new ScrollViewer { Content = rows, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        Loaded += (_, _) => { app.Fetches.Changed += Changed; Render(); };
        Unloaded += (_, _) => { app.Fetches.Changed -= Changed; timer.Stop(); };
        timer.Tick += (_, _) => RefreshMeters();
    }

    private void Changed(string profile)
    {
        if (profile != Profile) return;
        if (filter.Text.Length > 0 && app.Fetches.Listed(Profile).Any(item => item.Spotlit && !Matches(item.Record, filter.Text)))
            filter.Clear();
        else Render();
    }

    private void Render()
    {
        meters.Clear();
        rows.Children.Clear();
        var query = filter.Text.Trim();
        foreach (var active in app.Fetches.Listed(Profile).Where(item => Matches(item.Record, query)))
            rows.Children.Add(ActiveRow(active));
        foreach (var record in app.Library(Profile).Downloads.Where(item => Matches(item, query)))
            rows.Children.Add(FinishedRow(record));
        if (rows.Children.Count == 0)
            rows.Children.Add(Design.Text(query.Length == 0 ? "No downloads yet" : "No matching downloads", "Muted"));

        RefreshMeters();
        if (meters.Any(row => row.Transfer.IsRunning || row.Transfer.Spotlit) && IsLoaded) timer.Start();
        else timer.Stop();
    }

    private FrameworkElement ActiveRow(Transfer transfer)
    {
        var row = NewRow(transfer.Record.Name, out var tools, out var content);
        if (transfer.CanPause)
            tools.Children.Add(ActionButton("Pause", "\uE769", () => app.Fetches.Pause(transfer)));
        else if (transfer.CanResume)
            tools.Children.Add(ActionButton("Resume", "\uE768", () => app.Fetches.Resume(transfer)));
        tools.Children.Add(ActionButton(transfer.IsRunning ? "Cancel" : "Remove", "\uE711", () => app.Fetches.Dismiss(transfer)));
        var detail = Design.Text("", "Muted", 11.5);
        var bar = new ProgressBar { Height = 3, Maximum = 1, Margin = new Thickness(0, 4, 0, 1) };
        Design.Use(bar, Control.ForegroundProperty, "Muted");
        content.Children.Add(detail);
        content.Children.Add(bar);
        if (transfer.Failure is { } reason)
        {
            var message = Design.Text(reason, "Muted", 11.5);
            message.TextWrapping = TextWrapping.Wrap;
            content.Children.Add(message);
        }
        if (transfer.CanRetry)
        {
            var retry = Design.Button("Retry", "Retry", () => _ = app.Fetches.Retry(owner, transfer), "Tile");
            retry.ToolTip = "Start the download again from the beginning";
            retry.HorizontalAlignment = HorizontalAlignment.Left;
            retry.Margin = new Thickness(0, 4, 0, 0);
            content.Children.Add(retry);
        }
        if (transfer.Spotlit)
        {
            Design.Use(row, BackgroundProperty, "Wash");
            row.Loaded += (_, _) => row.BringIntoView();
        }
        meters.Add((transfer, detail, bar, row));
        AddAddressMenu(row, transfer.Record.Url);
        return row;
    }

    private FrameworkElement FinishedRow(Download record)
    {
        var row = NewRow(record.Name, out var tools, out var content);
        var exists = File.Exists(record.Path);
        var completed = record.Status == "Completed";
        var open = ActionButton("Open file", "\uE8A7", () => Launch(record.Path));
        open.IsEnabled = completed && exists;
        tools.Children.Add(open);
        var show = ActionButton("Show in File Explorer", "\uE8B7", () => Reveal(owner, record.Path));
        show.IsEnabled = exists;
        tools.Children.Add(show);
        tools.Children.Add(ActionButton("Remove", "\uE711", () =>
        {
            app.Library(Profile).Downloads.Remove(record);
            app.Dirty();
            app.Fetches.Refresh(Profile);
        }));
        var detail = !exists && completed ? "File missing" : record.Status;
        if (record.At != default) detail += " · " + record.At.LocalDateTime.ToString("g");
        content.Children.Add(Design.Text(detail, "Muted", 11.5));
        AddAddressMenu(row, record.Url);
        if (exists && completed) MakeDraggable(content, record.Path);
        content.MouseLeftButtonDown += (_, args) =>
        {
            if (args.ClickCount == 2 && completed && File.Exists(record.Path)) Launch(record.Path);
        };
        return row;
    }

    private static DockPanel NewRow(string name, out StackPanel tools, out StackPanel content)
    {
        var row = new DockPanel { Margin = new Thickness(4, 4, 4, 5), Background = Brushes.Transparent };
        tools = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        DockPanel.SetDock(tools, Dock.Right);
        row.Children.Add(tools);
        content = new StackPanel { Margin = new Thickness(2, 0, 9, 0), Background = Brushes.Transparent };
        content.Children.Add(Design.Text(name));
        row.Children.Add(content);
        return row;
    }

    private Button ActionButton(string name, string glyph, Action action) =>
        Design.Button(app.Prefs.DownloadIcons ? Design.Icon(glyph) : Design.Text(name, "Muted", 11), name, action);

    private void AddAddressMenu(FrameworkElement row, string candidate)
    {
        var address = Loot.AddressOf(candidate);
        if (address.Length != 0)
            row.ContextMenu = Design.Menu([("Copy address", () => owner.CopyDownloadAddress(address))]);
    }

    private void RefreshMeters()
    {
        var watch = false;
        foreach (var (transfer, detail, bar, row) in meters)
        {
            if (!transfer.Spotlit && row.Background != Brushes.Transparent) row.Background = Brushes.Transparent;
            watch |= transfer.IsRunning || transfer.Spotlit;
            detail.Text = transfer.Label(app.Prefs.ShowDownloadSpeed);
            var fraction = transfer.Fraction;
            bar.IsIndeterminate = fraction is null && transfer.IsRunning;
            bar.Value = fraction ?? 0;
        }
        if (!watch) timer.Stop();
    }

    private void MakeDraggable(FrameworkElement row, string path)
    {
        Point? pressed = null;
        row.PreviewMouseLeftButtonDown += (_, args) => pressed = args.GetPosition(row);
        row.PreviewMouseLeftButtonUp += (_, _) => pressed = null;
        row.MouseMove += (_, args) =>
        {
            if (pressed is not { } start || args.LeftButton != MouseButtonState.Pressed || !File.Exists(path)) return;
            var point = args.GetPosition(row);
            if (Math.Abs(point.X - start.X) < SystemParameters.MinimumHorizontalDragDistance &&
                Math.Abs(point.Y - start.Y) < SystemParameters.MinimumVerticalDragDistance) return;
            pressed = null;
            owner.DragDownload(row, path);
        };
    }

    private static bool Matches(Download item, string query) => item.Name.Contains(query, StringComparison.OrdinalIgnoreCase) ||
        item.Url.Contains(query, StringComparison.OrdinalIgnoreCase);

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
