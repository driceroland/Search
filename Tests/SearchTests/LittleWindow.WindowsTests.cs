using System.Text.Json;
using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseLittleWindowInteractions(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        Check(BrowserWindow.LittleSiteLabel(new Uri("https://name:secret@www.example.test/path")) == "example.test" &&
            BrowserWindow.LittleSiteLabel(new Uri("http://example.test/")) == "Not secure — example.test" &&
            BrowserWindow.LittleSiteLabel(new Uri("about:blank"), new Uri("https://example.test/")) == "example.test" &&
            BrowserWindow.LittleSiteLabel(new Uri("file:///W:/example.html")) == "Not a website",
            "Little titles name the committed site, mark HTTP, and leave credentials and local paths out of the header.");
        var area = new Rect(0, 0, 1300, 800);
        var otherArea = new Rect(-1200, 0, 1200, 800);
        var remembered = new LittleFrame(-1070, 65, 900, 600);
        Check(BrowserWindow.LittlePlacement(area, remembered, [area, otherArea]) == new Rect(-1070, 65, 900, 600) &&
            BrowserWindow.LittlePlacement(area, new LittleFrame(-100, 100, 500, 400)) == new Rect(-100, 100, 500, 400) &&
            BrowserWindow.CascadeLittle(new Rect(100, 100, 500, 400), area, new Size(500, 400)).Location == new Point(122, 122),
            "Little restores usable frames on another monitor and offsets a stack of windows.");

        var prefs = app.Prefs;
        var savedFrame = prefs.LastLittleFrame;
        var usedSpaces = prefs.UsesSpaces;
        var blockedPopups = prefs.BlockPopups;
        var restoreTabs = prefs.RestoreSession;
        var home = new Workspace { Name = "Little home" };
        var reading = new Workspace { Name = "Little reading" };
        var foreign = new Workspace { Name = "Little separate profile", Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var source = app.OpenWindow(new WindowSession { SpaceId = home.Id, Spaces = [home, reading] });
        BrowserWindow? separate = null;
        try
        {
            prefs.UsesSpaces = true;
            prefs.BlockPopups = false;
            prefs.RestoreSession = true;
            var preview = app.OpenLittle(origin + "/little-live-first", home.Profile, home.Id);
            var tab = preview.Active!;
            var engine = preview.GetPage(tab);
            await WaitFor(engine, "/little-live-first", token);
            await Idle(preview, token);
            Check(VisualChildren(preview).OfType<TextBlock>().Any(label => label.Text == "Not secure — " + new Uri(origin).Host) &&
                VisualChildren(preview).OfType<TextBlock>().Any(label => label.Text == "Open in Little home") &&
                !VisualChildren(preview).OfType<Button>().Any(button => AutomationProperties.GetName(button) == "Search menu"),
                "Little shows the committed site and destination without standard browser controls. Visible text was " +
                string.Join(", ", VisualChildren(preview).OfType<TextBlock>().Select(label => label.Text)));

            var pop = JsonSerializer.Serialize(new
            {
                expression = $"void window.open('{origin}/little-child', '_blank', 'width=420,height=350')", userGesture = true
            });
            await engine.Core!.CallDevToolsProtocolMethodAsync("Runtime.evaluate", pop).WaitAsync(token);
            while (app.LittleWindows().Length == 1) await Task.Delay(20, token);
            var child = app.LittleWindows().Single(small => small != preview);
            var childPage = child.GetPage(child.Active!);
            await WaitFor(childPage, "/little-child", token);
            Check(child.CurrentTabs.Count() == 1 && child.ChosenLinkSpace == home.Id &&
                await childPage.Execute("window.opener !== null") == "true" &&
                childPage.Core?.Profile.ProfileName == engine.Core.Profile.ProfileName,
                "A page-opened Little window inherits the profile and retains its real opener.");
            child.CloseRequested();

            engine.Core.Navigate(origin + "/little-live-second");
            await WaitFor(engine, "/little-live-second", token);
            await engine.Execute("window.__littleLive = true;");
            preview.RunShortcut(Key.O, ModifierKeys.Control | ModifierKeys.Shift);
            Check(preview.LittleMenuOpen, "Ctrl+Shift+O opens the other spaces.");
            preview.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(!preview.LittleMenuOpen && !preview.IsClosed, "The first Escape dismisses the spaces menu.");

            preview.RunShortcut(Key.O, ModifierKeys.Control | ModifierKeys.Shift);
            var rows = LinkChooser.Rows(app.LinkSpaces(), id => app.Library(id).ProfileLabel).Where(row => row.Space != home.Id).ToArray();
            var index = Array.FindIndex(rows, row => row.Space == reading.Id);
            for (var i = 0; i <= index; i++) preview.RunShortcut(Key.Down, ModifierKeys.None);
            preview.RunShortcut(Key.Enter, ModifierKeys.None);
            await Idle(source, token);
            Check(index >= 0 && preview.IsClosed && source.CurrentLinkSpace == reading.Id && source.Active == tab &&
                source.GetPage(tab) == engine && engine.Core.CanGoBack && await engine.Execute("window.__littleLive") == "true",
                "The chooser moves the original tab and controller into another space with the same profile.");

            var lifted = source.OpenInLittleWindow(tab)!;
            await Idle(lifted, token);
            Check(lifted.LiftedSpace == reading.Id && lifted.Active == tab && lifted.GetPage(tab) == engine &&
                !source.CurrentTabs.Contains(tab) && source.Capture().Spaces.Single(space => space.Id == reading.Id).Tabs.Contains(tab),
                "Lifting a tab transfers the live controller and still saves the tab under its source space.");
            lifted.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(!lifted.IsClosed && !lifted.CanSwipeClose(engine), "Escape and swipe back leave a lifted tab open.");
            lifted.RunShortcut(Key.W, ModifierKeys.Control);
            await Idle(source, token);
            Check(lifted.IsClosed && !source.Capture().Spaces.SelectMany(space => space.Tabs).Contains(tab),
                "A deliberately closed lifted tab leaves the saved session.");
            source.ExecuteCommand("reopen");
            Check(source.Active == tab, "Reopen closed tab recovers the lifted tab in its original space.");

            separate = app.OpenWindow(new WindowSession { SpaceId = foreign.Id, Spaces = [foreign] });
            var across = app.OpenLittle(origin + "/little-other-profile", home.Profile, reading.Id);
            var oldPage = across.GetPage(across.Active!);
            await WaitFor(oldPage, "/little-other-profile", token);
            Check(await oldPage.CheckSleep() is { Typed: false }, "The profile fixture has no pending form entries.");
            await oldPage.Execute("window.__littleFromOriginalProfile = true;");
            Check(await across.KeepLittlePageIn(foreign.Id).WaitAsync(token) && across.IsClosed,
                "A page without pending form entries can open in another profile.");
            var fresh = separate.GetPage(separate.Active!);
            await WaitFor(fresh, "/little-other-profile", token);
            Check(fresh != oldPage && oldPage.IsDisposed && fresh.Core!.Profile.ProfileName == foreign.Profile &&
                await fresh.Execute("typeof window.__littleFromOriginalProfile") == "\"undefined\"",
                "Moving across profiles starts a new controller and keeps the old document state in its original profile.");

            var privateTab = source.OpenTab(origin + "/little-private", isPrivate: true);
            Check(!source.CanOpenInLittleWindow(privateTab), "Private tabs cannot be lifted.");
            if (source.CurrentTabs.Contains(privateTab)) source.ExecuteCommand("closeTab");
        }
        finally
        {
            foreach (var preview in app.LittleWindows()) preview.CloseRequested();
            separate?.CloseRequested();
            source.CloseRequested();
            prefs.LastLittleFrame = savedFrame;
            prefs.UsesSpaces = usedSpaces;
            prefs.BlockPopups = blockedPopups;
            prefs.RestoreSession = restoreTabs;
            app.SwitchTo(window);
        }
    }
}
