using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Interop;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private const BindingFlags WebViewMembers = BindingFlags.Instance | BindingFlags.NonPublic | BindingFlags.Public;
    private static readonly FieldInfo? WebViewBase = typeof(WebView2CompositionControl).GetField("m_webview2Base", WebViewMembers);
    private static readonly FieldInfo? WebViewLocationWindow = typeof(WebView2CompositionControl).GetField("_parentWindow", WebViewMembers);
    private static readonly MethodInfo? WebViewLocationChanged = typeof(WebView2CompositionControl)
        .GetMethod("WebView2CompositionControl_LocationChanged", WebViewMembers);
    private static readonly FieldInfo? WebViewCloseWindow = WebViewBase?.FieldType.GetField("_parentWindow", WebViewMembers);
    private static readonly PropertyInfo? WebViewController = WebViewBase?.FieldType.GetProperty("CoreWebView2Controller", WebViewMembers);
    private static readonly MethodInfo? WebViewWindowClosed = WebViewBase?.FieldType.GetMethod("ParentWindow_Closed", WebViewMembers);

    internal bool ReparentWebView(Window destination)
    {
        // The WPF composition wrapper in the pinned SDK keeps subscriptions on
        // its first window. Move them along with the native controller so that
        // closing that window cannot uninitialize the live page.
        if (WebViewBase?.GetValue(control) is not { } basis || WebViewCloseWindow == null || WebViewLocationWindow == null ||
            WebViewController?.GetValue(basis) is not CoreWebView2CompositionController controller ||
            WebViewWindowClosed == null || WebViewLocationChanged == null) return false;
        try
        {
            if (ReferenceEquals(WebViewCloseWindow.GetValue(basis), destination) &&
                ReferenceEquals(WebViewLocationWindow.GetValue(control), destination)) return true;
            var closedHandler = WebViewWindowClosed.CreateDelegate<EventHandler>(basis);
            var locationHandler = WebViewLocationChanged.CreateDelegate<EventHandler>(control);
            controller.ParentWindow = new WindowInteropHelper(destination).EnsureHandle();
            if (WebViewCloseWindow.GetValue(basis) is Window oldClose) oldClose.Closed -= closedHandler;
            if (WebViewLocationWindow.GetValue(control) is Window oldLocation) oldLocation.LocationChanged -= locationHandler;
            WebViewCloseWindow.SetValue(basis, destination);
            WebViewLocationWindow.SetValue(control, destination);
            destination.Closed += closedHandler;
            destination.LocationChanged += locationHandler;
            return true;
        }
        catch (Exception caught) when (caught is COMException or InvalidOperationException or ArgumentException or MemberAccessException)
        {
            return false;
        }
    }
}

internal sealed partial class App
{
    internal BrowserWindow OpenLittle(string url, string profile, Guid? chosenSpace = null, nint previous = 0)
    {
        var tab = new Tab { Url = Uri.TryCreate(url, UriKind.Absolute, out var address)
            ? Address.WithoutCredentials(address).AbsoluteUri : url };
        var spaceId = chosenSpace ?? NextRegularWindow(profile)?.CurrentLinkSpace ?? Guid.NewGuid();
        var space = new Workspace { Id = spaceId, Tabs = [tab], ActiveId = tab.Id, Profile = profile,
            SeparateSignIns = LinkSpaces().Any(s => s.Id == spaceId && s.Profile == profile && s.SeparateSignIns) };
        if (previous == 0 && !IsTest) previous = GetForegroundWindowForLittle();
        var window = CreateLittle(new WindowSession { Spaces = [space], SpaceId = space.Id }, chosenSpace);
        window.CameOverForLittle(previous);
        return ShowFront(window);
    }

    internal BrowserWindow CreateLittle(WindowSession session, Guid? chosenSpace = null)
    {
        var prior = windows.LastOrDefault(window => window.LittlePreview && window.IsVisible &&
            window.WindowState == WindowState.Normal);
        var window = OpenWindow(session, show: false);
        window.ChosenLinkSpace = chosenSpace;
        window.PrepareLittle(prior);
        return window;
    }

    internal BrowserWindow[] LittleWindows() => windows.Where(window => window.LittlePreview && !window.IsClosed).ToArray();

    internal void RegularWindowActivatedForLittle(BrowserWindow window)
    {
        if (window.Transient) return;
        foreach (var littleWindow in LittleWindows()) littleWindow.RegularWindowActivatedForLittle();
    }

