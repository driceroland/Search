using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseBookmarkNativeMenu(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "The native bookmark menu uses a disposable profile and a loopback page.");
        var saved = (app.Prefs.BookmarksFromMenu, app.Prefs.GoToSelection, app.Prefs.OffersOtherBrowsers);
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var space = new Workspace { Profile = profile };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        var url = origin + "/native-bookmark-menu";
        const string add = "Bookmark this page";
        const string edit = "Edit bookmark…";
        try
        {
            var tab = window.OpenTab(url);
            var page = window.GetPage(tab);
            await WaitFor(page, "/native-bookmark-menu", token);
            await page.Execute("""
                document.body.replaceChildren();
                const link = document.createElement('a');
                link.href = '/not-the-page';
                link.textContent = 'A link';
                link.style = 'position:fixed;left:110px;top:10px;width:100px;height:34px';
                document.body.append(link);
                """);
            var core = page.Core!;
            var browsers = OtherBrowsers.Choices([
                new("Zulu", @"X:\Zulu.exe"), new("Search", @"X:\Search.exe"),
                new("Alpha", @"X:\Alpha.exe"), new("Repeated", @"X:\ALPHA.exe")
            ]);
            Check(browsers.Select(b => b.Name).SequenceEqual(["Alpha", "Zulu"]) &&
                OtherBrowsers.Executable("\"X:\\Browser Files\\Browser.exe\" \"%1\"") == @"X:\Browser Files\Browser.exe" &&
                OtherBrowsers.Executable(@"\\host\share\browser.exe") == null,
                "Only other local browsers are listed once, without any command template.");
            window.TestBrowsers = browsers;
            foreach (var address in new[] { "about:blank", "search://settings", "file:///test.html", "javascript:void(0)",
                "https:///noHost", "https://name:password@example.com", "http://name@example.com" })
                Check(OtherBrowsers.AddressFor(address, true, true) == null, "Refuse non-web and credentialed addresses.");
            Check(OtherBrowsers.AddressFor(url, true, false) == null && OtherBrowsers.AddressFor(url, false, true) == null,
                "Disabled and nonpersistent tabs cannot hand off a web address.");
            app.Prefs.OffersOtherBrowsers = false;
            const string external = "Open Link in Another Browser";
            string[] labels = [];
            string[] offered = [];
            app.Prefs.BookmarksFromMenu = false;
            var menu = await Menu(25);
            Check(menu.Reload >= 0 && menu.Add < 0 && menu.Edit < 0, "The page menu omits bookmark actions when the setting is off.");

            app.Prefs.BookmarksFromMenu = true;
            menu = await Menu(125);
            Check(menu.Link && menu.Add < 0 && menu.Edit < 0,
                "A link's native context menu has no action for bookmarking the containing page.");
            Check(!labels.Contains(external), "Handoff is disabled by default.");
            app.Prefs.OffersOtherBrowsers = true;
            await Menu(125, "Zulu");
            await AwaitAction(() => window.TestBrowserRequest != null);
            Check(offered.SequenceEqual(["Alpha", "Zulu"]) &&
                window.TestBrowserRequest is { UseShellExecute: false, FileName: @"X:\Zulu.exe" } request &&
                request.ArgumentList.Single() == origin + "/not-the-page",
                "Only the clicked link goes to the chosen browser, as one argument.");
            await Menu(25);
            Check(!labels.Contains(external), "The next context menu cannot reuse an old link.");
            await SaveFromMenu(add, "Add bookmark", "Kept from the page menu");
            Check(window.Library.Bookmarks.Single() is { Title: "Kept from the page menu" } item && item.Url == url,
                "Selecting the native page command opens the bookmark editor and saves the visited page.");
            await SaveFromMenu(edit, "Edit bookmark", "Edited from the page menu");
            Check(window.Library.Bookmarks.Single() is { Title: "Edited from the page menu" } revised && revised.Url == url,
                "The page menu edits the existing bookmark and does not create a duplicate.");

            var destination = new Uri(origin + "/selected");
            var go = SelectedAddress.Title(destination);
            await page.Execute("""
                const selected = document.createElement('span');
                selected.textContent = location.origin + '/selected';
                selected.style = 'position:fixed;left:8px;top:8px;font:18px/26px sans-serif;z-index:10;background:white';
                document.body.append(selected);
                getSelection().selectAllChildren(selected);
                """);
            app.Prefs.GoToSelection = false;
            await Menu(25);
            Check(!labels.Contains(go), "Selected addresses respect the menu preference.");
            app.Prefs.GoToSelection = true;
            await Menu(25, go);
            Check(labels.Contains(go), "The native selection menu offers the exact web address. " + string.Join(", ", labels));
            await AwaitAction(() => window.Active != tab);
            var opened = window.Active!;
            Check(opened.Url == destination.AbsoluteUri && opened.LinkOpener == tab.Id && opened.Private == tab.Private,
                "Go to opens in a new foreground tab from the current page.");
            await WaitFor(window.GetPage(opened), "/selected", token);

            async Task AwaitAction(Func<bool> done)
            {
                for (var i = 0; i < 100 && !done(); i++) await Task.Delay(20, token);
                Check(done(), "The selected menu action reached the browser. " + string.Join(", ", labels));
            }

            async Task<(CoreWebView2ContextMenuTargetKind Kind, bool Link, int Reload, int Add, int Edit)> Menu(int x, string? select = null)
            {
                var result = new TaskCompletionSource<(CoreWebView2ContextMenuTargetKind, bool, int, int, int)>(
                    TaskCreationOptions.RunContinuationsAsynchronously);
                core.ContextMenuRequested += Inspect;
                try
                {
                    page.FocusPage();
                    await Idle(window, token);
                    await Mouse("mousePressed", 2);
                    await Mouse("mouseReleased", 0);
                    return await result.Task.WaitAsync(TimeSpan.FromSeconds(5), token);
                }
                finally { core.ContextMenuRequested -= Inspect; }

                Task<string> Mouse(string type, int buttons) => core.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    JsonSerializer.Serialize(new { type, button = "right", buttons, x, y = 20, clickCount = 1 })).WaitAsync(token);

                void Inspect(object? sender, CoreWebView2ContextMenuRequestedEventArgs args)
                {
                    var items = args.MenuItems.ToList();
                    var reload = TabPage.PageMenuIndex(items, "reload");
                    var addAt = items.FindIndex(item => item.Label == add);
                    var editAt = items.FindIndex(item => item.Label == edit);
                    labels = items.Select(item => item.Label).ToArray();
                    var sub = items.FirstOrDefault(item => item.Label == external)?.Children.ToList() ?? [];
                    offered = sub.Select(item => item.Label).ToArray();
                    if (select != null && items.Concat(sub).FirstOrDefault(item => item.Label == select) is { } command)
                        args.SelectedCommandId = command.CommandId;
                    args.Handled = true;
                    result.TrySetResult((args.ContextMenuTarget.Kind, args.ContextMenuTarget.HasLinkUri, reload, addAt, editAt));
                }
            }

            async Task SaveFromMenu(string command, string caption, string title)
            {
                var savedForm = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
                var timer = new DispatcherTimer(DispatcherPriority.Background, window.Dispatcher)
                {
                    Interval = TimeSpan.FromMilliseconds(20)
                };
                timer.Tick += (_, _) =>
                {
                    var dialog = app.Windows.OfType<Window>().FirstOrDefault(candidate =>
                        candidate.Owner == window && candidate.IsLoaded && candidate.Title == caption);
                    if (dialog == null) return;
                    timer.Stop();
                    try
                    {
                        var controls = VisualChildren(dialog).OfType<FrameworkElement>().ToArray();
                        controls.OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Bookmark name").Text = title;
                        controls.OfType<Button>().Single(button => AutomationProperties.GetName(button) == "Save")
                            .RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                        savedForm.TrySetResult();
                    }
                    catch (Exception error) { dialog.Close(); savedForm.TrySetException(error); }
                };
                timer.Start();
                try
                {
                    var items = await Menu(25, command);
                    Check(items.Kind == CoreWebView2ContextMenuTargetKind.Page && items.Reload >= 0 && (command == add
                        ? items.Add > items.Reload && items.Edit < 0 : items.Edit > items.Reload && items.Add < 0),
                        "The native page menu offers exactly the expected bookmark action below Reload.");
                    await savedForm.Task.WaitAsync(TimeSpan.FromSeconds(5), token);
                }
                finally
                {
                    timer.Stop();
                    var dialog = app.Windows.OfType<Window>().FirstOrDefault(candidate => candidate.Owner == window && candidate.Title == caption);
                    dialog?.Close();
                }
            }
        }
        finally
        {
            (app.Prefs.BookmarksFromMenu, app.Prefs.GoToSelection, app.Prefs.OffersOtherBrowsers) = saved;
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
        }
    }
}
