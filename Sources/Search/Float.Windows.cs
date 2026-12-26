using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private Guid[] lastVideoPanes = [];
    private TabPage.Movie? movie;
    private FloatingVideo? floatingVideo;
    private FloatReason liftedFor;
    private int floatRevision;
    private bool returningToVideo, windowAway;
    private int movieCommands;
    private readonly SemaphoreSlim movieRefresh = new(1);
    private TabPage[]? lifting;
    private readonly DispatcherTimer floatPulse = new() { Interval = TimeSpan.FromMilliseconds(500) };
    private readonly DispatcherTimer awayPulse = new() { Interval = TimeSpan.FromMilliseconds(600) };
    internal Window? FloatingVideoWindow => floatingVideo;
    internal bool CheckingForVideo => lifting != null;
    internal bool IsFloating(TabPage target) => movie?.Page == target && !movie.Native;

    private void SetupFloatingVideo()
    {
        floatPulse.Tick += async (_, _) => await RefreshMovie();
        awayPulse.Tick += (_, _) => CheckWindowAway();
        StateChanged += (_, _) => CheckWindowAway();
        LocationChanged += (_, _) => { if (!app.IsTest && IsLoaded) CheckWindowAway(); };
        Deactivated += (_, _) =>
        {
            if (!app.IsTest && Prefs.FloatsAway && !closed && IsVisible &&
                VisibleVideoPanes().Any(target => target.MayHaveVideo)) awayPulse.Start();
        };
        Activated += (_, _) => { awayPulse.Stop(); CheckWindowAway(); };
        IsVisibleChanged += (_, _) =>
        {
            if (!IsVisible)
            {
                awayPulse.Stop();
                windowAway = false;
                CancelFloatRequest();
                LandVideo();
            }
        };
        Closed += (_, _) =>
        {
            awayPulse.Stop();
            floatPulse.Stop();
            CancelFloatRequest();
            LandVideo();
        };
    }

    private IEnumerable<TabPage> VisibleVideoPanes() => browser.Space.Panes
        .OrderByDescending(id => id == Active?.Id).Select(id => web.GetValueOrDefault(id)).OfType<TabPage>();

    private void CheckWindowAway()
    {
        if (closed || !IsVisible || app.IsExiting) return;
        var away = Prefs.FloatsAway && (WindowState == WindowState.Minimized ||
            !app.IsTest && !IsActive && OutOfSight(new WindowInteropHelper(this).Handle));
        if (windowAway == away) return;
        windowAway = away;
        if (away) _ = LiftVideo(VisibleVideoPanes(), FloatReason.LeaveWindow);
        else if (liftedFor == FloatReason.LeaveWindow)
        {
            CancelFloatRequest();
            if (movie is { } current && browser.Space.Panes.Contains(current.Page.Tab.Id)) LandVideo();
        }
    }

    // Only lift for an off-screen window or when a foreground window covers
    // it completely. Another application on a second monitor leaves it alone.
    private static bool OutOfSight(IntPtr window)
    {
        if (window == IntPtr.Zero || !GetWindowRect(window, out var r)) return false;
        var rect = System.Drawing.Rectangle.FromLTRB(r.Left + 8, r.Top + 8, r.Right - 8, r.Bottom - 8);
        if (!Forms.Screen.AllScreens.Any(s => s.Bounds.IntersectsWith(rect))) return true;
        var front = GetForegroundWindow();
        return front != IntPtr.Zero && front != window && GetWindowRect(front, out var f) &&
            f.Left <= rect.Left && f.Top <= rect.Top && f.Right >= rect.Right && f.Bottom >= rect.Bottom;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct WindowRect { internal int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr window, out WindowRect bounds);
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();

    // Called before the old pane tree is disconnected. A focus change inside
    // a split leaves all of its panes visible and cannot start a second movie.
    private void SyncFloatingVideo()
    {
        var before = lastVideoPanes;
        var now = lastVideoPanes = browser.Space.Panes.OrderByDescending(id => id == Active?.Id).ToArray();
        if (!IsVisible || closed || returningToVideo) return;
        if (lifting != null && (Active?.Private == true || liftedFor == FloatReason.LeaveTab &&
            lifting.Any(target => now.Contains(target.Tab.Id)))) CancelFloatRequest();
        if (movie is { } showing)
        {
            var id = showing.Page.Tab.Id;
            if (now.Contains(id) && !before.Contains(id) ||
                liftedFor != FloatReason.Command && !CanLift(showing.Page, liftedFor)) LandVideo();
            else floatingVideo?.UpdateControls(showing);
            return;
        }
        if (lifting != null || !Prefs.FloatsOnLeave && !Prefs.MeetPiP || Active?.Private == true) return;
        var leaving = before.Where(id => !now.Contains(id)).Select(id => web.GetValueOrDefault(id)).OfType<TabPage>();
        _ = LiftVideo(leaving, FloatReason.LeaveTab);
    }

    private bool CanLift(TabPage target, FloatReason reason)
    {
        var tab = target.Tab;
        return !closed && !app.IsExiting && !target.IsDisposed && !target.IsPeek &&
            !target.Loading && !PageFillsScreen(target) && target.Source is { } uri &&
            (reason == FloatReason.Command || !Transient && Active?.Private != true &&
                (target.MayHaveVideo || MeetPiP.Applies(uri))) &&
            FloatPolicy.MayLift(Prefs, uri, reason, tab.Private, Site(target, uri)?.NoFloat == true);
    }

    private void CancelFloatRequest()
    {
        floatRevision++;
        lifting = null;
    }

    internal void ForgetFloatingVideo(TabPage target)
    {
        if (lifting?.Contains(target) == true) CancelFloatRequest();
        if (movie?.Page == target) LandVideo();
    }

    internal Task<bool> ToggleFloatingVideo(TabPage target)
    {
        var displaying = app.Windows.OfType<BrowserWindow>().FirstOrDefault(w => w.movie != null);
        if (displaying != null)
        {
            displaying.LandVideo();
            return Task.FromResult(true);
        }
        if (lifting != null || !browser.Space.Panes.Contains(target.Tab.Id)) return Task.FromResult(false);
        return LiftVideo(VisibleVideoPanes().Prepend(target).Distinct(), FloatReason.Command);
    }

    private async Task<bool> LiftVideo(IEnumerable<TabPage> pages, FloatReason reason)
    {
        var automatic = reason != FloatReason.Command;
        if (closed || !IsVisible || app.IsExiting || app.Windows.OfType<BrowserWindow>().Any(w =>
            w.movie != null || w.lifting != null || automatic && w.web.Keys.Any(w.Players.IsPictured))) return false;
        var targets = pages.Where(page => CanLift(page, reason)).ToArray();
        if (targets.Length == 0) return false;
        var revision = ++floatRevision;
        lifting = targets;
        liftedFor = reason;
        foreach (var target in targets) Players.Holds.Begin(target.Tab.Id);
        try
        {
            foreach (var target in targets)
            {
                if (revision != floatRevision) return false;
                if (!CanLift(target, reason)) continue;
                var found = await target.LiftMovie(automatic, Prefs.FloatStyle == FloatStyle.System,
                    Prefs.MeetPiP && MeetPiP.Applies(target.Source));
                if (found == null) continue;
                if (found.EndedNative) return true;
                var stillHere = browser.Space.Panes.Contains(target.Tab.Id);
                if (revision != floatRevision || !found.Current || !CanLift(target, reason) ||
                    reason == FloatReason.LeaveTab && stillHere || reason != FloatReason.LeaveTab && !stillHere)
                {
                    await found.Return();
                    return false;
                }
                movie = found;
                Players.Picture(target.Tab.Id, true);
                if (!found.Native)
                {
                    var panel = floatingVideo = new FloatingVideo(this, app, found);
                    panel.Open();
                }
                floatPulse.Start();
                _ = RefreshMovie();
                return true;
            }
        }
        catch (Exception error) when (error is InvalidOperationException or ArgumentException or COMException)
        {
            if (floatRevision == revision) LandVideo();
        }
        finally
        {
            if (revision == floatRevision) lifting = null;
            foreach (var target in targets) Players.Holds.End(target.Tab.Id);
            app.MediaKeysSettingChanged();
            RefreshPlayers();
        }
        if (!automatic && !closed) Status("Nothing is playing here");
        return false;
    }

    internal async Task RefreshMovie(string command = "")
    {
        if (movie is not { } current) return;
        var playback = command.Length != 0;
        if (playback)
        {
            movieCommands++;
            await movieRefresh.WaitAsync();
        }
        else if (!movieRefresh.Wait(0)) return;
        try
        {
            if (movie != current) return;
            await current.Refresh(command);
            if (movie != current) return;
            if (!current.Available || !current.Current || !CanLift(current.Page, liftedFor)) LandVideo();
            else if (movieCommands == (playback ? 1 : 0)) floatingVideo?.UpdateControls(current);
        }
        finally
        {
            if (playback) movieCommands--;
            movieRefresh.Release();
        }
    }

    internal void LandVideo(bool visit = false)
    {
        if (movie is not { } current) return;
        var target = current.Page;
        movie = null;
        floatPulse.Stop();
        var panel = floatingVideo;
        floatingVideo = null;
        panel?.ReleaseMovie();
        Players.Picture(target.Tab.Id, false);
        _ = current.Return();
        app.MediaKeysSettingChanged();
        RefreshPlayers();
        if (!visit || closed || target.IsDisposed || app.IsExiting) return;
        var home = browser.Session.Spaces.FirstOrDefault(space => space.Tabs.Contains(target.Tab));
        if (home == null) return;
        returningToVideo = true;
        try
        {
            if (home != browser.Space) ChangeSpace(home);
            Select(target.Tab, focus: !app.IsTest);
            if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
            if (!app.IsTest) Activate();
        }
        finally { returningToVideo = false; }
    }

    private void AddFloatChoice(StackPanel panel, TabPage target, Uri uri)
    {
        if (!FloatPolicy.OffersChoice(Prefs, uri, target.Tab.Private)) return;
        var toggle = new CheckBox
        {
            Content = "Float videos here", Margin = new Thickness(0, 7, 0, 0),
            IsChecked = Site(target, uri)?.NoFloat != true
        };
        Design.Use(toggle, Control.ForegroundProperty, "Ink");
        toggle.Click += (_, _) =>
        {
            if (!target.IsDisposed && target.Source?.IdnHost == uri.IdnHost)
                SetGround(target.Profile, uri, toggle.IsChecked != true);
        };
        panel.Children.Add(toggle);
    }

    private void AddGroundCommand(ContextMenu menu, Tab tab)
    {
        if (!Uri.TryCreate(tab.Url, UriKind.Absolute, out var uri) || !FloatPolicy.OffersChoice(Prefs, uri, tab.Private)) return;
        var profile = browser.Session.Spaces.FirstOrDefault(space => space.Tabs.Contains(tab))?.Profile;
        if (profile == null) return;
        var was = app.Library(profile).Sites.GetValueOrDefault(uri.IdnHost)?.NoFloat == true;
        var button = new MenuItem { Header = (was ? "Enable" : "Disable") + " Picture in Picture on This Site" };
        button.Click += (_, _) => SetGround(profile, uri, !was);
        menu.Items.Add(button);
    }

    private void SetGround(string profile, Uri uri, bool on)
    {
        app.Library(profile).Site(uri).NoFloat = on;
        if (on)
            foreach (var window in app.Windows.OfType<BrowserWindow>().ToArray())
                if (window.movie?.Page is { } page && page.Profile == profile && page.Source?.IdnHost == uri.IdnHost)
                    window.LandVideo();
        app.Dirty();
    }
}
