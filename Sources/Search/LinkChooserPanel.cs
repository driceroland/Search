using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Media.Effects;

namespace Search.Windows;

internal sealed partial class App
{
    internal LinkChooserPanel? PendingLinkChooser { get; private set; }

    internal IEnumerable<Workspace> LinkSpaces() => NextRegularWindow() == null && Prefs.RestoreSession
        ? closedWindows.SelectMany(session => session.Spaces).DistinctBy(space => space.Id)
        : RouteChoices();

    internal Guid? FrontLinkSpace => NextRegularWindow()?.CurrentLinkSpace ??
        (Prefs.RestoreSession ? closedWindows.FirstOrDefault()?.SpaceId : null);

    // Called after existing site rules and "go to a tab that has the page".
    private bool AskSpaceForLink(Uri url)
    {
        if (!Prefs.UsesSpaces || !Prefs.AsksSpaceForLinks) return false;
        // A tray-only session has no live window for RouteLink to find.
        if (NextRegularWindow() == null && SpaceRoutes.Destination(url, Prefs, LinkSpaces(), outside: true) is { } route)
            return OpenChosenLink(url, route.Id, little: false);
        if (!LinkChooser.ShouldAsk(url, Prefs, LinkSpaces())) return false;
        ShowLinkChooser(url);
        return true;
    }

    internal void ShowLinkChooser(Uri url)
    {
        if (PendingLinkChooser == null)
        {
            PendingLinkChooser = new LinkChooserPanel(this);
            PendingLinkChooser.Closed += (_, _) => PendingLinkChooser = null;
        }
        PendingLinkChooser.Ask(url);
    }

    internal bool OpenChosenLink(Uri url, Guid selected, bool little, nint previous = 0)
    {
        // Re-resolve the id after the user picks it. A space can disappear
        // while the panel is open. Never open under a different profile.
        var space = LinkSpaces().FirstOrDefault(candidate => candidate.Id == selected);
        if (space == null) return false;
        if (little)
        {
            OpenLittle(url.AbsoluteUri, space.Profile, selected, previous);
            return true;
        }
        if (FindChosenLinkWindow(selected) is not { } destination) return false;
        destination.OpenTab(url.AbsoluteUri);
        return true;
    }

    internal BrowserWindow? FindChosenLinkWindow(Guid selected)
    {
        var window = windows.Where(item => !item.PrivateWindow && !item.Transient && !item.IsClosed &&
                item.SpaceRows.Any(candidate => candidate.Id == selected))
            .OrderByDescending(item => item.CurrentLinkSpace == selected).ThenByDescending(item => item == front).FirstOrDefault();
        if (window == null)
        {
            var session = closedWindows.Find(saved => saved.Spaces.Any(candidate => candidate.Id == selected));
            if (session == null || !Prefs.RestoreSession) return null;
            var saved = closedWindows;
            closedWindows = [];
            foreach (var member in saved) member.FreshOnReopen = Prefs.StartsFresh;
            session.SpaceId = selected;
            RestoreOneWindowSessions(saved, show: false);
            window = windows.FirstOrDefault(item => !item.PrivateWindow && !item.Transient && !item.IsClosed &&
                item.SpaceRows.Any(space => space.Id == selected));
            if (window == null) return null;
        }
        return window.SpaceRows.FirstOrDefault(candidate => candidate.Id == selected) is { } target
            ? ShowOneWindowSpace(window, target) : null;
    }
}

internal sealed partial class BrowserWindow
{
    internal Guid CurrentLinkSpace => browser.Space.Id;
    internal Guid? ChosenLinkSpace { get; set; }
    internal static string LinkSpaceGlyph(string symbol) =>
        SpaceIcons.FirstOrDefault(icon => icon.Symbol == symbol).Glyph ?? "\uE821";
}

/// <summary>A nonmodal, launcher-positioned panel. Only the current link can be acted on.</summary>
internal sealed class LinkChooserPanel : Window
{
    private readonly App app;
    private readonly LinkChooser.Queue queue = new();
    private readonly StackPanel rows = new();
    private readonly List<Button> buttons = [];
    private readonly TextBlock heading = Design.Text("");
    private readonly TextBlock address = Design.Text("", "Muted", 12);
    private readonly TextBlock gone = Design.Text("That space is gone. Choose another.", size: 12);
    private readonly TextBlock guide = Design.Text("", "Muted", 10.5);
    private readonly CheckBox always = Design.Toggle("Always", false);
    private readonly TextBlock alwaysLabel = Design.Text("", size: 12);
    private readonly DockPanel rule = new();
    private readonly nint previous;
    private readonly uint previousProcess;
    private bool advancing;
    private bool opened;
    private string? site;

    internal IReadOnlyList<LinkChooser.Row> Rows { get; private set; } = [];
    internal int Marked { get; private set; }
    internal bool AlwaysShown => rule.Visibility == Visibility.Visible;
    internal bool Always => always.IsChecked == true;
    internal bool Gone => gone.Visibility == Visibility.Visible;
    internal Uri? Link => queue.Current?.Url;
    internal int Queued => queue.Behind;

