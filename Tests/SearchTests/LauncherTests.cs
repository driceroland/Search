namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseLauncher(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        Check(!prefs.GlobalLauncher && prefs.LauncherShortcut == null && !prefs.LauncherInSearch && !prefs.LauncherLittle,
            "The launcher takes no global shortcut by default.");
        Check(LauncherKey.Parse("not a key") == null && LauncherKey.Parse("Ctrl+Space") == null &&
            LauncherKey.Parse("Alt+F4") == null && LauncherKey.Parse("Space") == null, "Reject malformed and reserved gestures.");
        Check(LauncherKey.Parse(LauncherKey.Suggested) == new LauncherKey(6, 32) &&
            LauncherKey.Parse("Ctrl+Alt+K") == new LauncherKey(3, 75) &&
            LauncherKey.Parse("F5") == new LauncherKey(0, 116), "Windows modifier and virtual key conversion.");
        using (var hotKey = new HotKey(() => { }))
        {
            var key = LauncherKey.Parse("Ctrl+Shift+Alt+F20");
            Check(key != null && hotKey.Update(key) && hotKey.Registered == key, "Register an unused Windows test hotkey.");
            using var competing = new HotKey(() => { });
            Check(!competing.Update(key) && competing.Registered == null, "A reserved shortcut is not taken from another window.");
            Check(hotKey.Update(null) && hotKey.Registered == null, "Releasing the key unregisters it.");
            Check(competing.Update(key), "The released shortcut becomes available again.");
        }
        Check(Launcher.StandsAside(true, prefs) && !Launcher.StandsAside(false, prefs),
            "An active browser window normally keeps its own shortcut.");
        prefs.LauncherLittle = true;
        Check(!Launcher.StandsAside(true, prefs), "Small windows keep the launcher available above Search.");
        prefs.LauncherLittle = false;
        prefs.LauncherInSearch = true;
        Check(!Launcher.StandsAside(true, prefs), "The foreground option keeps the key available in Search.");
        Check(Launcher.HandsBack(true, 200, 100) && !Launcher.HandsBack(true, 100, 100) &&
            !Launcher.HandsBack(false, 200, 100) && !Launcher.HandsBack(true, 0, 100),
            "Only explicit dismissal restores a previous external app.");
        prefs.GlobalLauncher = true;
        prefs.LauncherShortcut = LauncherKey.Suggested;
        var store = new Store(Path.Combine(app.DataPath, "launcher-preferences"));
        store.Write("settings", prefs);
        var saved = store.Read("settings", () => new Preferences());
        Check(saved.GlobalLauncher && saved.LauncherInSearch && saved.LauncherShortcut == LauncherKey.Suggested,
            "The launcher shortcut and foreground option are saved.");
        saved.LauncherShortcut = "";
        store.Write("settings", saved);
        Check(store.Read("settings", () => new Preferences()).LauncherShortcut == "", "A removed shortcut stays removed.");
        var normal = window.Active!;
        var count = window.CurrentTabs.Count();
        var field = await Open();
        field.Type("unfinished query");
        field.Take(Key.Escape);
        Check(app.GlobalField == null && window.Active == normal && count == window.CurrentTabs.Count(),
            "Escape leaves the browser and its tabs alone.");
        field = await Open();
        Check(field.Draft == "unfinished query", "A dismissed draft survives another press.");
        app.ToggleLauncher();
        Check(app.GlobalField == null, "The launcher shortcut toggles the field.");
        var page = origin + "/launcher-history";
        window.Library.Record(new Tab { Title = "Citron exercise", Url = page });
        prefs.ReturnTakesTop = true;
        window.Library.Bookmarks.Add(new Bookmark("Launcher completion", "https://www.launcherfinish.example/"));
        field = await Open();
        field.Type("launcherfin");
        Check(field.Completed == "launcherfinish.example" && field.FinishedPlace == "https://www.launcherfinish.example/",
            "The launcher keeps the original www destination behind the suggested suffix.");
        field.Type("citron exercise");
        Check(field.Picked == 0 && field.Completed == "citron exercise", "The launcher can pick a matching top place.");
        field.Take(Key.Up);
        Check(field.Picked == -1, "Up releases the top suggestion.");
        field.Take(Key.Down);
        field.Take(Key.Enter);
        Check(window.Active!.Url == page, "The picked place opens in Search.");
        await WaitFor(window.GetPage(window.Active), "/launcher-history", token);
        var existing = window.Active;
        window.Select(normal);
        field = await Open();
        field.Type(page);
        field.Take(Key.Enter);
        Check(window.Active == existing && window.CurrentTabs.Count() == count + 1,
            "Typing an existing page selects its tab without duplicating it.");
        prefs.ReturnTakesTop = false;
        var old = prefs.AlternateSearchEngine;
        prefs.AlternateSearchEngine = new SearchEngine("Local", origin + "/shift?q=%s");
        field = await Open();
        field.Type("skunk works");
        field.Take(Key.Enter, ModifierKeys.Shift);
        await WaitFor(window.GetPage(window.Active!), "/shift?q=skunk%20works", token);
        prefs.AlternateSearchEngine = null;
        prefs.LauncherLittle = true;
        field = await Open();
        field.Type(origin + "/launcher-small");
        field.Take(Key.Enter, ModifierKeys.Shift);
        var little = app.Windows.OfType<BrowserWindow>().Single(item => item.LittlePreview);
        await WaitFor(little.GetPage(little.Active!), "/launcher-small", token);
        little.CloseRequested();
        prefs.LauncherLittle = prefs.GlobalLauncher = prefs.LauncherInSearch = false;
        prefs.LauncherShortcut = "";
        prefs.AlternateSearchEngine = old;

        async Task<Launcher> Open()
        {
            // Previous commands can activate a different web view. Deliver the
            // pending focus events before simulating the next global hotkey.
            window.Activate();
            await Idle(window, token);
            app.ToggleLauncher();
            await Idle(window, token);
            return app.GlobalField ?? throw new InvalidOperationException("The global launcher was not visible.");
        }
    }
}
