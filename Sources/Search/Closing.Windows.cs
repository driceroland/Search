using CloseRules = Search.Core.Closing;

namespace Search.Windows;

internal sealed partial class App
{
    internal bool VisibleElsewhere(BrowserWindow owner, Guid id) =>
        windows.Any(window => window != owner && window.IsVisible && !window.IsClosed && window.ShowingTab(id));
}

internal sealed partial class BrowserWindow
{
    internal bool ShowingTab(Guid id) => browser.Space.Panes.Contains(id);

    internal async Task CloseLeftAlone(DateTimeOffset now)
    {
        if (PrivateWindow || Transient || Prefs.CloseAfterHours <= 0) return;
        var changed = false;
        foreach (var space in browser.Session.Spaces.ToArray())
        {
            bool Available(Tab tab) => !(space == browser.Space && ShowingTab(tab.Id)) &&
                !app.VisibleElsewhere(this, tab.Id) && BusyTab(space, tab) == null;

            var due = CloseRules.Candidates(space, Prefs, now, Available).ToArray();
            foreach (var together in due)
            {
                if (closed || app.IsExiting || Prefs.CloseAfterHours <= 0) return;
                var before = together.Select(tab => (Tab: tab, Page: web.GetValueOrDefault(tab.Id),
                    Navigation: web.GetValueOrDefault(tab.Id)?.SleepDocument, tab.LastLook, tab.Url)).ToArray();
                var allowed = true;
                foreach (var (_, page, _, _, _) in before)
                {
                    if (page == null) continue;
                    if (await page.CheckSleep() is not { Typed: false, Busy: null }) { allowed = false; break; }
                }
                // A form can be edited, a link opened or the split rearranged
                // while another frame is answering. Commit the whole unit once.
                if (!allowed || closed || app.IsExiting || !browser.Session.Spaces.Contains(space) ||
                    !CloseRules.StillTogether(space, together) ||
                    !before.All(snapshot => snapshot.Tab.LastLook == snapshot.LastLook && snapshot.Tab.Url == snapshot.Url &&
                        web.GetValueOrDefault(snapshot.Tab.Id) == snapshot.Page &&
                        snapshot.Page?.SleepDocument == snapshot.Navigation && Available(snapshot.Tab) &&
                        CloseRules.Due(snapshot.Tab, Prefs, now))) continue;
                var library = app.Library(space.Profile);
                foreach (var tab in together) library.ArchiveTab(tab, now);
                browser.Retire(space, together);
                foreach (var tab in together) ReleasePage(tab);
                changed = true;
            }
        }
        if (!changed || closed) return;
        DrawChrome();
        app.Dirty();
    }
}