    internal LinkChooserPanel(App app)
    {
        this.app = app;
        if (!app.IsTest)
        {
            previous = GetForegroundWindow();
            GetWindowThreadProcessId(previous, out previousProcess);
        }

        ShowInTaskbar = false;
        Topmost = true;
        ResizeMode = ResizeMode.NoResize;
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        SizeToContent = SizeToContent.Height;
        var area = SystemParameters.WorkArea;
        const double margin = 24;
        Width = Math.Min(360 + 2 * margin, area.Width);
        Left = area.Left + (area.Width - Width) / 2;
        Top = area.Top + area.Height * .24 - margin;
        MaxHeight = Math.Max(1, area.Bottom - Top);
        FontFamily = new FontFamily("Segoe UI");
        Design.Apply(this, app.Prefs.Look);
        var panel = new DockPanel();
        var card = new Border
        {
            CornerRadius = new CornerRadius(14), BorderThickness = new Thickness(1),
            Margin = new Thickness(margin), Padding = new Thickness(6), Child = panel
        };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        if (!SystemParameters.HighContrast)
            card.Effect = new DropShadowEffect { BlurRadius = 24, ShadowDepth = 8, Direction = 270, Opacity = .16 };
        var surface = new Grid { Background = Brushes.Transparent };
        surface.Children.Add(card);
        surface.MouseLeftButtonDown += (_, args) =>
        {
            if (args.OriginalSource == surface) Cancel();
        };
        Content = surface;

        var header = new StackPanel { Margin = new Thickness(12, 8, 12, 6) };
        heading.FontWeight = FontWeights.SemiBold;
        address.Margin = new Thickness(0, 2, 0, 0);
        if (!SystemParameters.HighContrast) gone.Foreground = Brushes.IndianRed;
        header.Children.Add(heading);
        header.Children.Add(address);
        header.Children.Add(gone);
        DockPanel.SetDock(header, Dock.Top);
        panel.Children.Add(header);

        var foot = new StackPanel();
        foot.Children.Add(Design.Line());
        rule.Margin = new Thickness(12, 4, 12, 8);
        always.Margin = new Thickness(0, 0, 8, 0);
        alwaysLabel.MouseLeftButtonUp += (_, _) => always.IsChecked = !Always;
        rule.Children.Add(always);
        rule.Children.Add(alwaysLabel);
        foot.Children.Add(rule);
        guide.Margin = new Thickness(12, 0, 12, 6);
        foot.Children.Add(guide);
        DockPanel.SetDock(foot, Dock.Bottom);
        panel.Children.Add(foot);

        var list = new ScrollViewer
        {
            Content = rows, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Focusable = false
        };
        AutomationProperties.SetName(list, "Choose a space");
        panel.Children.Add(list);
        PreviewKeyDown += (_, args) =>
        {
            args.Handled = true;
            Take(args.Key == Key.System ? args.SystemKey : args.Key, Keyboard.Modifiers, args.IsRepeat);
        };
        Deactivated += (_, _) =>
        {
            if (!app.IsExiting && !advancing && IsVisible && Link != null) Cancel(handBack: false);
        };
    }

    internal void Ask(Uri url, string? sender = null, int? pid = null)
    {
        var waiting = Link != null;
        queue.Add(url, sender, pid);
        if (!waiting) Start();
        else if (!IsVisible) Present();
    }

    private void Start()
    {
        if (queue.Current is not { } current) return;
        var prefs = app.Prefs;
        var pruned = LinkChooser.Pruned(prefs.LinkChoices, app.LinkSpaces().Select(space => space.Id));
        if (pruned.Count != prefs.LinkChoices.Count)
        {
            prefs.LinkChoices = pruned;
            app.Dirty();
        }
        Title = heading.Text = LinkChooser.Title(current.Sender);
        address.Text = Address.Pretty(current.Url.AbsoluteUri);
        address.ToolTip = address.Text;
        site = SpaceRoutes.Site(current.Url);
        rule.Visibility = prefs.SendsLinksToSpaces && site != null ? Visibility.Visible : Visibility.Collapsed;
        always.IsChecked = false;
        always.ToolTip = alwaysLabel.Text = $"Always open {site} links here";
        AutomationProperties.SetName(always, alwaysLabel.Text);
        guide.Text = AlwaysShown ? "1–0 or Enter opens · Space: Always · Esc cancels" : "1–0 or Enter opens · Esc cancels";
        gone.Visibility = Visibility.Collapsed;
        ListSpaces();
        Present();
    }

    private void Present()
    {
        if (!IsVisible) Show();
        Activate();
        Focus();
        BringMarkedIntoView();
    }

