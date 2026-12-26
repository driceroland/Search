using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseTabSleep(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Tab sleep uses only the loopback test pages.");
        var prefs = app.Prefs;
        var previous = (prefs.SleepTabs, prefs.SleepAfterMinutes, prefs.SavePower, prefs.CloseAfterHours,
            prefs.KeepsSitesAwake, prefs.AwakeSites, prefs.SiteNotifications);
        prefs.SleepTabs = true;
        prefs.SleepAfterMinutes = 120;
        prefs.SavePower = prefs.KeepsSitesAwake = prefs.SiteNotifications = true;
        prefs.CloseAfterHours = 0;
        prefs.AwakeSites = [];
        var before = new Tab { Url = origin + "/sleep-before" };
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N"), Tabs = [before], ActiveId = before.Id };
        var window = app.OpenWindow(new WindowSession { Spaces = [space], SpaceId = space.Id });
        try
        {
            await WaitFor(window.GetPage(before), "/sleep-before", token);
            var front = window.OpenTab(origin + "/sleep-front");
            var page = window.GetPage(front);
            await WaitFor(page, "/sleep-front", token);
            await page.Execute("""
                document.body.innerHTML = '<div id="box" style="height:150px;overflow:auto"><div style="height:1400px">Text</div></div><textarea id="draft"></textarea>';
                document.getElementById('box').scrollTop = 188;
                sessionStorage.setItem('testSleep', 'kept');
                """);
            var core = page.Core!;
            prefs.KeepAwake(front, true);
            Check(await window.PutToSleep(front, manual: true, leaveFront: true) == "kept awake for this site" &&
                window.Active == front && !core.IsSuspended, "A kept-awake front tab stays in front.");
            prefs.KeepAwake(front, false);
            front.Pinned = true;
            await core.Profile.SetPermissionStateAsync(CoreWebView2PermissionKind.Notifications, origin,
                CoreWebView2PermissionState.Allow).WaitAsync(token);
            try
            {
                Check(await window.PutToSleep(front, manual: true, leaveFront: true) ==
                    "pinned, and its site may send notifications" && window.Active == front,
                    "A notifying pin is exempt even when sleep is explicitly requested.");
            }
            finally
            {
                await core.Profile.SetPermissionStateAsync(CoreWebView2PermissionKind.Notifications, origin,
                    CoreWebView2PermissionState.Default).WaitAsync(token);
                front.Pinned = false;
                front.LetGo = null;
            }
            var reason = await window.PutToSleep(front, manual: true, leaveFront: true);
            Check(reason == null && window.Active == before && core.IsSuspended && space.Tabs.Contains(front),
                "Put Tab to Sleep should leave the front page for the previous one. " + reason);
            Check(await window.TabMemory(front) == null && core.IsSuspended, "Hover cannot wake a sleeping page.");
            window.Select(front);
            await Idle(window, token);
            Check(!core.IsSuspended && await page.Execute("""
                document.getElementById('box').scrollTop === 188 && sessionStorage.getItem('testSleep') === 'kept'
                """) == "true", "Waking preserved the live document, inner scroll position and session state.");
            var memory = await window.TabMemory(front);
            Check(memory != null && (memory.EndsWith(" MB") || memory.EndsWith(" GB")), "A live renderer reports its memory.");

            window.Select(before);
            await Idle(window, token);
            front.LastUsed = DateTimeOffset.UtcNow.AddMinutes(-11);
            front.LeftScreen = null;
            await window.CheckInactive(DateTimeOffset.UtcNow, energySaver: false, MemoryPressure.Normal);
            Check(!core.IsSuspended, "Later leaves an eleven-minute-old tab awake.");
            await window.CheckInactive(DateTimeOffset.UtcNow, energySaver: true, MemoryPressure.Normal);
            Check(core.IsSuspended, "Energy Saver caps Later at ten minutes.");
            window.Select(front);
            await Idle(window, token);
            await page.Execute("""
                const child = document.createElement('iframe');
                child.srcdoc = '<textarea></textarea>';
                document.body.appendChild(child);
                """);
            for (var n = 0; n < 60 && await page.Execute("!!document.querySelector('iframe').contentDocument.querySelector('textarea')") != "true"; n++)
                await Task.Delay(20, token);
            await page.Execute("document.querySelector('iframe').contentDocument.querySelector('textarea').focus()");
            await core.CallDevToolsProtocolMethodAsync("Input.insertText", """{"text":"frame draft"}""").WaitAsync(token);
            Check(await page.CheckSleep() is { Typed: true }, "Trusted text in a child frame protects its entire tab.");
            await page.Execute("document.querySelector('iframe').remove()");
            for (var n = 0; n < 60 && await page.CheckSleep() is not { Typed: false }; n++)
                await Task.Delay(20, token);
            Check(await page.CheckSleep() is { Typed: false }, "Detaching a frame releases its draft guard.");
            page.FocusPage();
            await page.Execute("document.getElementById('draft').focus()");
            await core.CallDevToolsProtocolMethodAsync("Input.insertText", """{"text":"keep this draft"}""").WaitAsync(token);
            Check(await page.CheckSleep() is { Typed: true }, "The main textarea should contain test input.");
            window.ConfirmDraftSleepForTest = () => false;
            var declined = await window.PutToSleep(front, manual: true, leaveFront: true);
            Check(declined == "cancelled" && window.Active == front && !core.IsSuspended,
                "Declining the sleep warning leaves the draft in front. " + declined);

            window.Select(before);
            await Idle(window, token);
            var age = DateTimeOffset.UtcNow.AddDays(-2);
            front.LastUsed = age;
            front.LeftScreen = null;
            var sibling = new Tab { Url = origin + "/sleep-sibling", LastUsed = age };
            space.Tabs.Add(sibling);
            space.Splits.Add([front.Id, sibling.Id]);
            prefs.CloseAfterHours = 12;
            await window.CheckInactive(DateTimeOffset.UtcNow, false, MemoryPressure.Critical);
            Check(!core.IsSuspended && space.Tabs.Contains(front) && space.Tabs.Contains(sibling) &&
                window.Library.ArchivedTabs.Count == 0, "A draft blocks both critical-pressure sleep and retirement of its whole split.");
            await page.Execute("document.getElementById('draft').value = ''");
            await window.CloseLeftAlone(DateTimeOffset.UtcNow);
            Check(!space.Tabs.Contains(front) && !space.Tabs.Contains(sibling) && window.Active == before &&
                window.Library.ArchivedTabs.Count == 2, "Once both halves are idle the split closes and both pages enter the archive.");
            app.ClearHistory(space.Profile);
            Check(window.Library.ArchivedTabs.Count == 0, "History clearing also empties the profile archive.");
            var source = window.GetPage(before);
            StartDownload(source, origin, "/slow-download");
            var active = await Poll(() => app.Fetches.Running(space.Profile).FirstOrDefault(item =>
                item.SourceTab == before.Id), token, "A test transfer must identify its source tab.");
            var stay = window.OpenTab(origin + "/sleep-stay");
            await WaitFor(window.GetPage(stay), "/sleep-stay", token);
            before.LeftScreen = null;
            before.LastUsed = age;
            await window.CheckInactive(DateTimeOffset.UtcNow, false, MemoryPressure.Critical);
            Check(!source.IsDisposed && !source.Core!.IsSuspended && space.Tabs.Contains(before),
                "The source of a running transfer cannot sleep or close.");
            app.Fetches.Dismiss(active);
            prefs.CloseAfterHours = 0;
            window.Hide();
            await Poll(() => source.Core?.IsSuspended == true && window.GetPage(stay).Core?.IsSuspended == true ? source : null,
                token, "Tray hide should immediately put eligible pages to sleep.");
            window.Show();
            await Idle(window, token);
            Check(window.GetPage(stay).Core?.IsSuspended == false && source.Core?.IsSuspended == true,
                "Only the pages on screen wake when the window returns.");
        }
        finally
        {
            (prefs.SleepTabs, prefs.SleepAfterMinutes, prefs.SavePower, prefs.CloseAfterHours,
                prefs.KeepsSitesAwake, prefs.AwakeSites, prefs.SiteNotifications) = previous;
            app.Fetches.ForgetFolder(space.Id);
            window.CloseRequested();
        }
        await ExerciseSleepActivity(app, origin, token);
    }
}
