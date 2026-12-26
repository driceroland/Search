using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    private HotKey? launcherKey;
    internal Launcher? GlobalField { get; private set; }
    private string launcherDraft = "";

    private void ConfigureLauncher()
    {
        if (exiting || IsTest) return;
        var key = Prefs.GlobalLauncher ? LauncherKey.Parse(Prefs.LauncherShortcut) : null;
        if (key == null && GlobalField != null) GlobalField.Dismiss(false);
        var showing = windows.Any(window => window.IsActive && window.IsVisible && window.WindowState != WindowState.Minimized);
        if (GlobalField == null && Launcher.StandsAside(showing, Prefs)) key = null;
        if (key == null && launcherKey == null) return;
        launcherKey ??= new HotKey(ToggleLauncher);
        if (!launcherKey.Update(key))
            front?.Status($"Windows couldn't register {Prefs.LauncherShortcut}. It may already be in use.");
    }

    internal void ToggleLauncher()
    {
        if (GlobalField != null) { GlobalField.Dismiss(true); return; }
        if (!Prefs.GlobalLauncher || LauncherKey.Parse(Prefs.LauncherShortcut) == null ||
            Launcher.StandsAside(windows.Any(window => window.IsActive && window.IsVisible &&
                window.WindowState != WindowState.Minimized), Prefs)) return;
        var field = new Launcher(this, NextRegularWindow()?.CurrentProfile ?? "Default", launcherDraft);
        GlobalField = field;
        field.Closed += (_, _) =>
        {
            launcherDraft = field.Draft;
            GlobalField = null;
            Dispatcher.BeginInvoke(ConfigureLauncher);
        };
        field.Show();
        field.Activate();
    }

    internal void FromLauncher(string profile, string url)
    {
        if (!Address.IsInternal(url) && Prefs.LauncherLittle)
        {
            OpenLittle(url, profile);
            return;
        }
        if (GoToExistingPage(url, profile)) return;
        if (Uri.TryCreate(url, UriKind.Absolute, out var link) && RouteLink(link)) return;
        RegularWindow(profile).OpenTab(url);
    }

    internal void SelectLaunchedTab(BrowserWindow window, Tab tab)
    {
        if (window.IsClosed || !window.CurrentTabs.Contains(tab) || tab.Private) return;
        ShowFront(window);
        window.Select(tab);
    }
}

internal sealed class Launcher : Window
{
    private readonly App app;
    private readonly string profile;
    private readonly nint previous;
    private readonly uint previousProcess;
    private readonly ListBox rows = new()
    {
        BorderThickness = new Thickness(0), Background = Brushes.Transparent, MaxHeight = 340,
        Focusable = false, Margin = new Thickness(0, 3, 0, 0)
    };
    private readonly TextBox input;
    private readonly TextBlock suffix = Design.Text("", "Muted", 17);
    private History.Ending? ending;
    private bool closing;
    private bool submitted;
    private Library Library => app.Library(profile);
    internal string Draft => submitted ? "" : input.Text;
    internal int Picked => rows.SelectedIndex;
    internal string Completed => input.Text + ending?.Suffix;
    internal string? FinishedPlace => ending?.Url;
    internal static bool StandsAside(bool activeWindow, Preferences prefs) =>
        activeWindow && !prefs.LauncherInSearch && !prefs.LauncherLittle;
    internal static bool HandsBack(bool dismissed, uint previous, uint own) =>
        dismissed && previous != 0 && previous != own;