    private void ListSpaces()
    {
        Rows = LinkChooser.Rows(app.LinkSpaces(), id => app.Library(id).ProfileLabel);
        Marked = LinkChooser.Preselected(site, Rows, app.Prefs.LinkChoices, app.FrontLinkSpace);
        var several = Rows.Select(row => row.ProfileId).Distinct().Skip(1).Any();
        rows.Children.Clear();
        buttons.Clear();
        for (var index = 0; index < Rows.Count; index++)
        {
            var row = Rows[index];
            if (several && (index == 0 || Rows[index - 1].ProfileId != row.ProfileId))
            {
                var caption = Design.Text(row.Profile, "Muted", 11.5);
                caption.Margin = new Thickness(10, 8, 10, 3);
                caption.FontWeight = FontWeights.SemiBold;
                rows.Children.Add(caption);
            }
            var button = SpaceButton(row, Marked == index);
            buttons.Add(button);
            rows.Children.Add(button);
        }
    }

    private Button SpaceButton(LinkChooser.Row row, bool marked)
    {
        var body = new DockPanel();
        var glyph = Design.Icon(BrowserWindow.LinkSpaceGlyph(row.Symbol));
        var icon = new Border
        {
            Width = 26, Height = 26, CornerRadius = new CornerRadius(8), Margin = new Thickness(0, 0, 10, 0), Child = glyph
        };
        if (!SystemParameters.HighContrast && row.Tint != null && BrowserWindow.ParseColor(row.Tint) is { } colour)
        {
            glyph.Foreground = new SolidColorBrush(colour);
            icon.Background = new SolidColorBrush(colour) { Opacity = .14 };
        }
        body.Children.Add(icon);
        if (row.Digit is int number)
        {
            var digit = Design.Text(number.ToString(), "Muted", 12);
            DockPanel.SetDock(digit, Dock.Right);
            body.Children.Add(digit);
        }
        body.Children.Add(Design.Text(row.Name));
        var button = Design.Button(body, row.Profile + " › " + row.Name, () => Choose(row), marked ? "Wash" : null);
        button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        button.Padding = new Thickness(12, 4, 12, 4);
        button.Tag = new CornerRadius(9);
        if (row.Digit is int key) AutomationProperties.SetAcceleratorKey(button, key.ToString());
        return button;
    }

    internal void Take(Key key, ModifierKeys modifiers = ModifierKeys.None, bool repeat = false)
    {
        if (Link == null || advancing || repeat && key is not (Key.Up or Key.Down)) return;
        if (modifiers == ModifierKeys.Control && key == Key.W || modifiers == ModifierKeys.Alt && key == Key.F4)
        {
            Cancel();
            return;
        }
        if (modifiers != ModifierKeys.None) return;
        if (LinkChooser.Digit(KeyInterop.VirtualKeyFromKey(key)) is int digit)
        {
            if (LinkChooser.RowForDigit(digit, Rows) is { } row) Choose(row);
            return;
        }
        switch (key)
        {
            case Key.Enter when Marked < Rows.Count: Choose(Rows[Marked]); break;
            case Key.Down: Mark(1); break;
            case Key.Up: Mark(-1); break;
            case Key.Space when AlwaysShown: always.IsChecked = !Always; break;
            case Key.Escape: Cancel(); break;
        }
    }

    private void Mark(int step)
    {
        if (buttons.Count == 0) return;
        buttons[Marked].Background = Brushes.Transparent;
        Marked = Math.Clamp(Marked + step, 0, buttons.Count - 1);
        Design.Use(buttons[Marked], Control.BackgroundProperty, "Wash");
        BringMarkedIntoView();
    }

    private void BringMarkedIntoView()
    {
        if (Marked >= buttons.Count) return;
        var marked = buttons[Marked];
        Dispatcher.BeginInvoke(() => marked.BringIntoView(), System.Windows.Threading.DispatcherPriority.Loaded);
    }

    private void Choose(LinkChooser.Row row)
    {
        if (Link is not { } url || advancing) return;
        var prefs = app.Prefs;
        var makesRule = Always && AlwaysShown && prefs.SendsLinksToSpaces;
        // Showing the chosen window can deactivate the panel synchronously.
        // Consume this request exactly once before presenting the next one.
        advancing = true;
        try
        {
            if (!app.OpenChosenLink(url, row.Space, little: !makesRule && prefs.OpenLinksInLittle, previous: previous))
            {
                gone.Visibility = Visibility.Visible;
                ListSpaces();
                BringMarkedIntoView();
                return;
            }
            opened = true;
            if (site != null)
            {
                prefs.LinkChoices = LinkChooser.Remembered(prefs.LinkChoices, site, row.Space);
                if (makesRule) SpaceRoutes.Set(prefs, site, row.Space);
                app.Dirty();
            }
            Next(handBack: false);
        }
        finally { advancing = false; }
    }

    internal void Cancel(bool handBack = true)
    {
        if (Link == null || advancing) return;
        advancing = true;
        try { Next(handBack); }
        finally { advancing = false; }
    }

    private void Next(bool handBack)
    {
        queue.FinishCurrent();
        if (Link != null) { Start(); return; }
        Close();
        if (handBack && !opened && !app.IsTest && Launcher.HandsBack(true, previousProcess, (uint)Environment.ProcessId) &&
            GetWindowThreadProcessId(previous, out var current) != 0 && current == previousProcess)
            SetForegroundWindow(previous);
    }

    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(nint window, out uint process);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(nint window);
}