    internal BrowserWindow? LiftedLittleOwner(BrowserWindow preview)
    {
        var candidates = windows.Where(window => !window.Transient && !window.PrivateWindow &&
            !window.IsClosed && window.SpaceRows.Any(space => space.Profile == preview.CurrentProfile));
        if (preview.LiftedFrom is { } source && candidates.Contains(source) &&
            source.SpaceRows.Any(space => space.Id == preview.LiftedSpace)) return source;
        return candidates.FirstOrDefault(window => window.SpaceRows.Any(space => space.Id == preview.LiftedSpace)) ??
            NextRegularWindow(preview.CurrentProfile) ?? candidates.FirstOrDefault();
    }

    internal void CaptureLiftedLittleTabs(BrowserWindow owner, WindowSession session)
    {
        foreach (var preview in LittleWindows().Where(window => window.LiftedSpace.HasValue && !window.LittleTransferred))
        {
            var home = LiftedLittleOwner(preview);
            if (home != owner && !(home == null && preview.LiftedFrom == owner)) continue;
            if (preview.Active is not { Private: false } tab || Address.IsInternal(tab.Url)) continue;
            var space = session.Spaces.FirstOrDefault(space => space.Id == preview.LiftedSpace) ??
                session.Spaces.FirstOrDefault(space => space.Id == session.SpaceId && space.Profile == preview.CurrentProfile) ??
                session.Spaces.FirstOrDefault(space => space.Profile == preview.CurrentProfile);
            if (space != null && !space.Tabs.Any(item => item.Id == tab.Id)) space.Tabs.Add(tab);
        }
    }

    // Saved sessions can be restored while their lifted pages are still open.
    private void LeaveLiveLittleTabsParked(WindowSession session)
    {
        var parked = LittleWindows().Where(window => window.LiftedSpace.HasValue)
            .Select(window => window.Active?.Id).ToHashSet();
        if (parked.Count == 0) return;
        foreach (var space in session.Spaces) space.Tabs.RemoveAll(tab => parked.Contains(tab.Id));
    }

    internal void ForgetParkedLittleTab(Guid id)
    {
        foreach (var space in closedWindows.SelectMany(session => session.Spaces))
            space.Tabs.RemoveAll(tab => tab.Id == id);
    }

    [DllImport("user32.dll", EntryPoint = "GetForegroundWindow")]
    private static extern nint GetForegroundWindowForLittle();

    internal IEnumerable<(BrowserWindow Window, Tab Tab)> VisibleTabs(string? profile = null, bool includeSmall = false)
    {
        foreach (var window in windows.AsEnumerable().Reverse().OrderByDescending(item => item == front))
        {
            if (window.IsClosed || window.PrivateWindow || window.WebsitePopup || window.LittlePreview && !includeSmall ||
                profile != null && window.CurrentProfile != profile) continue;
            foreach (var tab in window.CurrentTabs.Where(tab => !tab.Private && tab.Url != Address.Blank)
                .OrderByDescending(tab => tab.LastUsed))
                yield return (window, tab);
        }
    }

    internal bool GoToExistingPage(string url, string? profile = null, bool includeSmall = false)
    {
        foreach (var (window, tab) in VisibleTabs(profile, includeSmall))
        {
            if (tab.Url.TrimEnd('/') != url.TrimEnd('/')) continue;
            ShowFront(window);
            window.Select(tab);
            return true;
        }
        return false;
    }
}

internal sealed partial class BrowserWindow
{
    private const double LittleHeaderHeight = 34;
    private LittleFrame? lastLittleBounds;
    private bool littleKeeping;
    private nint littleCameOver;
    private uint littlePreviousProcess;
    private long littleOpenedAt;
    private WeakReference<BrowserWindow>? littleSource;
    private Uri? littleOpenerSite;
    private Uri? littleCommitted;
    private Grid? littleMenuLayer;
    private Grid? littleDragArea;
    private Button? littleMenuToggle;
    private ScrollViewer? littleMenuList;
    private readonly List<Button> littleSpaceButtons = [];
    private IReadOnlyList<LinkChooser.Row> littleSpaceRows = [];
    private int littleMarked = -1;

    internal bool LittlePreview { get; private set; }
    internal Guid? LiftedSpace { get; private set; }
    internal bool LittleTransferred { get; private set; }
    internal BrowserWindow? LiftedFrom => littleSource?.TryGetTarget(out var source) == true ? source : null;
    internal bool LittleMenuOpen => littleMenuLayer?.Visibility == Visibility.Visible;
    internal IEnumerable<Tab> CurrentTabs => browser.DrawnTabs;