    internal Launcher(App app, string profile, string draft)
    {
        this.app = app;
        this.profile = profile;
        previous = GetForegroundWindow();
        GetWindowThreadProcessId(previous, out previousProcess);
        Title = "Search";
        ShowInTaskbar = false;
        Topmost = true;
        ResizeMode = ResizeMode.NoResize;
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        SizeToContent = SizeToContent.Height;
        var area = SystemParameters.WorkArea;
        Width = Omnibox.Width(area.Width);
        Left = area.Left + (area.Width - Width) / 2;
        Top = area.Top + area.Height * .24;
        rows.MaxHeight = Math.Clamp(area.Bottom - Top - 82, 50, 340);
        FontFamily = new FontFamily("Segoe UI");
        Design.Apply(this, app.Prefs.Look);
        var panel = new StackPanel();
        var container = new Border
        {
            CornerRadius = new CornerRadius(11), BorderThickness = new Thickness(1),
            Padding = new Thickness(7), Child = panel
        };
        Content = container;
        Design.Use(container, Border.BackgroundProperty, "Ground");
        Design.Use(container, Border.BorderBrushProperty, "Hairline");
        input = Design.Entry("Search from anywhere", "");
        input.Background = Brushes.Transparent;
        input.BorderThickness = new Thickness(0);
        input.FontSize = 17;
        input.Padding = new Thickness(10, 7, 10, 7);
        var line = new Grid { ClipToBounds = true };
        line.Children.Add(input);
        suffix.IsHitTestVisible = false;
        line.Children.Add(suffix);
        panel.Children.Add(line);
        AutomationProperties.SetName(rows, "Launcher suggestions");
        panel.Children.Add(rows);
        input.TextChanged += (_, _) => Guess();
        input.SelectionChanged += (_, _) => DisplaySuffix();
        input.PreviewKeyDown += (_, args) => args.Handled = Take(args.Key, Keyboard.Modifiers);
        rows.PreviewMouseLeftButtonUp += (_, args) =>
        {
            if (ItemsControl.ContainerFromElement(rows, args.OriginalSource as DependencyObject) is ListBoxItem { Tag: Action choose })
            {
                args.Handled = true;
                choose();
            }
        };
        Loaded += (_, _) =>
        {
            input.Focus();
            Type(draft);
            input.SelectAll();
        };
        Deactivated += (_, _) => { if (!closing) Dismiss(false); };
        Closing += (_, _) => closing = true;
        Guess();
    }

    internal void Type(string text)
    {
        input.Text = text;
        input.CaretIndex = text.Length;
        DisplaySuffix();
    }

    private void DisplaySuffix()
    {
        suffix.Text = "";
        if (!IsLoaded || ending == null || input.SelectionLength != 0 || input.CaretIndex != input.Text.Length) return;
        var caret = input.GetRectFromCharacterIndex(input.CaretIndex);
        if (caret.IsEmpty) return;
        suffix.Margin = new Thickness(Math.Max(0, caret.X), 0, 0, 0);
        suffix.Text = ending.Suffix;
    }

    private void Guess()
    {
        rows.Items.Clear();
        rows.Visibility = Visibility.Collapsed;
        ending = null;
        suffix.Text = "";
        var text = input.Text;
        if (string.IsNullOrWhiteSpace(text)) return;
        var exact = app.Prefs.AddressBarCommands ? AddressCommands.Exact(text, app.Prefs.UsesSpaces) : null;
        if (exact != null) Add(exact.Title, "Command", () => Run(exact.Id));
        var visited = new HashSet<string>(StringComparer.Ordinal);
        var terms = Fuzzy.Words(text.Trim());
        foreach (var (window, tab) in app.VisibleTabs(profile)
            .Where(item => Fuzzy.Rank(terms, item.Tab.Label + " " + Address.Pretty(item.Tab.Url)) >= 0).Take(3))
        {
            visited.Add(History.Identity(tab.Url));
            Add(tab.Label, "Switch to tab", () => { Finish(); app.SelectLaunchedTab(window, tab); });
        }
        var places = Library.Offers(text, app.Prefs.BookmarksAfterHistory).ToList();
        if (exact == null)
            ending = History.Completion(text, places.Select(place => (place.Url, Library.Bookmarks.Any(item => item.Url == place.Url))));
        foreach (var place in places)
            if (visited.Add(History.Identity(place.Url)))
                Add(place.Label, Address.Pretty(place.Url), () => Go(place.Url));
        var isAddress = Address.TryNavigate(text.Trim(), out _);
        if (exact == null && app.Prefs.ReturnTakesTop && ending == null && !isAddress && rows.Items.Count != 0)
            rows.SelectedIndex = 0;
        if (!isAddress) Add(text, app.Prefs.Engine.Name, SubmitWords);
        if (app.Prefs.AddressBarCommands && AddressCommands.Near(text, app.Prefs.UsesSpaces) is { } near)
            Add(near.Title, "Command", () => Run(near.Id));
        rows.Visibility = rows.Items.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
        Dispatcher.BeginInvoke(DispatcherPriority.Loaded, DisplaySuffix);
    }

