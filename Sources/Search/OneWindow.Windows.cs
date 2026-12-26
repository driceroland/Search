namespace Search.Windows;

internal sealed partial class App
{
    private readonly HashSet<BrowserWindow> closingProfileWindows = [];

    private IEnumerable<BrowserWindow> ProfileWindows =>
        windows.Where(window => window.CanMergeProfiles);

    private IEnumerable<BrowserWindow> ProfileSiblings(BrowserWindow window) =>
        window.ProfileMergeId is { } merge
            ? ProfileWindows.Where(other => other != window && other.ProfileMergeId == merge)
            : [];

    private bool CanJoinProfiles(BrowserWindow window) => Prefs.ProfilesInOneWindow && window.CanMergeProfiles;

    internal IEnumerable<BrowserWindow> TuckedPlayerWindows(BrowserWindow frontWindow) =>
        CanJoinProfiles(frontWindow) && !frontWindow.IsTucked && frontWindow.Active?.Private != true
            ? ProfileSiblings(frontWindow).Where(window => window.IsTucked && window.Active?.Private != true)
            : [];

    internal void RefreshTuckedPlayer(BrowserWindow owner)
    {
        if (!Prefs.ProfilesInOneWindow || !owner.IsTucked) return;
        var frontWindow = ProfileSiblings(owner).FirstOrDefault(window => !window.IsTucked);
        frontWindow?.RefreshPlayers();
    }

    internal IReadOnlyList<Workspace> OneWindowSpaces(BrowserWindow from)
    {
        if (!CanJoinProfiles(from)) return from.SpaceRows;
        var candidates = ProfileWindows.SelectMany(window => window.SpaceRows).ToArray();
        var profiles = Prefs.OneWindowProfileOrder.Concat(candidates.Select(space => ProfileName(space.Profile)))
            .Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        if (!Prefs.OneWindowProfileOrder.Contains("Default") && profiles.Remove("Default"))
            profiles.Insert(0, "Default");
        if (!profiles.SequenceEqual(Prefs.OneWindowProfileOrder))
            Prefs.OneWindowProfileOrder = profiles;
        var preferred = new[] { from }.Concat(ProfileSiblings(from)).SelectMany(window => window.SpaceRows)
            .Concat(candidates).ToLookup(space => ProfileName(space.Profile), StringComparer.OrdinalIgnoreCase);
        return profiles.SelectMany(profile => preferred[profile].DistinctBy(space => space.Id)).ToArray();
    }

