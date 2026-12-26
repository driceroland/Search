using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseExtensionPopup(App app, BrowserWindow window, CoreWebView2Profile profile,
        CancellationToken token)
    {
        const string name = "Search smoke fixture";
        var folder = Directory.CreateDirectory(Path.Combine(app.DataPath, "extension")).FullName;
        File.WriteAllText(Path.Combine(folder, "manifest.json"), """
            {"manifest_version":3,"name":"Search smoke fixture","version":"1",
             "action":{"default_popup":"popup.html","default_title":"Violet Toggle"},"permissions":["sidePanel"],
             "side_panel":{"default_path":"side.html"},"options_ui":{"page":"options.html","open_in_tab":true}}
            """);
        File.WriteAllText(Path.Combine(folder, "popup.html"),
            "<!doctype html><style>body{margin:0}html{width:326px;height:176px}</style><b>Popup</b>");
        File.WriteAllText(Path.Combine(folder, "side.html"), "<!doctype html><b>Panel</b>");
        File.WriteAllText(Path.Combine(folder, "options.html"), "<!doctype html><b>Options</b>");
        var extension = await profile.AddBrowserExtensionAsync(folder).WaitAsync(token);
        var id = extension.Id;
        var library = window.Library;
        var prefs = app.Prefs;
        var prior = (prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.ExtensionsAtAddress,
            prefs.ExtensionsAtTop, prefs.SidebarWidth, prefs.HideExtensionsButton);
        var oldButtons = (prefs.HideNewTabButton, prefs.HideProfileButton, prefs.HideBookmarksButton,
            prefs.AlwaysShowDownloads, prefs.ButtonsAtTop);
        Button? Find(string title) => VisualChildren(window).OfType<Button>()
            .FirstOrDefault(button => button.IsVisible && AutomationProperties.GetName(button) == title);
        async Task Until(Func<bool> ready, string failure)
        {
            var start = Environment.TickCount64;
            while (!ready() && Environment.TickCount64 - start < 5000) await Task.Delay(30, token);
            Check(ready(), failure + $" Last saved size {library.ExtensionPages.GetValueOrDefault(id)?.Size}.");
        }
        try
        {
            Check((await profile.GetBrowserExtensionsAsync()).Any(item => item.Id == id),
                "WebView2 loads an unpacked extension into the current profile.");
            app.RegisterExtension(library, extension, folder);
            await Idle(window, token);
            window.FocusAddress(true);
            await Idle(window, token);
            AddressEditor(window).Text = "viol fixt";
            await Idle(window, token);
            var offers = Suggestions(window);
            var offered = offers.Items.Cast<ListBoxItem>().Single(row => AutomationProperties.GetName(row) == "Open " + name);
            Check(offers.Items.IndexOf(offered) > 0 && !offered.IsSelected,
                "The action title and extension name match together below the web search.");
            offers.SelectedItem = offered;
            window.AddressKey(Key.Enter);
            await Until(() => window.OpenExtensionPopup?.Control.CoreWebView2?.Source?.EndsWith("/popup.html") == true,
                "The selected command runs the extension before its button is pinned.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            await Until(() => window.OpenExtensionPopup == null, "Escape closes the extension opened from the address field.");
            Invoke(window, "Extensions (Ctrl+Alt+E)");
            await Until(() => Find("Pin " + name) != null, "A loaded extension appears in the extensions menu.");
            Invoke(window, "Pin " + name);
            await Idle(window, token);
            Check(library.ExtensionPages[id].Pinned && Find("Open " + name) != null, "Pinning places the extension on the sidebar.");
            prefs.AlwaysShowAddress = prefs.ExtensionsAtAddress = prefs.ExtensionsAtTop = true;
            prefs.AddressAbovePage = false;
            prefs.SidebarWidth = 350;
            window.RefreshPreferences();
            await Idle(window, token);
            var field = Find("Address (Ctrl+L)")!;
            var pin = Find("Open " + name)!;
            var puzzle = Find("Extensions (Ctrl+Alt+E)")!;
            double Y(FrameworkElement element) => element.TranslatePoint(new Point(), window).Y;
            Check(Math.Abs(Y(pin) - Y(field)) < 9 && Y(puzzle) < Y(pin), "Pinned extension and puzzle follow the address and header preferences.");
            prefs.ButtonsAtTop = prefs.AlwaysShowDownloads = true;
            window.RefreshPreferences();
            await Idle(window, token);
            foreach (var label in new[] { "Bookmarks", "Extensions (Ctrl+Alt+E)", "Downloads (Ctrl+Shift+J)" })
                Check(Y(Find(label)!) < Y(Find("Address (Ctrl+L)")!), label + " fits beside the navigation controls.");
            prefs.SidebarWidth = 165;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(Y(Find("Open " + name)!) > Y(Find("Address (Ctrl+L)")!) + 15 &&
                Y(Find("Bookmarks")!) > Y(Find("Open " + name)!) &&
                Y(Find("Back (Ctrl+[)")!) > Y(Find("Close")!) + 15,
                "Pins wrap below the field and toolbar buttons move down in a narrow sidebar.");
            prefs.HideExtensionsButton = prefs.HideProfileButton = prefs.HideNewTabButton = prefs.HideBookmarksButton = true;
            prefs.SidebarWidth = 350;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(Find("Extensions (Ctrl+Alt+E)") == null && Find("Open " + name) != null &&
                Find("Profiles") == null && Find("Bookmarks") == null && Find("New tab (Ctrl+T)") == null,
                "Hiding all four controls preserves extension pins.");
            window.RunShortcut(Key.E, ModifierKeys.Control | ModifierKeys.Alt);
            await Until(() => Find("Unpin " + name) != null, "The extension menu shortcut works with its button hidden.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            Invoke(window, "Open " + name);
            await Until(() => window.OpenExtensionPopup?.Control.CoreWebView2?.Source?.EndsWith("/popup.html") == true,
                "The action opens a real extension page in WebView2.");
            var core = window.OpenExtensionPopup!.Control.CoreWebView2!;
            await Until(() => library.ExtensionPages[id].Size is { Width: 326, Height: 176 },
                "The translated script measures the popup's explicit dimensions.");
            Check(await core.ExecuteScriptAsync("chrome.runtime.id") == "\"" + id + "\"", "The popup is in its own extension context.");
            await core.ExecuteScriptAsync("document.documentElement.style.width='460px'");
            await Until(() => library.ExtensionPages[id].Size?.Width == 460, "The popup reacts to content growth.");
            await core.ExecuteScriptAsync("document.documentElement.style.width='265px'");
            await Until(() => library.ExtensionPages[id].Size?.Width == 265, "The popup reacts to content shrinking.");
            async Task Resize(string update, double width, double? height = null)
            {
                await core.ExecuteScriptAsync(update);
                await Until(() => library.ExtensionPages[id].Size is { } size &&
                    size.Width == width && (!height.HasValue || height == size.Height),
                    $"Extension popup should resize to {width} x {height} after {update}. First measurement " +
                    await core.ExecuteScriptAsync("(" + ExtensionPopup.Script + ")()"));
            }
            await Resize("""
                document.documentElement.removeAttribute('style');
                document.querySelector('style').textContent =
                    'body{margin:0} html{overflow-y:scroll} ::-webkit-scrollbar{width:15px} footer{width:400px;padding:10px}';
                document.body.innerHTML='<footer>Translation options</footer>';
                """, 435);
            Check(await core.ExecuteScriptAsync(ExtensionPopup.Reach + "('width')") == "435" &&
                await core.ExecuteScriptAsync("document.documentElement.style.cssText") == "\"\"",
                "The scrollbar reserves space and measurement restores the page style.");
            await core.ExecuteScriptAsync("document.body.innerHTML='<p>Vault</p>'");
            foreach (var width in new[] { 360, 280, 480, 280 })
                await Resize($"document.documentElement.style.width='{width}px'", width + 15);
            await Resize("""
                document.documentElement.removeAttribute('style');
                delete window.__searchSizing;
                document.querySelector('style').textContent='body{margin:0} #content{display:flex}';
                document.body.innerHTML='<div id="content"><div style="width:240px;flex:none;height:80px">Loading</div></div>';
                """, 240, 80);
            await Resize("document.querySelector('#content div').style.cssText='width:460px;flex:none;height:200px'", 460, 200);
            await Resize("document.querySelector('#content div').style.cssText='width:1000px;flex:none;height:900px'", 800, 600);
            await core.ExecuteScriptAsync("document.querySelector('#content div').style.cssText='width:300px;flex:none;height:1500px'");
            var gutter = int.Parse(await core.ExecuteScriptAsync("innerWidth - document.documentElement.clientWidth"));
            await Resize("void 0", 300 + gutter, 600);
            await Task.Delay(100, token);
            Check(await core.ExecuteScriptAsync("document.documentElement.scrollWidth <= document.documentElement.clientWidth") == "true",
                "The vertical scrollbar does not cause sideways overflow.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(window.OpenExtensionPopup == null, "Escape dismisses the action popup.");
            await window.ShowExtension(id, true).WaitAsync(token);
            await Until(() => window.OpenExtensionPanel?.Control.CoreWebView2?.Source?.EndsWith("/side.html") == true,
                "The extension's side panel is docked in the window.");
            Invoke(window, "Close extension panel");
            await Idle(window, token);
            Check(window.OpenExtensionPanel == null, "The extension panel closes independently.");
            await window.ShowExtension(id, true, options: true).WaitAsync(token);
            await Until(() => window.OpenExtensionPanel?.Control.CoreWebView2?.Source?.EndsWith("/options.html") == true,
                "The extension options open in the current profile.");
        }
        finally
        {
            (prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.ExtensionsAtAddress,
                prefs.ExtensionsAtTop, prefs.SidebarWidth, prefs.HideExtensionsButton) = prior;
            (prefs.HideNewTabButton, prefs.HideProfileButton, prefs.HideBookmarksButton,
                prefs.AlwaysShowDownloads, prefs.ButtonsAtTop) = oldButtons;
            await extension.RemoveAsync();
            library.ForgetExtension(id);
            app.ExtensionsChanged(library);
            window.RefreshPreferences();
        }
        Check(window.OpenExtensionPanel == null && !library.ExtensionPages.ContainsKey(id) &&
            !library.ExtensionPinOrder.Contains(id), "Removal closes the panel and forgets the saved size and pin.");
    }
}
