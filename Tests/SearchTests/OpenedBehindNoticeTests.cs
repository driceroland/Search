namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseOpenedBehind(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.Sidebar, prefs.HideSidebarUntilHover, prefs.SaysOpenedBehind, prefs.LazyTabs, prefs.FoldStaysPut);
        Check(new Preferences() is { SaysOpenedBehind: true, LazyTabs: false }, "Defaults for links opened behind.");
        prefs.Sidebar = SidebarState.Hidden;
        prefs.FoldStaysPut = true;
        prefs.SaysOpenedBehind = true;
        prefs.HideSidebarUntilHover = false;
        prefs.LazyTabs = false;
        var first = new Tab { Url = origin + "/behind-start" };
        var space = new Workspace { Tabs = [first], Profile = "Profile-" + Guid.NewGuid().ToString("N"), ActiveId = first.Id };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        try
        {
            var page = window.GetPage(first);
            await WaitFor(page, "/behind-start", token);

            async Task Expect(Func<bool> ready, string message)
            {
                for (var n = 0; n < 100 && !ready(); n++) await Task.Delay(25, token);
                Check(ready(), message);
            }

            async Task Mouse(string action, string button, int modifiers, int x = 26) =>
                await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    $$"""{"type":"{{action}}","x":{{x}},"y":26,"button":"{{button}}","modifiers":{{modifiers}},"clickCount":1}""")
                    .WaitAsync(token);

            async Task Link(string path)
            {
                await Idle(window, token);
                await page.Execute($$"""
                    (() => {
                      const link = document.createElement('a');
                      link.style.cssText = 'position:fixed;inset:0 auto 0 0;width:120px;display:block;z-index:10000';
                      link.href = '{{path}}';
                      link.textContent = 'Open';
                      document.body.replaceChildren(link);
                    })()
                    """);
            }

            async Task<Tab> Click(string path, string button, int modifiers)
            {
                var count = space.Tabs.Count;
                await Link(path);
                foreach (var action in new[] { "mousePressed", "mouseReleased" }) await Mouse(action, button, modifiers);
                await Expect(() => space.Tabs.Count == count + 1, "The link opened once " + path);
                return space.Tabs.Single(tab => tab.Url == origin + path);
            }

            await Link("/destination");
            await Mouse("mouseMoved", "none", 0);
            await Expect(() => page.LinkDestination == origin + "/destination", "The page shows the resolved link destination.");
            Check(TabPage.LinkCorner(new Point(5, 490), 500, 300) == HorizontalAlignment.Right &&
                TabPage.LinkCorner(new Point(330, 490), 500, 300) == HorizontalAlignment.Left &&
                TabPage.LinkCorner(new Point(5, 400), 500, 300) == HorizontalAlignment.Left,
                "The card avoids a link in its bottom corner.");
            await Mouse("mouseMoved", "none", 0, 157);
            await Expect(() => page.LinkDestination == null, "Leaving the link clears the destination.");

            var opened = await Click("/middle", "middle", 0);
            Check(window.Active == first && window.Announcement == "Opened in a new tab" && window.AnnouncedTab == opened.Id,
                "A middle click with the column folded announces the exact tab.");
            Check(window.HasLivePage(opened), "Background pages load immediately by default.");
            window.GoToAnnouncedTab();
            Check(window.Active == opened && window.Announcement == null, "Clicking the line selects its tab and hides it.");
            await WaitFor(window.GetPage(opened), "/middle", token);
            window.Select(first);
            prefs.LazyTabs = true;
            prefs.SaysOpenedBehind = false;
            window.RefreshPreferences();
            var waited = await Click("/lazy", "middle", 0);
            Check(window.Active == first && window.Announcement == null && !window.HasLivePage(waited) && waited.Waiting,
                "With the notice off a waiting tab has no controller or announcement.");
            window.Select(waited);
            await WaitFor(window.GetPage(waited), "/lazy", token);
            window.Select(first);

            prefs.Sidebar = SidebarState.Full;
            prefs.SaysOpenedBehind = true;
            window.RefreshPreferences();
            var quiet = await Click("/quiet", "left", 2);
            Check(window.Active == first && window.Announcement == null && !window.HasLivePage(quiet),
                "A visible row suffices for a Ctrl-click.");
            prefs.Sidebar = SidebarState.Hidden;
            window.RefreshPreferences();
            var announced = await Click("/announce", "left", 2);
            Check(window.AnnouncedTab == announced.Id && !window.HasLivePage(announced),
                "Ctrl-click behind a folded column keeps the target asleep.");
            window.Status("Another action");
            window.GoToAnnouncedTab();
            Check(window.Active == first && window.AnnouncedTab == null, "Another message forgets the earlier link.");
            var front = await Click("/front", "left", 10);
            Check(window.Active == front && window.AnnouncedTab == null && window.HasLivePage(front),
                "Ctrl+Shift-click opens in front without a background notice.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(space.Profile);
            (prefs.Sidebar, prefs.HideSidebarUntilHover, prefs.SaysOpenedBehind, prefs.LazyTabs, prefs.FoldStaysPut) = before;
            app.PreferencesChanged();
        }
    }
}