    internal BrowserWindow OpenProfileSpace(BrowserWindow from, string name)
    {
        var space = new Workspace { Name = name };
        space.Profile = "Profile-" + space.Id.ToString("N");
        var window = OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] }, show: false);
        if (CanJoinProfiles(from))
            JoinProfileWindows(from, window);
        else
            ShowFront(window);
        SpacesChanged();
        return window;
    }

    internal bool TryJoinProfile(BrowserWindow from, string profile)
    {
        profile = ProfileName(profile);
        if (!CanJoinProfiles(from) || profile == from.CurrentProfile) return false;
        var sibling = ProfileSiblings(from).FirstOrDefault(window => window.CurrentProfile == profile);
        if (sibling != null)
        {
            JoinProfileWindows(from, sibling);
            return true;
        }

        var candidates = ProfileWindows.Where(window => window.SpaceRows.Any(space => ProfileName(space.Profile) == profile));
        var owner = candidates.LastOrDefault(window => window.ProfileMergeId == null && !window.WindowFillsScreen)
            ?? candidates.LastOrDefault();
        if (owner == null) return false;
        if (owner.CurrentProfile != profile)
        {
            var space = owner.SpaceRows.First(item => ProfileName(item.Profile) == profile);
            return TryJoinProfileSpace(from, space);
        }
        JoinOrShowProfile(from, owner);
        return true;
    }

    internal bool TryJoinProfileSpace(BrowserWindow from, Workspace space, bool precise = false, int? direction = null) =>
        TryJoinProfileSpace(from, space, out _, precise, direction);

    private bool TryJoinProfileSpace(BrowserWindow from, Workspace space, out BrowserWindow? target,
        bool precise = false, int? direction = null)
    {
        target = null;
        if (!CanJoinProfiles(from)) return false;
        if (from.SpaceRows.Contains(space) && ProfileName(space.Profile) == from.CurrentProfile) return false;
        var owner = ProfileSiblings(from).Concat([from]).Concat(ProfileWindows)
            .FirstOrDefault(window => window.SpaceRows.Contains(space));
        if (owner == null) return false;
        if (owner.CurrentProfile != ProfileName(space.Profile))
        {
            var session = owner.DetachProfileSpaces(space);
            if (session == null) return true;
            owner = OpenWindow(session, show: false);
        }
        if (owner.ActiveProfileSpace != space) owner.ChangeSpace(space, precise);
        JoinOrShowProfile(from, owner);
        if (direction is { } step) owner.AnimateProfileArrival(step, precise);
        target = owner;
        return true;
    }

    internal BrowserWindow? ShowOneWindowSpace(BrowserWindow owner, Workspace space)
    {
        if (!owner.SpaceRows.Contains(space)) return null;
        if (front is { } from && TryJoinProfileSpace(from, space, out var target)) return target;
        if (TryJoinProfileSpace(owner, space, out target)) return target;
        ShowFront(owner);
        if (owner.ActiveProfileSpace != space) owner.ChangeSpace(space);
        return owner;
    }

    private void JoinOrShowProfile(BrowserWindow from, BrowserWindow target)
    {
        if (target == from) return;
        if (from.CurrentProfile != target.CurrentProfile &&
            (target.ProfileMergeId == from.ProfileMergeId || target.ProfileMergeId == null && !target.WindowFillsScreen) &&
            !ProfileSiblings(from).Any(sibling => sibling != target && sibling.CurrentProfile == target.CurrentProfile))
            JoinProfileWindows(from, target);
        else
            ShowFront(target);
    }

    internal BrowserWindow ShowOneWindowTarget(BrowserWindow target)
    {
        if (!target.IsTucked) return target;
        var head = ProfileSiblings(target).FirstOrDefault(window => !window.IsTucked);
        if (head != null) JoinProfileWindows(head, target);
        else target.SetProfileMerge(null, tucked: false);
        return target;
    }

    private void JoinProfileWindows(BrowserWindow from, BrowserWindow target)
    {
        var merge = from.ProfileMergeId ?? Guid.NewGuid();
        // WPF full screen uses a borderless HWND. Prepare the replacement at
        // the same bounds while both profiles keep their original controllers.
        var immersive = from.WindowFillsScreen;
        target.PlaceOverProfileWindow(from, immersive);
        target.SetProfileMerge(merge, tucked: false);
        from.SetProfileMerge(merge, tucked: true);
        if (!target.IsVisible) target.Show();
        if (!IsTest) target.Activate();
        front = target;
        from.Hide();
        from.LeaveProfileFullScreen();
        from.ShowInTaskbar = false;
        target.RefreshPlayers();
        Dirty();
    }

    internal BrowserWindow? RestoreOneWindowSessions(IEnumerable<WindowSession> sessions, bool show)
    {
        var restored = OneWindow.Restore(sessions, Prefs.ProfilesInOneWindow, ProfileName);
        var visible = new List<BrowserWindow>();
        foreach (var session in restored)
        {
            var window = OpenWindow(session, show: false);
            window.SetProfileMerge(session.MergeId, session.Tucked);
            if (!session.Tucked) visible.Add(window);
        }
        if (show)
            foreach (var window in visible) window.Show();
        var first = visible.FirstOrDefault();
        if (first != null) front = first;
        return first;
    }

    internal void UnmergeProfileWindows()
    {
        if (Prefs.ProfilesInOneWindow) return;
        foreach (var window in ProfileWindows.Where(window => window.ProfileMergeId != null || window.IsTucked).ToArray())
        {
            var tucked = window.IsTucked;
            window.SetProfileMerge(null, tucked: false);
            if (tucked) window.UntuckProfileWindow();
            window.RefreshPlayers();
        }
    }

    internal bool ConfirmOneWindowClose(BrowserWindow window) =>
        closingProfileWindows.Contains(window) || ProfileSiblings(window).All(other => other.ConfirmDocuments());

    internal bool IsClosingOneWindowMember(BrowserWindow window) => closingProfileWindows.Contains(window);

    internal IEnumerable<ClosedWindows.Entry> OneWindowClosedEntries(string profile) =>
        RecentlyClosedWindows.Entries.Where(entry => entry.Profile == profile || entry.Session.MergedWindows.Count > 0)
            .OrderByDescending(entry => entry.At);

    internal bool TryCloseOneWindow(BrowserWindow window)
    {
        if (closingProfileWindows.Remove(window))
        {
            windows.Remove(window);
            return true;
        }
        if (window.ProfileMergeId == null) return false;
        var siblings = ProfileSiblings(window).ToArray();
        if (siblings.Length == 0) return false;
        if (window.IsTucked)
        {
            // Removing a background profile leaves the active member in place.
            windows.Remove(window);
            if (siblings.Length == 1) siblings[0].SetProfileMerge(null, tucked: false);
            siblings.FirstOrDefault(other => !other.IsTucked)?.RefreshPlayers();
            Dirty();
            return true;
        }

        var closed = window.Capture();
        var kept = siblings.Select(other => other.Capture()).ToList();
        windows.Remove(window);
        foreach (var other in siblings)
        {
            closingProfileWindows.Add(other);
            other.CloseRequested();
        }
        if (front == window || front?.IsClosed == true)
            front = ProfileWindows.LastOrDefault(other => !other.IsTucked);
        if (!ProfileWindows.Any())
            closedWindows = [closed, .. kept];
        else if (Prefs.SaveHistory)
        {
            closed.MergedWindows = kept;
            RecentlyClosedWindows.Remember(closed, window.CurrentProfile);
        }
        Dirty();
        return true;
    }

    internal bool DeleteOneWindowProfile(BrowserWindow window)
    {
        var next = ProfileSiblings(window).FirstOrDefault();
        if (next == null || !window.ConfirmDocuments()) return false;
        if (!window.IsTucked) JoinProfileWindows(window, next);
        closingProfileWindows.Add(window);
        window.CloseRequested();
        foreach (var space in window.SpaceRows) Fetches.ForgetFolder(space.Id);
        if (!ProfileSiblings(next).Any()) next.SetProfileMerge(null, tucked: false);
        next.RefreshPlayers();
        Dirty();
        return true;
    }
}

