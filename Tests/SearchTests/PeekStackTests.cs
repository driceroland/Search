using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePeekStacks(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.KeepPeeksOpen, prefs.PeekOverview, prefs.AlwaysShowAddress, prefs.FloatingAddressOnCommand,
            prefs.Layout, prefs.Sidebar);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.KeepPeeksOpen = prefs.PeekOverview = true;
        prefs.AlwaysShowAddress = prefs.FloatingAddressOnCommand = false;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var first = new Tab { Name = "First opener", Url = origin + "/owner1" };
        var other = new Tab { Name = "Other opener", Url = origin + "/owner2" };
        var space = new Workspace { Profile = profile, ActiveId = first.Id, Tabs = [first, other] };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        async Task<TabPage> Front(string path)
        {
            for (var n = 0; n < 120 && window.FrontPeek?.Tab.Url != origin + path; n++) await Task.Delay(25, token);
            var view = window.FrontPeek;
            Check(view?.Tab.Url == origin + path, "The peek in front should be " + path + ", found " + view?.Tab.Url);
            await WaitFor(view!, path, token);
            await Idle(window, token);
            Check(view!.View.IsVisible, "A restored peek has a presentation source.");
            return view;
        }
        TextBox? Editor() => VisualChildren(window).OfType<TextBox>().FirstOrDefault(box =>
            box.IsVisible && AutomationProperties.GetName(box) == "Search or enter an address");
        async Task CheckReload(string command, TabPage page, string path)
        {
            await page.Execute("window.reloadProbe = 729");
            window.ExecuteCommand(command);
            for (var n = 0; n < 180 && await page.Execute("window.reloadProbe") == "729"; n++)
                await Task.Delay(25, token);
            await WaitFor(page, path, token);
            Check(await page.Execute("window.reloadProbe === undefined") == "true", command + " reloads " + path);
        }
        try
        {
            await WaitFor(window.GetPage(first), "/owner1", token);
            window.PeekLink(window.GetPage(first), new Uri(origin + "/peek-1"));
            var one = await Front("/peek-1");
            var point = one.View.TranslatePoint(new Point(), window);
            Check(point.X > 40 && point.Y > 15 && one.View.ActualWidth > window.ActualWidth * .4,
                "The peek is a centered panel over the page.");
            await one.Execute("""
                (() => {
                  const link = document.createElement('a');
                  link.target = '_blank';
                  link.href = '/peek-2';
                  link.style.cssText = 'display:block;position:fixed;inset:0;z-index:2000';
                  document.body.replaceChildren(link);
                  window.savedInPeek = 'initial';
                })()
                """);
            foreach (var action in new[] { "mousePressed", "mouseReleased" })
                await one.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    $$"""{"type":"{{action}}","x":24,"y":24,"button":"left","clickCount":1}""").WaitAsync(token);
            var two = await Front("/peek-2");
            Check(window.PeeksFor(first).SequenceEqual(new[] { one, two }) && !one.View.IsVisible &&
                space.Tabs.Count == 2, "A target-blank activation pushes a second peek over the first.");
            window.ExecuteCommand("address");
            await Idle(window, token);
            Check(Editor()?.Text.Contains("/peek-2") == true && window.FloatingAddressVisible,
                "Ctrl+L over a peek starts with that page’s address.");
            window.ExecuteCommand("address");
            Check(Editor() == null && window.FrontPeek == two, "A second Ctrl+L leaves the current peek alone.");
            window.ExecuteCommand("switch");
            await Idle(window, token);
            Check(window.FloatingAddressVisible && window.FrontPeek == two, "The switcher opens above the peek.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            prefs.AlwaysShowAddress = true;
            window.RefreshPreferences();
            await Idle(window, token);
            window.ExecuteCommand("address");
            await Idle(window, token);
            Check(Editor()?.Text.Contains("/peek-2") == true && !window.FloatingAddressVisible,
                "A visible address line lets a peek edit its own URL inline.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            prefs.FloatingAddressOnCommand = true;
            window.ExecuteCommand("address");
            await Idle(window, token);
            Check(window.FloatingAddressVisible && Editor()?.Text.Contains("/peek-2") == true,
                "A peek respects a floating Ctrl+L preference even with an address line.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(window.FrontPeek == two && !window.FloatingAddressVisible, "Escape puts away the field first.");
            window.ExecuteCommand("address");
            window.SubmitAddress(origin + "/retargeted", forceSearch: false);
            await WaitFor(two, "/retargeted", token);
            Check(first.Url == origin + "/owner1" && window.FrontPeek == two, "Submitting the field navigates the peek alone.");
            await window.GetPage(first).Execute("window.ownerMarker = 17");
            foreach (var command in new[] { "reload", "reloadOrigin" })
            {
                await CheckReload(command, two, "/retargeted");
                Check(await window.GetPage(first).Execute("window.ownerMarker") == "17" &&
                    window.Active == first && window.FrontPeek == two, command + " leaves the opener untouched.");
            }
            Check(window.CanStep(true), "Back follows the peek's navigation history.");
            window.ExecuteCommand("back");
            await WaitFor(two, "/peek-2", token);
            window.ExecuteCommand("forward");
            await WaitFor(two, "/retargeted", token);
            window.ExecuteCommand("address");
            window.Select(other);
            await WaitFor(window.GetPage(other), "/owner2", token);
            Check(window.FrontPeek == null && !two.View.IsVisible && two.Core!.IsMuted, "Switching tabs hides and mutes a waiting stack.");
            Check(Editor() == null, "Switching tabs takes down the peek field.");
            window.ExecuteCommand("address");
            await Idle(window, token);
            Check(Editor()?.Text.Contains("/owner2") == true, "A parked peek does not take the field.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            window.PeekLink(window.GetPage(other), new Uri(origin + "/third-peek"));
            var third = await Front("/third-peek");
            Check(window.PeekStacks.Select(stack => stack.Owner).SequenceEqual(new[] { other, first }),
                "The overview lists the foreground stack before parked stacks.");
            Invoke(window, "Show all peeks");
            await Idle(window, token);
            Check(VisualChildren(window).OfType<Button>().Count(button => button.IsVisible &&
                AutomationProperties.GetName(button).StartsWith("Show peek ")) == 3, "The overview includes every page.");
            window.BringPeekToFront(first, one);
            await Front("/peek-1");
            Check(window.Active == first && window.PeeksFor(first).SequenceEqual(new[] { two, one }) &&
                await one.Execute("window.savedInPeek") == "\"initial\"", "Picking the lower page restores it without a reload.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(one.IsDisposed && window.FrontPeek == two && !two.IsDisposed, "Escape removes only the top page.");
            await two.Execute("window.shouldRemain = 729");
            Invoke(window, "Open peek in Split View");
            await Idle(window, token);
            Check(window.Active == two.Tab && window.GetPage(two.Tab) == two && !two.IsPeek &&
                space.Splits.Single().SequenceEqual(new[] { first.Id, two.Tab.Id }) &&
                await two.Execute("window.shouldRemain") == "729", "Keeping a peek preserves WebView2 state and pairs it with the owner.");
            window.Select(other);
            await Front("/third-peek");
            Invoke(window, "Show all peeks");
            await Idle(window, token);
            Invoke(window, "Close all peeks");
            await Idle(window, token);
            Check(third.IsDisposed && window.PeekStacks.Count == 0 && space.Tabs.Count == 3, "Close all peeks leaves the row alone.");
            await CheckReload("reload", window.GetPage(other), "/owner2");
            prefs.KeepPeeksOpen = false;
            window.PeekLink(window.GetPage(other), new Uri(origin + "/temporary"));
            var temporary = await Front("/temporary");
            window.Select(first);
            Check(temporary.IsDisposed && window.FrontPeek == null, "The default puts a peek away on switching tabs.");

            var extra = new Tab { Url = origin + "/fourth-pane" };
            space.Tabs.Add(extra);
            var full = new[] { first.Id, two.Tab.Id, other.Id, extra.Id };
            space.Splits = [full.ToList()];
            space.SplitShapes = [new(full, SplitAxis.Horizontal, [2, 2], [.5, .5], [.5, .5, .5, .5])];
            window.RefreshPreferences();
            window.PeekLink(window.GetPage(first), new Uri(origin + "/peek-full"));
            var overFullSplit = await Front("/peek-full");
            Invoke(window, "Open peek in Split View");
            await Idle(window, token);
            Check(window.Active == overFullSplit.Tab && window.GetPage(overFullSplit.Tab) == overFullSplit &&
                !overFullSplit.IsPeek && space.Splits.Single().SequenceEqual(full),
                "At the four-pane limit the split button keeps the same live peek as a separate tab.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
            (prefs.KeepPeeksOpen, prefs.PeekOverview, prefs.AlwaysShowAddress, prefs.FloatingAddressOnCommand,
                prefs.Layout, prefs.Sidebar) = before;
            app.PreferencesChanged();
        }
    }
}