    internal static Rect LittlePlacement(Rect area, LittleFrame? prior, IEnumerable<Rect>? available = null)
    {
        var savedSize = prior is { Width: >= 420, Height: >= 320 } &&
            double.IsFinite(prior.Width) && double.IsFinite(prior.Height);
        if (savedSize && prior is { } saved && double.IsFinite(saved.Left) && double.IsFinite(saved.Top))
        {
            var kept = new Rect(saved.Left, saved.Top, saved.Width, saved.Height);
            foreach (var workArea in available ?? [area])
            {
                var seen = Rect.Intersect(kept, workArea);
                if (!seen.IsEmpty && seen.Width * seen.Height > .6 * kept.Width * kept.Height) return kept;
            }
        }
        var width = Math.Min(savedSize ? prior!.Width : 900, Math.Max(Math.Min(420, area.Width), area.Width - 48));
        var height = Math.Min(savedSize ? prior!.Height : 640, Math.Max(Math.Min(320, area.Height), area.Height - 48));
        var inset = Math.Min(24, area.Width - width);
        return new Rect(area.Right - inset - width, area.Top + Math.Ceiling((area.Height - height) / 3), width, height);
    }

    internal static Rect CascadeLittle(Rect previous, Rect area, Size size)
    {
        var x = previous.Left + 22;
        var y = previous.Top + 22;
        if (x + size.Width > area.Right) x = area.Left + 24;
        if (y + size.Height > area.Bottom) y = area.Top + 24;
        return new Rect(x, y, size.Width, size.Height);
    }

    internal void PrepareLittle(BrowserWindow? previous)
    {
        little = LittlePreview = true;
        WindowStartupLocation = WindowStartupLocation.Manual;
        var screens = Forms.Screen.AllScreens.Select(LittleWorkArea).ToArray();
        var cursorArea = LittleWorkArea(Forms.Screen.FromPoint(Forms.Cursor.Position));
        var placement = LittlePlacement(cursorArea, Prefs.LastLittleFrame, screens);
        if (previous != null)
        {
            var previousArea = previous.OpenerWorkArea();
            var frame = new Rect(previous.Left, previous.Top, previous.ActualWidth, previous.ActualHeight);
            if (previousArea == cursorArea && !Rect.Intersect(cursorArea, frame).IsEmpty)
                placement = CascadeLittle(frame, cursorArea, placement.Size);
        }
        MinWidth = Math.Min(420, placement.Width);
        MinHeight = Math.Min(320, placement.Height);
        Left = placement.Left;
        Top = placement.Top;
        Width = placement.Width;
        Height = placement.Height;
        Topmost = true;
        littleMenuLayer = new Grid { Visibility = Visibility.Collapsed, Margin = new Thickness(0, LittleHeaderHeight, 0, 0) };
        root.Children.Add(littleMenuLayer);
        status.HorizontalAlignment = HorizontalAlignment.Center;
        status.Margin = new Thickness(0, 0, 0, 24);
        PreviewMouseDown += (_, args) =>
        {
            if (LittleMenuOpen && args.GetPosition(this).Y < LittleHeaderHeight &&
                littleMenuToggle?.IsMouseOver != true && littleDragArea?.IsMouseOver != true) CloseLittleMenu();
        };
        Deactivated += (_, _) => CloseLittleMenu();

        // Establish a baseline after WPF places the window. An untouched
        // cascaded preview must never replace the user's remembered frame.
        Loaded += (_, _) => lastLittleBounds ??= CurrentLittleFrame();
        LocationChanged += (_, _) => RememberLittleFrame();
        SizeChanged += (_, _) => RememberLittleFrame();
        Closing += (_, args) =>
        {
            if (args.Cancel) return;
            RememberLittleFrame();
            if (!app.IsExiting && !LittleTransferred)
            {
                HandBackLittleForeground();
                RememberClosedLiftedLittle();
            }
            if (!app.IsExiting && LiftedSpace.HasValue && Active is { } tab) app.ForgetParkedLittleTab(tab.Id);
        };
    }

    internal void RememberLittleFrame()
    {
        if (lastLittleBounds == null || CurrentLittleFrame() is not { } current || current == lastLittleBounds) return;
        lastLittleBounds = Prefs.LastLittleFrame = current;
        app.Dirty();
    }

    private LittleFrame? CurrentLittleFrame()
    {
        if (!IsVisible || WindowState != WindowState.Normal || fullScreen || changingFullScreenFrame) return null;
        var bounds = RestoreBounds;
        if (bounds.IsEmpty || bounds.Width < MinWidth || bounds.Height < MinHeight ||
            !double.IsFinite(bounds.X) || !double.IsFinite(bounds.Y) ||
            !double.IsFinite(bounds.Width) || !double.IsFinite(bounds.Height)) return null;
        return new LittleFrame(bounds.X, bounds.Y, bounds.Width, bounds.Height);
    }