internal sealed partial class BrowserWindow
{
    internal bool CanMergeProfiles => !PrivateWindow && !Transient && !closed;
    internal Guid? ProfileMergeId => browser.Session.MergeId;
    internal bool IsTucked => browser.Session.Tucked;
    internal Workspace ActiveProfileSpace => browser.Space;

    private IEnumerable<(BrowserWindow Owner, Tab Tab, TabPage Page)> ProfilePlayerRows()
    {
        foreach (var owner in new[] { this }.Concat(app.TuckedPlayerWindows(this)))
            foreach (var tab in owner.Players.Rows(Prefs, owner.SpaceRows, owner.browser.Space,
                owner.PrivateWindow || owner.Active?.Private == true, includeActive: owner != this))
                if (owner.web.TryGetValue(tab.Id, out var page) && !page.IsDisposed && page.Profile == owner.CurrentProfile)
                    yield return (owner, tab, page);
    }

    private void ShowProfilePlayer(BrowserWindow owner, Tab tab)
    {
        if (owner != this)
        {
            if (owner.IsClosed || !owner.IsTucked || owner.ProfileMergeId != ProfileMergeId || tab.Private) return;
            app.ShowOneWindowTarget(owner);
        }
        owner.GoToPlayer(tab);
    }

    internal void SetProfileMerge(Guid? merge, bool tucked)
    {
        browser.Session.MergeId = merge;
        browser.Session.Tucked = tucked;
        if (!tucked) ShowInTaskbar = true;
        else if (!IsVisible) ShowInTaskbar = false;
    }

