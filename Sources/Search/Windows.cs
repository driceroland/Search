using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    internal BrowserWindow? NextRegularWindow(string? profile = null)
    {
        bool Eligible(BrowserWindow window) => !window.PrivateWindow && !window.Transient && !window.IsClosed &&
            (profile == null ? !window.IsTucked : window.CurrentProfile == profile);
        return front != null && Eligible(front) ? front : windows.LastOrDefault(Eligible);
    }

    private BrowserWindow RestoreRegularWindow(string profile)
    {
        if (Prefs.RestoreSession && closedWindows.Count > 1)
        {
            var saved = closedWindows;
            closedWindows = [];
            foreach (var member in saved) member.FreshOnReopen = Prefs.StartsFresh;
            if (RestoreOneWindowSessions(saved, show: true) is { } restored)
                return NextRegularWindow(profile) ?? restored;
        }
        var kept = Prefs.RestoreSession ? closedWindows.Find(session => session.Spaces.Any(space => space.Profile == profile)) : null;
        if (kept != null)
        {
            closedWindows.Remove(kept);
            kept.FreshOnReopen = Prefs.StartsFresh;
            if (!kept.Spaces.Any(space => space.Profile == profile && space.Id == kept.SpaceId))
                kept.SpaceId = kept.Spaces.First(space => space.Profile == profile).Id;
        }
        return OpenWindow(kept ?? new WindowSession { Spaces = [new Workspace { Profile = profile }] });
    }

    internal BrowserWindow RegularWindow(string profile) =>
        ShowFront(NextRegularWindow(profile) ?? RestoreRegularWindow(profile));

    internal void ActivateProfile(string profile)
    {
        if (front is { } current && TryJoinProfile(current, profile)) return;
        foreach (var window in windows.Where(window => !window.PrivateWindow && !window.Transient && !window.IsClosed))
        {
            var space = window.SpaceRows.FirstOrDefault(space => ProfileName(space.Profile) == profile);
            if (space == null) continue;
            ShowOneWindowSpace(window, space);
            return;
        }
        RegularWindow(profile);
    }

    internal List<WindowSession> SavedWindows()
    {
        var regular = windows.Where(window => !window.PrivateWindow && !window.Transient).Select(window => window.Capture()).ToList();
        return regular.Count > 0 ? regular : closedWindows;
    }

    private void TrayTab(bool isPrivate)
    {
        if (isPrivate && Prefs.PrivateTabsInSeparateWindow)
            OpenPrivateWindow(front?.CurrentProfile ?? "Default", Address.Blank, focus: true);
        else ShowFront().OpenTab(isPrivate: isPrivate, focus: true);
    }

    internal BrowserWindow OpenPrivateWindow(string profile, string url, bool focus, string draft = "", bool show = true)
    {
        var window = windows.FirstOrDefault(item => item.PrivateWindow && !item.Transient && item.CurrentProfile == profile && !item.IsClosed);
        if (window == null)
        {
            var tab = new Tab { Private = true, Url = url };
            var space = new Workspace { Profile = profile, Tabs = [tab], ActiveId = tab.Id };
            window = OpenWindow(new WindowSession { PrivateWindow = true, Spaces = [space] }, show: false);
        }
        else window.OpenTab(url, isPrivate: true, focus: focus);
        if (window.Active is { Url: Address.Blank } blank && draft.Length > 0) blank.Draft = draft;
        if (show)
        {
            ShowFront(window);
            if (focus) window.FocusPrivateTab();
        }
        return window;
    }
}

internal sealed partial class BrowserWindow
{
    internal void FocusPrivateTab()
    {
        var target = Active;
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (!closed && Active == target && address == null) FocusAddress(target?.Url == Address.Blank || Prefs.FloatingNewTab);
        });
    }

    internal void ShowSettingsCategory(string category)
    {
        var target = PrivateWindow ? app.RegularWindow(CurrentProfile) : this;
        target.OpenSettings();
        (target.spreadSettings ?? target.settings)?.SwitchTo(category);
    }
}