    private void Add(string label, string detail, Action action)
    {
        var row = new DockPanel();
        var description = Design.Text(detail, "Muted", 11.5);
        description.MaxWidth = 210;
        description.Margin = new Thickness(10, 0, 0, 0);
        DockPanel.SetDock(description, Dock.Right);
        row.Children.Add(description);
        row.Children.Add(Design.Text(label));
        rows.Items.Add(new ListBoxItem { Content = row, Focusable = false, HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Padding = new Thickness(8, 6, 8, 6), Tag = action });
    }

    internal bool Take(Key key, ModifierKeys modifiers = ModifierKeys.None)
    {
        if (key == Key.Escape || key == Key.W && modifiers == ModifierKeys.Control)
        {
            Dismiss(true);
            return true;
        }
        if (key is Key.Down or Key.Up && rows.Items.Count > 0)
        {
            var next = rows.SelectedIndex == -1 && key == Key.Up ? rows.Items.Count - 1 :
                rows.SelectedIndex + (key == Key.Down ? 1 : -1);
            rows.SelectedIndex = next < 0 || next >= rows.Items.Count ? -1 : next;
            if (rows.SelectedItem != null) rows.ScrollIntoView(rows.SelectedItem);
            return true;
        }
        if (key is Key.Tab or Key.Right && ending != null && modifiers == ModifierKeys.None && input.CaretIndex == input.Text.Length)
        {
            Type(Completed);
            return true;
        }
        if (key == Key.Delete && ending != null)
        {
            ending = null;
            DisplaySuffix();
            return true;
        }
        if (key != Key.Enter) return false;
        if (string.IsNullOrWhiteSpace(input.Text)) return true;
        if (modifiers == ModifierKeys.Shift && app.Prefs.AlternateSearchEngine is { } shift)
            Go(shift.Search(input.Text).AbsoluteUri);
        else if (rows.SelectedItem is ListBoxItem { Tag: Action take }) take();
        else if (app.Prefs.AddressBarCommands && AddressCommands.Exact(input.Text, app.Prefs.UsesSpaces) is { } exact) Run(exact.Id);
        else if (FinishedPlace is { } finished) Go(finished);
        else SubmitWords();
        return true;
    }

    private void SubmitWords()
    {
        var value = input.Text.Trim();
        if (Address.OtherApp(value, _ => true) is { } protocol)
        {
            _ = HandOffTyped(protocol, value);
            return;
        }
        Go(Address.Destination(value, app.Prefs.Engine, Library.SiteSearches).AbsoluteUri);
    }

    private async Task HandOffTyped(Uri protocol, string value)
    {
        var opened = await App.OpenTypedProtocol(protocol);
        if (closing || input.Text.Trim() != value) return;
        if (opened) Finish();
        else Go(app.Prefs.Engine.Search(value).AbsoluteUri);
    }

    private void Run(string command)
    {
        Finish();
        app.RegularWindow(profile).ExecuteCommand(command);
    }

    private void Go(string url)
    {
        Finish();
        app.FromLauncher(profile, url);
    }

    private void Finish()
    {
        submitted = true;
        Dismiss(false);
    }

    internal void Dismiss(bool handBack)
    {
        if (closing) return;
        closing = true;
        Close();
        if (handBack && HandsBack(true, previousProcess, (uint)Environment.ProcessId) &&
            GetWindowThreadProcessId(previous, out var current) != 0 && current == previousProcess)
            SetForegroundWindow(previous);
    }

    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(nint window, out uint process);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(nint window);
}
