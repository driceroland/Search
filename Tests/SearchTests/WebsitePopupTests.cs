using System.Text.Json;
using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseWebsitePopups(App app, string origin, CancellationToken token)
    {
        var screen = new Rect(-1280, 40, 1280, 760);
        Check(BrowserWindow.PopupFrame(400, 500, screen) == new Rect(-840, 170, 400, 500) &&
            BrowserWindow.PopupFrame(100000, 100000, screen) == screen &&
            BrowserWindow.PopupFrame(-1, 0, screen).Size == new Size(200, 150) &&
            BrowserWindow.PopupFrame(double.NaN, null, screen).Size == new Size(480, 600),
            "A website window fits and centers in the opener's work area.");
        var prefs = app.Prefs;
        Check(prefs.PopupWindows && prefs.SiteNotifications && prefs.BlockPopups, "Pop-up and notification defaults.");
        var window = app.OpenWindow(new WindowSession());
        BrowserWindow? popup = null;
        try
        {
            var top = window.OpenTab(origin + "/popup-source");
            var page = window.GetPage(top);
            await WaitFor(page, "/popup-source", token);
            var host = new Uri(origin).Host;
            var requests = new List<string>();
            page.Core!.NewWindowRequested += (_, args) =>
                requests.Add($"{args.Uri} user={args.IsUserInitiated} sized={args.WindowFeatures.HasSize}");

            async Task Request(string destination, bool gesture, bool sized)
            {
                var expression = $"void window.open('{destination}', '_blank', '{(sized ? "width=400,height=500" : "")}')";
                var result = await page.Core!.CallDevToolsProtocolMethodAsync("Runtime.evaluate",
                    JsonSerializer.Serialize(new { expression, userGesture = gesture })).WaitAsync(token);
                Check(!result.Contains("exceptionDetails"), result);
                await Idle(window, token);
            }

            async Task Until(Func<bool> condition, string description)
            {
                for (var n = 0; n < 100 && !condition(); n++) await Task.Delay(25, token);
                Check(condition(), description + " Requests " + string.Join("; ", requests) + " current " + window.Active?.Url);
            }

            await Until(() => top.Popups.Requests.Count == 1, "An automatic window appears in the blocked list.");
            await Idle(window, token);
            Invoke(window, "Blocked pop-ups");
            await Idle(window, token);
            Invoke(window, "Open blocked pop-up " + host + "/blocked");
            await Idle(window, token);
            var plain = window.Active!;
            Check(plain != top && !plain.Private && top.Popups.Requests.Count == 0, "Opening a refused link makes a normal tab.");
            await WaitFor(window.GetPage(plain), "/blocked", token);
            Check(await window.GetPage(plain).Execute("window.opener === null") == "true", "The manual tab has no script opener.");
            window.Select(top);
            await Idle(window, token);
            page.Core.Navigate(origin + "/pending-source");
            await WaitFor(page, "/pending-source", token);
            await Until(() => top.Popups.Requests.Count == 1, "Blocked list reappears.");
            await Idle(window, token);
            Invoke(window, "Blocked pop-ups");
            await Idle(window, token);
            Invoke(window, "Always allow " + host);
            await Idle(window, token);
            Check(prefs.PopupSites.Contains(host) && top.Popups.Requests.Count == 0, "The site is saved without replaying the request.");
            page.Core.Navigate(origin + "/allowed-source");
            BrowserWindow? FindWindow() => app.Windows.OfType<BrowserWindow>().SingleOrDefault(w => w.WebsitePopup);
            await Until(() => FindWindow() != null, "Allowed sized popup opens as a separate window.");
            popup = FindWindow()!;
            var child = popup.GetPage(popup.Active!);
            await WaitFor(child, "/popup-live", token);
            Check(popup.CurrentTabs.Count() == 1 && child.Core!.Profile.ProfileName == page.Core!.Profile.ProfileName &&
                !app.SavedWindows().SelectMany(w => w.Spaces).SelectMany(s => s.Tabs).Any(tab => tab.Url.EndsWith("/popup-live")),
                "A website window inherits its opener's profile and is excluded from session capture.");
            Check(await child.Execute("window.opener !== null") == "true", "A permitted WebView2 child keeps its script opener.");

            foreach (var reason in new[] { "use your location", "send notifications" })
            {
                var replies = new List<(bool, bool)>();
                child.AskPermission(new Uri(origin), reason, reason == "send notifications",
                    (allow, keep) => replies.Add((allow, keep)));
                Check(child.PermissionPending && replies.Count == 0, "The permission question belongs to the popup.");
                popup.RunShortcut(Key.Escape, ModifierKeys.None);
                Check(!child.PermissionPending && replies.SequenceEqual([(false, false)]), "Escape cancels exactly once.");
            }
            var decisions = new List<(bool, bool)>();
            child.AskPermission(new Uri(origin), "use your microphone", false, (allow, keep) => decisions.Add((allow, keep)));
            popup.CloseRequested();
            child.CancelPermission();
            Check(decisions.SequenceEqual([(false, false)]) && FindWindow() == null,
                "Closing the popup refuses a pending question exactly once.");
            popup = null;
            window.Activate();
            window.OpenSettings();
            await Idle(window, token);
            var settings = VisualChildren(window).OfType<WpfSettings>().Single();
            settings.SwitchTo("Tabs");
            await Idle(window, token);
            void TurnOff(string name)
            {
                var button = VisualChildren(settings).OfType<CheckBox>().Single(box => AutomationProperties.GetName(box) == name);
                button.IsChecked = false;
                button.RaiseEvent(new RoutedEventArgs(CheckBox.ClickEvent));
            }
            TurnOff("Open sized pop-ups in small windows");
            Check(!prefs.PopupWindows, "The Tabs switch disables sized pop-up windows.");
            settings.SwitchTo("Privacy");
            await Idle(window, token);
            TurnOff("Let sites ask to send notifications");
            Check(!prefs.SiteNotifications, "The Privacy switch disables notification questions.");
            window.Select(top);
            await Idle(window, token);
            await Request("/popup-as-tab", true, true);
            await Until(() => window.Active?.Url == origin + "/popup-as-tab", "Disabling separate windows keeps sized requests in tabs.");
            Check(FindWindow() == null, "No spare window was created.");
            var denied = false;
            window.GetPage(window.Active!).AskPermission(new Uri(origin), "send notifications", true,
                (allow, keep) => denied = !allow && !keep);
            Check(denied, "Disabling notification questions declines without saving a site decision.");
            prefs.PopupSites.Clear();
            var privateTab = window.OpenTab(origin + "/popup-source", isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await WaitFor(privatePage, "/popup-source", token);
            await Until(() => privateTab.Popups.Requests.Count == 1, "The private request was blocked.");
            await Idle(window, token);
            Invoke(window, "Blocked pop-ups");
            await Idle(window, token);
            Invoke(window, "Open blocked pop-up " + host + "/blocked");
            await Idle(window, token);
            var opened = window.Active!;
            Check(opened != privateTab && opened.Private, "A manually opened private request stays private.");
            await WaitFor(window.GetPage(opened), "/blocked", token);
            Check(await window.GetPage(opened).Execute("window.opener === null") == "true", "No private opener.");
        }
        finally
        {
            prefs.PopupSites.Clear();
            prefs.PopupWindows = prefs.SiteNotifications = true;
            popup?.CloseRequested();
            window.CloseRequested();
        }
    }
}
