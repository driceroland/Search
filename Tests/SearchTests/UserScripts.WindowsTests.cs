using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseUserScripts(App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback) throw new InvalidOperationException("Script tests require local pages.");
        var prefs = app.Prefs;
        var saved = (prefs.UserScripts, prefs.PrivateTabsInSeparateWindow);
        prefs.PrivateTabsInSeparateWindow = false;
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 730 });
        var scripts = app.PageScriptsFolder;
        var root = Path.GetFullPath(app.DataPath);
        if (!string.Equals(Path.GetDirectoryName(scripts.Folder), root, StringComparison.OrdinalIgnoreCase) ||
            Directory.Exists(scripts.Folder)) throw new InvalidOperationException("Expected a fresh test Scripts directory.");

        const string content = """
            // ==UserScript==
            // @name Local style label
            // @match http://127.0.0.1/script-*
            // @exclude-match http://127.0.0.1/script-excluded*
            // ==/UserScript==
            window.contentMarker = 'isolated';
            document.body.dataset.contentMarker = 'applied';
            """;
        const string pageCode = """
            // ==UserScript==
            // @name Page marker
            // @match http://127.0.0.1/script-*
            // @exclude *excluded*
            // @run-at document-start
            // @inject-into page
            // @noframes
            // ==/UserScript==
            window.scriptMarker = (window.scriptMarker || 0) + 1;
            window.scriptReadyState = document.readyState;
            """;
        const string absent = "typeof window.scriptMarker === 'undefined' && !document.body.dataset.contentMarker";
        const string present = "window.scriptMarker === 1 && window.scriptReadyState === 'loading' && " +
            "typeof window.contentMarker === 'undefined' && document.body.dataset.contentMarker === 'applied'";
        try
        {
            Check(!prefs.UserScripts && scripts.Loaded.Count == 0, "No user scripts are read by default.");
            Directory.CreateDirectory(scripts.Folder);
            var file = Path.Combine(scripts.Folder, "content.js");
            await File.WriteAllTextAsync(file, content, token);
            await File.WriteAllTextAsync(Path.Combine(scripts.Folder, "start.js"), pageCode, token);
            await File.WriteAllTextAsync(Path.Combine(scripts.Folder, "ignored.js"), "document.title = 'ignored';", token);

            var tab = window.OpenTab(origin + "/script-off");
            var page = window.GetPage(tab);
            await WaitFor(page, "/script-off", token);
            Check(await page.Execute(absent) == "true", "The disabled setting never executes files.");
            window.OpenSettings();
            await Idle(window, token);
            var settings = VisualChildren(window).OfType<WpfSettings>().Single();
            var find = VisualChildren(settings).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Find a setting");
            CheckBox? Switch() => VisualChildren(settings).OfType<CheckBox>().FirstOrDefault(box =>
                AutomationProperties.GetName(box) == "Run your own page scripts");
            foreach (var phrase in new[] { "userscript", "greasemonkey", "tampermonkey", "page scripts" })
            {
                find.Text = phrase;
                await WaitForSettingsSearch(window, settings, find.Text, token);
                await Idle(window, token);
                Check(Switch() != null, "Find the user script switch with " + phrase);
            }
            var enable = Switch()!;
            enable.IsChecked = true;
            enable.RaiseEvent(new RoutedEventArgs(CheckBox.ClickEvent));
            for (var n = 0; n < 100 && !VisualChildren(settings).OfType<Button>().Any(button =>
                AutomationProperties.GetName(button) == "Reload page scripts"); n++) await Task.Delay(25, token);
            Check(prefs.UserScripts && scripts.Loaded.Count == 2 && scripts.Skipped.Single().Id == "ignored.js",
                "Enabling scans the local folder and reports invalid files.");
            await Idle(window, token);
            foreach (var name in new[] { "Open Scripts folder", "Reload page scripts" })
                CheckActionPill(VisualChildren(settings).OfType<Button>().Single(button =>
                    AutomationProperties.GetName(button) == name));
            window.Select(tab);
            await Idle(window, token);
            Check(await page.Execute(absent) == "true", "Enabling scripts leaves a loaded document alone.");
            await Visit("/script-on");
            await WaitForDocumentCheck(page, present, "Page-world and isolated startup scripts should run once.", token);
            await page.Execute("""
                (() => {
                    const frame = document.createElement('iframe');
                    frame.id = 'script-frame';
                    frame.src = '/script-frame';
                    document.body.append(frame);
                })()
                """);
            await WaitForDocumentCheck(page, """
                (() => {
                    const frame = document.getElementById('script-frame')?.contentWindow;
                    return frame?.document.body?.dataset.contentMarker === 'applied' &&
                        typeof frame.scriptMarker === 'undefined' && typeof frame.contentMarker === 'undefined';
                })()
                """, "A matching frame runs isolated code while @noframes stays in the main document.", token);
            await Visit("/script-%65xcluded");
            Check(await page.Execute(absent) == "true", "An escaped excluded URL does not run either script.");
            await Visit("/unrelated");
            Check(await page.Execute(absent) == "true", "Scripts do not run outside their declared path.");

            var privateTab = window.OpenTab(origin + "/script-private", isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await WaitFor(privatePage, "/script-private", token);
            Check(await privatePage.Execute(absent) == "true", "No user script runs on private pages.");
            window.Select(tab);
            await File.WriteAllTextAsync(file, content.Replace("'applied'", "'reloaded'"), token);
            await app.ReloadPageScripts();
            await Visit("/script-reloaded");
            Check(await page.Execute("window.scriptMarker === 1 && document.body.dataset.contentMarker === 'reloaded'") == "true",
                "Reload replaces registrations without duplicate runs.");
            prefs.UserScripts = false;
            await app.ReloadPageScripts();
            await Visit("/script-disabled");
            Check(await page.Execute(absent) == "true", "Turning scripts off unregisters both execution worlds.");

            async Task Visit(string path)
            {
                page.Navigate(new Uri(origin + path));
                await WaitFor(page, new Uri(origin + path).AbsolutePath, token);
            }
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            (prefs.UserScripts, prefs.PrivateTabsInSeparateWindow) = saved;
            await app.ReloadPageScripts();
        }
    }
}