    internal WindowSession? DetachProfileSpaces(Workspace selected)
    {
        var profile = App.ProfileName(selected.Profile);
        var spaces = SpaceRows.Where(space => App.ProfileName(space.Profile) == profile).ToList();
        if (!spaces.SelectMany(space => space.Tabs).All(CanCloseDocument)) return null;
        foreach (var space in spaces)
        {
            foreach (var tab in space.Tabs)
            {
                RemoveDocument(tab);
                if (web.Remove(tab.Id, out var page)) page.Dispose();
                tab.Popups.Close();
            }
            browser.Session.Spaces.Remove(space);
        }
        Draw();
        return new WindowSession
        {
            Spaces = spaces, SpaceId = selected.Id, MovingTab = true, Pinless = browser.Session.Pinless,
            Width = Width, Height = Height
        };
    }

    internal void AnimateProfileArrival(int direction, bool precise) => SlideToSpace(direction, precise);

    private Rect ProfileWindowBounds()
    {
        if (savedFullScreenFrame is { } frame) return frame.Normal;
        if (WindowState != WindowState.Normal && !RestoreBounds.IsEmpty) return RestoreBounds;
        var left = double.IsFinite(Left) ? Left : (SystemParameters.WorkArea.Width - Width) / 2;
        var top = double.IsFinite(Top) ? Top : (SystemParameters.WorkArea.Height - Height) / 2;
        return new Rect(left, top, Width, Height);
    }

    private void SetProfileWindowBounds(Rect bounds)
    {
        WindowStartupLocation = WindowStartupLocation.Manual;
        Left = bounds.Left;
        Top = bounds.Top;
        Width = bounds.Width;
        Height = bounds.Height;
    }

    internal void CaptureOneWindowPlacement(WindowSession session)
    {
        if (IsLoaded || WindowStartupLocation == WindowStartupLocation.Manual)
        {
            var bounds = ProfileWindowBounds();
            session.Left = bounds.Left;
            session.Top = bounds.Top;
        }
    }

    internal void RestoreOneWindowPlacement(WindowSession session)
    {
        if (session.Left is not { } left || session.Top is not { } top ||
            !double.IsFinite(left) || !double.IsFinite(top)) return;
        if (!app.IsTest && SystemParameters.VirtualScreenWidth > 0 &&
            !new Rect(SystemParameters.VirtualScreenLeft, SystemParameters.VirtualScreenTop,
                SystemParameters.VirtualScreenWidth, SystemParameters.VirtualScreenHeight)
                .IntersectsWith(new Rect(left, top, Width, Height))) return;
        SetProfileWindowBounds(new Rect(left, top, Width, Height));
    }

    internal void PlaceOverProfileWindow(BrowserWindow old, bool immersive)
    {
        EndFullScreen();
        var state = old.savedFullScreenFrame?.State ?? old.WindowState;
        WindowState = WindowState.Normal;
        SetProfileWindowBounds(old.ProfileWindowBounds());
        dockedOverride = old.dockedOverride;
        hiddenRevealed = old.hiddenRevealed;
        if (state == WindowState.Maximized) WindowState = WindowState.Maximized;
        if (immersive)
        {
            // A hidden HWND can still be on its former screen. Use the one
            // the front HWND occupies for the initial full-screen placement.
            var screen = System.Windows.Forms.Screen.FromHandle(new System.Windows.Interop.WindowInteropHelper(old).Handle);
            _ = new System.Windows.Interop.WindowInteropHelper(this).EnsureHandle();
            EnterWindowFullScreen();
            CoverMonitor(this, screen);
        }
        if (IsLoaded) DrawChrome();
    }

    internal void LeaveProfileFullScreen()
    {
        if (fullScreenVideo == null) EndFullScreen();
        else if (fullScreen) LeaveWindowFullScreen();
    }

    internal void UntuckProfileWindow()
    {
        var bounds = ProfileWindowBounds();
        bounds.Offset(24, 24);
        var state = WindowState;
        WindowState = WindowState.Normal;
        SetProfileWindowBounds(bounds);
        if (state == WindowState.Maximized) WindowState = state;
        ShowActivated = false;
        try { Show(); }
        finally { ShowActivated = true; }
    }
}
