using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Interop;
using System.Windows.Media.Effects;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class App
{
    internal LinkChooserPanel? PendingLinkChooser { get; private set; }

    internal IEnumerable<Workspace> LinkSpaces()
    {
        var spaces = NextRegularWindow() == null && Prefs.RestoreSession
            ? closedWindows.SelectMany(session => session.Spaces).DistinctBy(space => space.Id)
            : RouteChoices();
        var profileOrder = Prefs.OneWindowProfileOrder;
        return spaces.OrderBy(space =>
        {
            var index = profileOrder.IndexOf(space.Profile);
            if (index >= 0) return index;
            return space.Profile == "Default" ? -1 : int.MaxValue;
        });
    }

    internal Guid? FrontLinkSpace => NextRegularWindow()?.CurrentLinkSpace ??
        (Prefs.RestoreSession ? closedWindows.FirstOrDefault()?.SpaceId : null);

    // Called after specific site rules and "go to a tab that has the page".
    private bool AskSpaceForLink(Uri url)
    {
        if (LinkChooser.ShouldAsk(url, Prefs, LinkSpaces()))
        {
            ShowLinkChooser(url);
            return true;
        }
        return !Prefs.OpenLinksInLittle && SpaceRoutes.Destination(url, Prefs, LinkSpaces(), outside: true) is { } route &&
            OpenChosenLink(url, route.Id, little: false);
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
    private const double CardWidth = 360;
    private const double MarginSize = 32;
    private const double ScreenInset = .18;
    private readonly App app;
    private readonly LinkChooser.Queue queue = new();
    private readonly StackPanel rows = new();
    private readonly List<Button> buttons = [];
    private readonly TextBlock heading = Design.Text("", size: 13);
    private readonly TextBlock address = Design.Text("", "Muted", 12);
    private readonly TextBlock gone = Design.Text("That space is gone. Choose another.", size: 12);
    private readonly TextBlock guide = new() { FontSize = 10.5, TextWrapping = TextWrapping.Wrap };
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
        FontFamily = new FontFamily("Segoe UI");
        UseLayoutRounding = true;
        Design.Apply(this, app.Prefs.Look);
        KeyboardNavigation.SetTabNavigation(this, KeyboardNavigationMode.Cycle);
        var panel = new DockPanel();
        var card = new Border
        {
            CornerRadius = new CornerRadius(14), BorderThickness = new Thickness(1),
            Margin = new Thickness(MarginSize), Padding = new Thickness(6), Child = panel
        };
        AutomationProperties.SetAutomationId(card, "LinkChooserCard");
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        if (!SystemParameters.HighContrast)
            card.Effect = new DropShadowEffect { BlurRadius = 24, ShadowDepth = 8, Direction = 270, Opacity = .16 };
        var surface = new Grid { Background = Brushes.Transparent };
        surface.Children.Add(card);
        surface.PreviewMouseDown += (_, args) =>
        {
            if (args.OriginalSource == surface) Cancel(handBack: false);
        };
        Content = surface;

        var header = new StackPanel { Margin = new Thickness(12, 8, 12, 6) };
        heading.FontWeight = FontWeights.SemiBold;
        AutomationProperties.SetHeadingLevel(heading, AutomationHeadingLevel.Level1);
        address.Margin = new Thickness(0, 2, 0, 0);
        if (!SystemParameters.HighContrast) gone.Foreground = Brushes.IndianRed;
        AutomationProperties.SetAutomationId(address, "LinkChooserAddress");
        AutomationProperties.SetLiveSetting(gone, AutomationLiveSetting.Polite);
        address.SizeChanged += (_, args) => { if (args.WidthChanged) FitAddress(address); };
        header.Children.Add(heading);
        header.Children.Add(address);
        header.Children.Add(gone);
        DockPanel.SetDock(header, Dock.Top);
        panel.Children.Add(header);

        var foot = new StackPanel { Margin = new Thickness(0, 6, 0, 0) };
        foot.Children.Add(Design.Line());
        rule.Margin = new Thickness(12, 8, 12, 0);
        always.Margin = new Thickness(0, 0, 8, 0);
        AutomationProperties.SetAutomationId(always, "LinkChooserAlways");
        alwaysLabel.SizeChanged += (_, args) => { if (args.WidthChanged) FitAddress(alwaysLabel); };
        alwaysLabel.MouseLeftButtonUp += (_, _) => always.IsChecked = !Always;
        rule.Children.Add(always);
        rule.Children.Add(alwaysLabel);
        foot.Children.Add(rule);
        guide.Margin = new Thickness(12, 8, 12, 6);
        Design.Use(guide, TextBlock.ForegroundProperty, "Muted");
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
            var key = args.Key == Key.System ? args.SystemKey : args.Key;
            args.Handled = Take(key, Keyboard.Modifiers, args.IsRepeat);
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

    private void Start(bool activate = true)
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
        SetAddress(address, Address.Pretty(current.Url.AbsoluteUri));
        site = SpaceRoutes.Site(current.Url);
        rule.Visibility = prefs.SendsLinksToSpaces && site != null ? Visibility.Visible : Visibility.Collapsed;
        always.IsChecked = false;
        var alwaysText = site == null ? "Always" : $"Always open {site} links here";
        SetAddress(alwaysLabel, alwaysText);
        always.ToolTip = alwaysText;
        AutomationProperties.SetName(always, alwaysText);
        guide.Text = AlwaysShown ? "1–0 or Enter opens · Space: Always · Esc cancels" : "1–0 or Enter opens · Esc cancels";
        gone.Visibility = Visibility.Collapsed;
        ListSpaces();
        if (activate || !IsVisible) Present();
        else BringMarkedIntoView();
    }

    private void Present()
    {
        Place();
        Activate();
        FocusMarked();
    }

    private void Place()
    {
        var cursor = Forms.Cursor.Position;
        var area = Forms.Screen.FromPoint(cursor).WorkingArea;
        var monitor = MonitorFromPoint(cursor, 2);
        var dpi = GetDpiForMonitor(monitor, 0, out var xDpi, out var yDpi) == 0
            ? new DpiScale(xDpi / 96d, yDpi / 96d) : VisualTreeHelper.GetDpi(this);
        Width = Math.Min(CardWidth + MarginSize * 2, area.Width / dpi.DpiScaleX);
        var left = (area.Width - Width * dpi.DpiScaleX) / 2;
        var top = area.Height * ScreenInset;
        MaxHeight = Math.Max(1, (area.Height - top) / dpi.DpiScaleY);
        Left = (area.Left + left) / dpi.DpiScaleX;
        Top = (area.Top + top) / dpi.DpiScaleY;
        if (!IsVisible) Show();
        const uint noSizeZOrderOrActivation = 0x0001 | 0x0004 | 0x0010;
        SetWindowPos(new WindowInteropHelper(this).Handle, 0,
            area.Left + (int)Math.Round(left), area.Top + (int)Math.Round(top), 0, 0, noSizeZOrderOrActivation);
    }

    private static void SetAddress(TextBlock label, string text)
    {
        label.Tag = label.ToolTip = text;
        AutomationProperties.SetName(label, text);
        FitAddress(label);
    }

    private static void FitAddress(TextBlock label)
    {
        if (label.Tag is not string text) return;
        var width = label.ActualWidth;
        if (width <= 0 || Fits(text))
        {
            label.Text = text;
            return;
        }
        var elements = StringInfo.ParseCombiningCharacters(text);
        var shown = "…";
        var low = 1;
        var high = elements.Length - 1;
        while (low <= high)
        {
            var count = (low + high) / 2;
            var tail = count / 2;
            var candidate = text[..elements[count - tail]] + "…" +
                (tail == 0 ? "" : text[elements[^tail]..]);
            if (Fits(candidate)) { shown = candidate; low = count + 1; }
            else high = count - 1;
        }
        label.Text = shown;

        bool Fits(string value) => new FormattedText(value, CultureInfo.CurrentCulture, label.FlowDirection,
            new Typeface(label.FontFamily, label.FontStyle, label.FontWeight, label.FontStretch),
            label.FontSize, label.Foreground, VisualTreeHelper.GetDpi(label).PixelsPerDip).WidthIncludingTrailingWhitespace <= width;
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
                AutomationProperties.SetHeadingLevel(caption, AutomationHeadingLevel.Level2);
                rows.Children.Add(caption);
            }
            var button = SpaceButton(row);
            buttons.Add(button);
            rows.Children.Add(button);
        }
        if (buttons.Count != 0) PaintMark(buttons[Marked], true);
    }

    private Button SpaceButton(LinkChooser.Row row)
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
        var button = Design.Button(body, row.Profile + " › " + row.Name, () => Choose(row));
        AutomationProperties.SetAutomationId(button, "LinkChooserSpace");
        button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        button.Padding = new Thickness(12, 4, 12, 4);
        button.Tag = new CornerRadius(9);
        if (row.Digit is int key) AutomationProperties.SetAcceleratorKey(button, key.ToString());
        button.GotKeyboardFocus += (_, _) =>
        {
            var index = buttons.IndexOf(button);
            if (index >= 0) Mark(index);
        };
        return button;
    }

    internal bool Take(Key key, ModifierKeys modifiers = ModifierKeys.None, bool repeat = false)
    {
        if (key == Key.Tab && modifiers is ModifierKeys.None or ModifierKeys.Shift) return false;
        if (Link == null || advancing || repeat && key is not (Key.Up or Key.Down)) return true;
        if (modifiers == ModifierKeys.Control && key == Key.W || modifiers == ModifierKeys.Alt && key == Key.F4)
        {
            Cancel();
            return true;
        }
        if (modifiers != ModifierKeys.None) return true;
        if (LinkChooser.Digit(KeyInterop.VirtualKeyFromKey(key)) is int digit)
        {
            if (LinkChooser.RowForDigit(digit, Rows) is { } row) Choose(row);
            return true;
        }
        switch (key)
        {
            case Key.Enter when Marked < Rows.Count: Choose(Rows[Marked]); break;
            case Key.Down when buttons.Count > 0: Mark(Math.Min(Marked + 1, buttons.Count - 1)); FocusMarked(); break;
            case Key.Up when buttons.Count > 0: Mark(Math.Max(Marked - 1, 0)); FocusMarked(); break;
            case Key.Space when AlwaysShown: always.IsChecked = !Always; break;
            case Key.Escape: Cancel(); break;
        }
        return true;
    }

    private void Mark(int index)
    {
        if (Marked == index) return;
        PaintMark(buttons[Marked], false);
        Marked = index;
        PaintMark(buttons[Marked], true);
    }

    private static void PaintMark(Button button, bool marked)
    {
        if (marked)
        {
            Design.Use(button, Control.BackgroundProperty, "Wash");
            button.Resources["Hover"] = button.TryFindResource("Wash") ?? Brushes.Transparent;
        }
        else
        {
            button.Background = Brushes.Transparent;
            button.Resources.Remove("Hover");
        }
        AutomationProperties.SetItemStatus(button, marked ? "Selected" : "");
    }

    private void FocusMarked()
    {
        if (Marked >= buttons.Count) { Focus(); return; }
        buttons[Marked].Focus();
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
                FocusMarked();
                UIElementAutomationPeer.CreatePeerForElement(gone)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
                return;
            }
            opened = true;
            if (site != null)
            {
                prefs.LinkChoices = LinkChooser.Remembered(prefs.LinkChoices, site, row.Space);
                if (makesRule) SpaceRoutes.Set(prefs, site, row.Space);
                app.Dirty();
            }
            Next(handBack: false, activateNext: true);
        }
        finally { advancing = false; }
    }

    internal void Cancel(bool handBack = true)
    {
        if (Link == null || advancing) return;
        advancing = true;
        try { Next(handBack, activateNext: handBack); }
        finally { advancing = false; }
    }

    private void Next(bool handBack, bool activateNext)
    {
        queue.FinishCurrent();
        if (Link != null) { Start(activateNext); return; }
        Close();
        if (handBack && !opened && !app.IsTest && Launcher.HandsBack(true, previousProcess, (uint)Environment.ProcessId) &&
            GetWindowThreadProcessId(previous, out var current) != 0 && current == previousProcess)
            SetForegroundWindow(previous);
    }

    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(nint window, out uint process);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(nint window);
    [DllImport("user32.dll")] private static extern nint MonitorFromPoint(System.Drawing.Point point, uint flags);
    [DllImport("shcore.dll")] private static extern int GetDpiForMonitor(nint monitor, int type, out uint x, out uint y);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(nint window, nint after, int x, int y, int width, int height, uint flags);
}