    private static Rect LittleWorkArea(Forms.Screen screen)
    {
        var area = screen.WorkingArea;
        var monitor = MonitorFromPointForLittle(new(area.Left + area.Width / 2, area.Top + area.Height / 2), 2);
        var scaleX = 1d;
        var scaleY = 1d;
        if (monitor != 0 && GetMonitorDpiForLittle(monitor, 0, out var x, out var y) == 0 && x > 0 && y > 0)
        {
            scaleX = x / 96d;
            scaleY = y / 96d;
        }
        return new Rect(area.Left / scaleX, area.Top / scaleY, area.Width / scaleX, area.Height / scaleY);
    }

    [StructLayout(LayoutKind.Sequential)]
    private readonly struct LittleScreenPoint(int x, int y)
    {
        private readonly int X = x;
        private readonly int Y = y;
    }

    [DllImport("user32.dll", EntryPoint = "MonitorFromPoint")]
    private static extern nint MonitorFromPointForLittle(LittleScreenPoint point, uint flags);

    [DllImport("shcore.dll", EntryPoint = "GetDpiForMonitor")]
    private static extern int GetMonitorDpiForLittle(nint monitor, int dpiType, out uint x, out uint y);

    internal void CameOverForLittle(nint previous)
    {
        if (previous == 0 || LittleWindowProcess(previous, out var process) == 0 || process == Environment.ProcessId) return;
        littleCameOver = previous;
        littlePreviousProcess = process;
        littleOpenedAt = Environment.TickCount64;
    }

    internal void RegularWindowActivatedForLittle()
    {
        if (Environment.TickCount64 - littleOpenedAt >= 400) littleCameOver = 0;
    }

    private void HandBackLittleForeground()
    {
        if (app.IsTest || !IsActive || littleCameOver == 0 ||
            app.LittleWindows().Any(window => window != this && window.IsVisible && window.WindowState != WindowState.Minimized)) return;
        if (LittleWindowProcess(littleCameOver, out var process) != 0 && process == littlePreviousProcess)
            SetLittleForeground(littleCameOver);
        littleCameOver = 0;
    }

    [DllImport("user32.dll", EntryPoint = "GetWindowThreadProcessId")]
    private static extern uint LittleWindowProcess(nint window, out uint process);

