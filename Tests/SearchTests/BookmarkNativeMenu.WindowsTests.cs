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
        var saved = app.Prefs.BookmarksFromMenu;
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
            app.Prefs.BookmarksFromMenu = false;
            var menu = await Menu(25);
            Check(menu.Reload >= 0 && menu.Add < 0 && menu.Edit < 0, "The page menu omits bookmark actions when the setting is off.");

            app.Prefs.BookmarksFromMenu = true;
            menu = await Menu(125);
            Check(menu.Link && menu.Add < 0 && menu.Edit < 0,
                "A link's native context menu has no action for bookmarking the containing page.");
            await SaveFromMenu(add, "Add bookmark", "Kept from the page menu");
            Check(window.Library.Bookmarks.Single() is { Title: "Kept from the page menu" } item && item.Url == url,
                "Selecting the native page command opens the bookmark editor and saves the visited page.");
            await SaveFromMenu(edit, "Edit bookmark", "Edited from the page menu");
            Check(window.Library.Bookmarks.Single() is { Title: "Edited from the page menu" } revised && revised.Url == url,
                "The page menu edits the existing bookmark and does not create a duplicate.");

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
                    if (select != null && items.FirstOrDefault(item => item.Label == select) is { } command)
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
            app.Prefs.BookmarksFromMenu = saved;
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
        }
    }
}