    [DllImport("user32.dll", EntryPoint = "SetForegroundWindow")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetLittleForeground(nint window);

    internal bool CanOpenInLittleWindow(Tab tab) => !closed && !Transient && !PrivateWindow && !tab.Private &&
        !tab.IsPin && tab.Url != Address.Blank && Uri.TryCreate(tab.Url, UriKind.Absolute, out var url) &&
        Address.IsWebContent(url) && !documents.ContainsKey(tab.Id) && browser.Space.Tabs.Contains(tab);

    internal BrowserWindow? OpenInLittleWindow(Tab tab, bool show = true)
    {
        if (!CanOpenInLittleWindow(tab) || !CanCloseDocument(tab)) return null;
        TakeLiveTwin(tab);
        if (web.GetValueOrDefault(tab.Id) is { } current && PageFillsScreen(current))
        {
            Status("Exit full screen before moving this page.");
            return null;
        }
        var preview = app.CreateLittle(browser.NewWindowRecord(tab, regular: false));
        if (!TransferLittlePage(tab, preview))
        {
            preview.CloseRequested();
            return null;
        }
        preview.littleSource = new(this);
        preview.LiftedSpace = browser.Space.Id;
        DismissOverlay();
        ReleaseFind();
        CloseStack(tab.Id);
        TidyTitleClosed(tab);
        tab.GroupId = null;
        browser.CloseOne(tab, remember: false);
        if (Active == null) browser.Open();
        Draw();
        if (show) app.SwitchTo(preview);
        app.Dirty();
        return preview;
    }

    private bool TransferLittlePage(Tab tab, BrowserWindow destination)
    {
        if (!web.TryGetValue(tab.Id, out var page)) return true;
        ForgetFloatingVideo(page);
        if (page.Core == null)
        {
            web.Remove(tab.Id);
            page.Dispose();
            return true;
        }
        if (!page.ReparentWebView(destination))
        {
            Status("The page couldn't be moved to another window.");
            return false;
        }
        web.Remove(tab.Id);
        page.CancelSwipe();
        if (page.View.Parent is Border host) host.Child = null;
        page.TransferTo(destination);
        destination.EnsureSwipeInput();
        destination.web.Add(tab.Id, page);
        return true;
    }

    private void RememberClosedLiftedLittle()
    {
        if (LiftedSpace is not Guid lifted || Active is not { Private: false } tab ||
            app.LiftedLittleOwner(this) is not { } owner) return;
        var sourceSpace = owner.SpaceRows.FirstOrDefault(space => space.Id == lifted) ??
            owner.SpaceRows.FirstOrDefault(space => space.Id == owner.CurrentLinkSpace && space.Profile == CurrentProfile) ??
            owner.SpaceRows.FirstOrDefault(space => space.Profile == CurrentProfile);
        if (sourceSpace != null)
        {
            owner.browser.RememberLiftedTab(sourceSpace, tab);
            app.Dirty();
        }
    }

    internal TabPage OpenLittlePopup(TabPage opener, Uri destination, string inheritedProfile)
    {
        var tab = new Tab { Url = destination.AbsoluteUri, Private = opener.Tab.Private };
        var space = new Workspace { Id = CurrentLinkSpace, Tabs = [tab], ActiveId = tab.Id, Profile = opener.Profile, SeparateSignIns = browser.Space.SeparateSignIns };
        var preview = app.CreateLittle(new WindowSession { Spaces = [space], SpaceId = space.Id, PrivateWindow = tab.Private },
            ChosenLinkSpace);
        preview.littleOpenerSite = littleCommitted ?? littleOpenerSite ?? opener.Source;
        var page = new TabPage(preview, app, tab, opener.Profile, popup: true, inheritedProfile: inheritedProfile);
        preview.web.Add(tab.Id, page);
        app.SwitchTo(preview);
        return page;
    }

    internal void LittleNavigationCommitted(TabPage page)
    {
        if (!LittlePreview || page != ActivePage || page.Source == littleCommitted) return;
        littleCommitted = page.Source;
        if (!LittleMenuOpen) DrawChrome();
    }

    internal bool CloseLittleOnEscape(ModifierKeys mods) => LiftedSpace == null && mods == ModifierKeys.None;

    internal void KeepLittlePage() => _ = KeepLittlePageIn(ChosenLinkSpace);

    internal async Task<bool> KeepLittlePageIn(Guid? selected)
    {
        if (!LittlePreview || littleKeeping || closed || Active is not { Private: false } tab || PrivateWindow ||
            !Uri.TryCreate(tab.Url, UriKind.Absolute, out var address) || !ConfirmDocuments()) return false;
        var originalAddress = tab.Url;
        CloseLittleMenu();
        littleKeeping = true;
        try
        {
            var destinationSpace = selected is Guid id ? app.LinkSpaces().FirstOrDefault(space => space.Id == id) : null;
            if (selected.HasValue && destinationSpace == null)
            {
                if (selected == ChosenLinkSpace && Prefs.UsesSpaces && address.Scheme is "http" or "https")
                {
                    LittleTransferred = true;
                    app.ShowLinkChooser(address);
                    CloseRequested();
                }
                return false;
            }
            if (selected.HasValue && !Prefs.UsesSpaces) return false;
            var profile = App.ProfileName(destinationSpace?.Profile ?? CurrentProfile);
            var landing = destinationSpace?.SignInStore(profile) ?? app.NextRegularWindow(profile)?.CurrentSignInStore ?? profile;
            var sameProfile = profile == CurrentProfile && landing == CurrentSignInStore;
            if (!sameProfile)
            {
                if (address.Scheme is not ("http" or "https")) return false;
                var page = ActivePage;
                var navigation = page?.SleepDocument;
                var check = page == null ? null : await page.CheckSleep();
                if (!StillHere()) return false;
                var label = destinationSpace?.Name ?? "the destination space";
                if ((check is not { Typed: false } || documents.ContainsKey(tab.Id)) &&
                    MessageBox.Show(this, $"This page will reopen with the sign-ins of {label}. Unsaved form entries may be lost.",
                        $"Open in {label}?", MessageBoxButton.OKCancel, MessageBoxImage.Question,
                        MessageBoxResult.Cancel) != MessageBoxResult.OK) return false;
                if (!StillHere()) return false;

                bool StillHere() => !closed && Active == tab && tab.Url == originalAddress && ActivePage == page &&
                    page?.SleepDocument == navigation;
            }
            if (ActivePage is { } active && PageFillsScreen(active)) return false;
            var destination = selected is Guid chosen ? app.FindChosenLinkWindow(chosen) : app.RegularWindow(profile);
            if (destination == null || destination.CurrentProfile != profile || destination.CurrentSignInStore != landing ||
                destination.PrivateWindow || destination.Transient ||
                selected.HasValue && destination.CurrentLinkSpace != selected) return false;
            if (sameProfile)
            {
                if (!destination.ReceiveLittlePage(this, tab)) return false;
            }
            else destination.OpenTab(Address.WithoutCredentials(address).AbsoluteUri);
            LittleTransferred = true;
            CloseRequested();
            app.Dirty();
            return true;
        }
        finally { littleKeeping = false; }
    }

    private bool ReceiveLittlePage(BrowserWindow source, Tab tab)
    {
        var row = browser.Space;
        var tabs = row.Tabs;
        if (tabs.Exists(item => item.Id == tab.Id) || !source.TransferLittlePage(tab, this)) return false;
        var after = Active;
        var split = after == null ? null : row.Splits.Find(pair => pair.Contains(after.Id));
        var index = after == null || after.IsPin ? tabs.FindLastIndex(item => item.IsPin) :
            split == null ? tabs.IndexOf(after) : tabs.FindLastIndex(item => split.Contains(item.Id));
        tab.GroupId = null;
        tab.OpenedFrom = null;
        tab.LinkOpener = null;
        tabs.Insert(index + 1, tab);
        Select(tab);
        return true;
    }

    internal static string LittleSiteLabel(Uri? committed, Uri? opener = null)
    {
        var site = committed is { Scheme: not ("about" or "blob") } ? committed : opener;
        if (site == null || site.AbsoluteUri == Address.Blank) return "";
        var host = site.IdnHost;
        if (host.StartsWith("www.", StringComparison.OrdinalIgnoreCase)) host = host[4..];
        return site.Scheme switch
        {
            "https" => host,
            "http" => "Not secure — " + host,
            "chrome-extension" or "webkit-extension" or "edge-extension" => "Extension page",
            _ => "Not a website"
        };
    }

    private (string Label, IReadOnlyList<LinkChooser.Row> Others) LittleChoices()
    {
        if (!Prefs.UsesSpaces || PrivateWindow || Active?.Private == true) return ("Open in Search", []);
        var rows = LinkChooser.Rows(app.LinkSpaces(), id => app.Library(id).ProfileLabel);
        if (rows.Count < 2) return ("Open in Search", []);
        var home = ChosenLinkSpace ?? app.NextRegularWindow(CurrentProfile)?.CurrentLinkSpace ?? app.FrontLinkSpace;
        var here = rows.FirstOrDefault(row => row.Space == home);
        return (here == null ? "Open in Search" : $"Open in {here.Name}", rows.Where(row => row != here).ToArray());
    }

    private bool LittleMenuBindingAvailable => !Shortcuts.Any(shortcut => Prefs.Shortcuts.TryGetValue(shortcut.Id, out var custom) &&
        ParseShortcut(custom, out var key, out var mods) && key == Key.O && mods == (Ctrl | Shift));

    private FrameworkElement MakeLittleStrip()
    {
        var (label, others) = LittleChoices();
        if (LittleMenuOpen && !others.SequenceEqual(littleSpaceRows)) CloseLittleMenu();
        var strip = new DockPanel { Height = LittleHeaderHeight, Margin = new Thickness(8, 0, 10, 0) };
        var controls = MakeWindowControls(false);
        controls.Margin = new Thickness(6.5, 0, 9.5, 0);
        DockPanel.SetDock(controls, Dock.Left);
        strip.Children.Add(controls);

        var actions = new StackPanel { Orientation = Orientation.Horizontal };
        var keepText = Design.Text(label, size: 11.5);
        keepText.MaxWidth = 180;
        var keep = Design.Button(keepText, "Open in Search (Ctrl+O)", KeepLittlePage);
        keep.ToolTip = $"{label} (Ctrl+O)";
        keep.MinHeight = 0;
        keep.Padding = new Thickness(8, 3, others.Count == 0 ? 8 : 6, 3);
        keep.Tag = new CornerRadius(0);
        AutomationProperties.SetAcceleratorKey(keep, "Ctrl+O");
        AutomationProperties.SetHelpText(keep, label);
        actions.Children.Add(keep);
        littleMenuToggle = null;
        if (others.Count > 0)
        {
            var divider = new Border { Width = 1 };
            Design.Use(divider, Border.BackgroundProperty, "Hairline");
            actions.Children.Add(divider);
            var more = Design.Button(Symbols.Draw(LittleMenuOpen ? "chevron.up" : "chevron.down", size: 9),
                "Open in Another Space", ToggleLittleMenu);
            more.ToolTip = LittleMenuBindingAvailable ? "Open in Another Space (Ctrl+Shift+O)" : "Open in Another Space";
            if (LittleMenuBindingAvailable) AutomationProperties.SetAcceleratorKey(more, "Ctrl+Shift+O");
            more.MinHeight = 0;
            more.Padding = new Thickness(5, 0, 5, 0);
            more.Tag = new CornerRadius(0);
            littleMenuToggle = more;
            actions.Children.Add(more);
        }
        // Both halves share the same clip, including their hover backgrounds.
        actions.SizeChanged += (_, e) =>
        {
            var radius = Math.Min(e.NewSize.Width, e.NewSize.Height) / 2;
            actions.Clip = new RectangleGeometry(new Rect(e.NewSize), radius, radius);
        };
        var pill = new CapsuleBorder
        {
            Child = actions, BorderThickness = new Thickness(1),
            VerticalAlignment = VerticalAlignment.Center
        };
        Design.Use(pill, Border.BackgroundProperty, "Ground");
        Design.Use(pill, Border.BorderBrushProperty, "Hairline");
        DockPanel.SetDock(pill, Dock.Right);
        if (Active?.Private != true) strip.Children.Add(pill);

        var drag = DragArea();
        littleDragArea = drag;
        drag.PreviewMouseLeftButtonDown += (_, args) =>
        {
            if (!LittleMenuOpen) return;
            CloseLittleMenu();
            args.Handled = true;
        };
        var title = LittleSiteLabel(littleCommitted, littleOpenerSite);
        var site = Design.Text(title, "Muted", 12.5);
        site.HorizontalAlignment = HorizontalAlignment.Center;
        site.Margin = new Thickness(8, 0, 8, 0);
        site.ToolTip = title.Length == 0 ? null : title;
        drag.Children.Add(site);
        strip.Children.Add(drag);
        var band = new Border { Child = strip, BorderThickness = new Thickness(0, 0, 0, 1) };
        Design.Use(band, Border.BackgroundProperty, "Ground");
        Design.Use(band, Border.BorderBrushProperty, "Hairline");
        return band;
    }

    private void ToggleLittleMenu()
    {
        if (LittleMenuOpen) { CloseLittleMenu(); return; }
        if (littleMenuLayer is not { } layer || LittleChoices().Others is not { Count: > 0 } rows) return;
        littleSpaceRows = rows;
        littleMarked = -1;

        var dismissal = new Border { Background = Brushes.Transparent };
        dismissal.MouseDown += (_, args) => { args.Handled = true; CloseLittleMenu(); };
        layer.Children.Add(dismissal);

        var entries = new StackPanel { Margin = new Thickness(4) };
        var grouped = rows.Select(row => row.ProfileId).Distinct().Skip(1).Any();
        string? profile = null;
        foreach (var row in rows)
        {
            if (grouped && profile != row.ProfileId)
            {
                profile = row.ProfileId;
                var heading = Design.Text(row.Profile, "Muted", 11);
                heading.MaxWidth = 200;
                heading.HorizontalAlignment = HorizontalAlignment.Left;
                heading.Margin = new Thickness(9, 5, 9, 1);
                entries.Children.Add(heading);
            }
            var content = new DockPanel();
            var icon = Design.Icon(LinkSpaceGlyph(row.Symbol));
            if (!SystemParameters.HighContrast && row.Tint != null && ParseColor(row.Tint) is { } tint)
                icon.Foreground = new SolidColorBrush(tint);
            icon.Width = 16;
            icon.Margin = new Thickness(0, 0, 8, 0);
            content.Children.Add(icon);
            var name = Design.Text(row.Name);
            name.MaxWidth = 200;
            content.Children.Add(name);
            var entry = Design.Button(content, $"{row.Profile} › {row.Name}", () => _ = KeepLittlePageIn(row.Space));
            entry.Padding = new Thickness(9, 1, 9, 1);
            entry.MinHeight = 26;
            entry.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            littleSpaceButtons.Add(entry);
            entries.Children.Add(entry);
        }

        var list = new ScrollViewer
        {
            Content = entries, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Focusable = false
        };
        AutomationProperties.SetName(list, "Open in Another Space");
        littleMenuList = list;
        var surface = new Border
        {
            Child = list, CornerRadius = new CornerRadius(10), BorderThickness = new Thickness(1),
            Margin = new Thickness(0, 4, 10, 12), HorizontalAlignment = HorizontalAlignment.Right,
            VerticalAlignment = VerticalAlignment.Top
        };
        Design.Use(surface, Border.BackgroundProperty, "Ground");
        Design.Use(surface, Border.BorderBrushProperty, "Hairline");
        layer.Children.Add(surface);
        layer.Visibility = Visibility.Visible;
        if (!Prefs.InstantMotion && SystemParameters.ClientAreaAnimation)
            surface.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(110)));
        UpdateLittleMenuToggle();
    }

    private void CloseLittleMenu()
    {
        if (littleMenuLayer == null || !LittleMenuOpen) return;
        var restoreFocus = littleMenuList?.IsKeyboardFocusWithin == true;
        littleMenuLayer.Visibility = Visibility.Collapsed;
        littleMenuLayer.Children.Clear();
        littleMenuList = null;
        littleSpaceButtons.Clear();
        littleSpaceRows = [];
        littleMarked = -1;
        UpdateLittleMenuToggle();
        if (restoreFocus && IsActive) littleMenuToggle?.Focus();
    }

    private void UpdateLittleMenuToggle()
    {
        if (littleMenuToggle == null) return;
        littleMenuToggle.Content = Symbols.Draw(LittleMenuOpen ? "chevron.up" : "chevron.down", size: 9);
        if (LittleMenuOpen) Design.Use(littleMenuToggle, Control.BackgroundProperty, "Wash");
        else littleMenuToggle.Background = Brushes.Transparent;
    }

    private void MoveLittleMark(int step)
    {
        if (littleMarked >= 0) littleSpaceButtons[littleMarked].Background = Brushes.Transparent;
        littleMarked = littleMarked < 0 ? (step > 0 ? 0 : littleSpaceRows.Count - 1) :
            Math.Clamp(littleMarked + step, 0, littleSpaceRows.Count - 1);
        var button = littleSpaceButtons[littleMarked];
        Design.Use(button, Control.BackgroundProperty, "Wash");
        button.BringIntoView();
    }

    private bool TakeLittleMenuKey(Key key, ModifierKeys mods)
    {
        if (!LittlePreview || cyclingRecent) return false;
        if (key == Key.O && mods == (Ctrl | Shift) && LittleMenuBindingAvailable &&
            (LittleMenuOpen || LittleChoices().Others.Count > 0))
        {
            ToggleLittleMenu();
            return true;
        }
        if (LittleMenuOpen && mods == ModifierKeys.None)
        {
            switch (key)
            {
                case Key.Escape: CloseLittleMenu(); return true;
                case Key.Down: MoveLittleMark(1); return true;
                case Key.Up: MoveLittleMark(-1); return true;
                case Key.Enter:
                    var row = littleSpaceRows.ElementAtOrDefault(littleMarked);
                    CloseLittleMenu();
                    if (row != null) _ = KeepLittlePageIn(row.Space);
                    return true;
            }
        }
        if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftShift or Key.RightShift or Key.LeftAlt or Key.RightAlt) return false;
        CloseLittleMenu();
        if (key == Key.O && mods == Ctrl)
        {
            _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, KeepLittlePage);
            return true;
        }
        if (key != Key.W || mods != Ctrl) return false;
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, CloseRequested);
        return true;
    }

    private bool TakeLittleShortcut(string id)
    {
        switch (id)
        {
            case "nextTabBracket":
            case "previousTabBracket":
                var step = id == "nextTabBracket" ? 1 : -1;
                var windows = app.LittleWindows().Where(window => !window.PrivateWindow &&
                    window.CurrentProfile == CurrentProfile).ToArray();
                var index = Array.IndexOf(windows, this);
                if (windows.Length > 1 && index >= 0)
                    _ = Dispatcher.BeginInvoke(DispatcherPriority.Input,
                        () => app.SwitchTo(windows[(index + step + windows.Length) % windows.Length]));
                return true;
            case "paste":
                _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () => _ = PasteIntoLittle());
                return true;
            case "closeTab": case "closeWindow": case "quit": case "back": case "forward": case "copy":
            case "file.share": case "tabs.copyMarkdown": case "edit.copyCleanLink": case "reload": case "reloadOrigin":
            case "view.dusk": case "view.duskPause":
            case "bookmark": case "reader": case "print": case "zoomIn": case "zoomOut": case "zoomReset":
                return false;
            default:
                return true;
        }
    }

    private async Task PasteIntoLittle()
    {
        if (Keyboard.FocusedElement is System.Windows.Controls.Primitives.TextBoxBase textField)
        {
            ApplicationCommands.Paste.Execute(null, textField);
            return;
        }
        if (ActivePage is not { } page || page.Core == null) return;
        const string editable = """
            (() => {
              let focus = document.activeElement;
              while (focus?.shadowRoot?.activeElement) focus = focus.shadowRoot.activeElement;
              if (focus?.matches('iframe, frame')) return null;
              return document.designMode === 'on' || !!focus?.isContentEditable ||
                !!focus?.matches('input:not([type]),input[type=text],input[type=search],input[type=email],input[type=url],input[type=tel],input[type=password],textarea');
            })()
            """;
        var navigation = page.SleepDocument;
        var typing = await page.Execute(editable);
        if (closed || !IsActive || ActivePage != page || page.SleepDocument != navigation || typing is not ("true" or "false")) return;
        try
        {
            if (!Clipboard.ContainsText()) return;
            var text = Clipboard.GetText();
            if (typing == "true")
                await page.Execute($$"""
                    if ({{editable}} === true) document.execCommand('insertText', false, {{JsonSerializer.Serialize(text)}});
                    """);
            else if (!string.IsNullOrWhiteSpace(text))
            {
                var target = Address.Destination(text.Trim(), Prefs.Engine, Library.SiteSearches);
                if (Address.IsWebContent(target)) Navigate(target.AbsoluteUri);
            }
        }
        catch (COMException) { Status("The clipboard is busy."); }
    }
}
