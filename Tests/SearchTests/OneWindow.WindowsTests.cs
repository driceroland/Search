using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseOneWindow(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback &&
            Path.GetFullPath(app.Runtime.UserDataFolder).Equals(Path.Combine(app.DataPath, "WebView2"), StringComparison.OrdinalIgnoreCase),
            "One window exercises a dedicated WebView2 environment with a loopback server.");
        var prefs = app.Prefs;
        var before = (prefs.ProfilesInOneWindow, prefs.UsesSpaces, prefs.SaveHistory, prefs.KeepsSignIns, prefs.RestoreSession,
            prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover, prefs.WrapSpaces, prefs.ShowsPlayer, prefs.OneWindowProfileOrder);
        var canCloseLast = app.NextRegularWindow() == null;
        prefs.ProfilesInOneWindow = false;
        prefs.UsesSpaces = prefs.SaveHistory = prefs.KeepsSignIns = prefs.RestoreSession = true;
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.ShowsPlayer = true;
        prefs.HideSidebarUntilHover = prefs.WrapSpaces = false;
        var personal = ProfileSpace("Personal", "/one-window-personal");
        var work = ProfileSpace("Work", "/one-window-work");
        var otherWork = new Workspace { Name = "Projects", Profile = work.Profile };
        var left = Open([personal]);
        var right = Open([work, otherWork]);
        var opened = new List<BrowserWindow> { left, right };
        try
        {
            Check(left.IsVisible && right.IsVisible && !app.TryJoinProfile(left, work.Profile),
                "With the preference off, the two profiles have independent windows.");
            var first = left.GetPage(left.Active!);
            var second = right.GetPage(right.Active!);
            await WaitFor(first, "/one-window-personal", token);
            await WaitFor(second, "/one-window-work", token);
            var firstController = first.Core!;
            var secondController = second.Core!;
            Check(firstController.Profile.ProfileName == personal.Profile && secondController.Profile.ProfileName == work.Profile,
                "Each page is attached to its own WebView2 profile.");
            await first.Execute("document.cookie='owner=Personal; Path=/'; localStorage.owner='Personal'; window.oneWindowMarker=17;");
            await second.Execute("document.cookie='owner=Work; Path=/'; localStorage.owner='Work'; window.oneWindowMarker=29;");
            await first.Execute("""
                const canvas = document.createElement('canvas');
                const video = document.createElement('video');
                document.body.append(canvas, video);
                video.muted = true;
                video.srcObject = canvas.captureStream(10);
                video.play();
                canvas.getContext('2d').fillRect(0, 0, 10, 10);
                """);
            Check(await first.Execute("document.querySelector('video').paused") == "false",
                "The silent loopback media is playing before the profile switch.");
            first.Tab.PlayingAudio = true; // Supply notification for a silent fixture.

            prefs.ProfilesInOneWindow = true;
            var spaces = app.OneWindowSpaces(left).ToList();
            var workIndex = spaces.IndexOf(work);
            Check(workIndex > spaces.IndexOf(personal) && spaces[workIndex + 1] == otherWork,
                "Cross-profile shortcuts enumerate spaces in profile order.");
            if (workIndex < 9)
                Check(left.RunShortcut((Key)((int)Key.D1 + workIndex),
                    prefs.SpacesOnControl ? ModifierKeys.Control : ModifierKeys.Control | ModifierKeys.Alt),
                    "The numbered space shortcut selects a space in another profile.");
            else
                left.ExecuteCommand("spaces." + (workIndex + 1));
            await Idle(right, token);
            Check(left.IsTucked && !left.IsVisible && !left.ShowInTaskbar && right.IsVisible && right.ShowInTaskbar &&
                right.ActiveProfileSpace == work && left.ProfileMergeId == right.ProfileMergeId &&
                Math.Abs(right.Left - left.Left) < 1 && Math.Abs(right.Top - left.Top) < 1 &&
                right.Width == left.Width && right.Height == left.Height,
                "A cross-profile space shortcut swaps the visible window at the same bounds and tucks its predecessor.");
            Check(await second.Execute("document.cookie === 'owner=Work' && localStorage.owner === 'Work' && window.oneWindowMarker === 29") == "true",
                "The incoming controller keeps its isolated cookie, storage and live document.");
            Invoke(right, "Pause " + first.Tab.Label);
            for (var attempt = 0; attempt < 30 && await first.Execute("document.querySelector('video').paused") != "true"; attempt++)
                await Task.Delay(30, token);
            Check(await first.Execute("document.querySelector('video').paused") == "true",
                "The visible profile can pause media in the tucked profile's existing document.");
            await Idle(right, token);
            Invoke(right, "Go to playing tab " + first.Tab.Label);
            await Idle(left, token);
            Check(left.IsVisible && right.IsTucked && left.Active == first.Tab,
                "Selecting a tucked player row returns to its owning profile and tab.");
            first.Tab.PlayingAudio = false;
            Check(app.TryJoinProfile(left, work.Profile), "The profile command returns to Work.");
            await Idle(right, token);

            var tabList = VisualChildren(right).OfType<ScrollViewer>()
                .Single(item => AutomationProperties.GetName(item) == "Tab list");
            var step = new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, MouseButton.XButton1)
                { RoutedEvent = Mouse.PreviewMouseDownEvent };
            tabList.RaiseEvent(step);
            await Idle(left, token);
            Check(step.Handled && left.IsVisible && right.IsTucked,
                "A space step past the first space of a profile returns to the preceding profile.");
            Check(app.OpenChosenLink(new Uri(origin + "/one-window-routed"), otherWork.Id, little: false) &&
                right.IsVisible && left.IsTucked && right.ActiveProfileSpace == otherWork &&
                right.Active?.Url == origin + "/one-window-routed",
                "A chosen external link opens under the correct profile and space in the merged window.");
            await WaitFor(right.GetPage(right.Active!), "/one-window-routed", token);
            right.ChangeSpace(work);
            right.ExecuteCommand("fullscreen");
            Check(right.WindowFillsScreen, "The active profile enters browser full screen.");
            Check(app.TryJoinProfile(right, personal.Profile), "The profile command returns to the first profile in full screen.");
            await Idle(left, token);
            Check(left.WindowFillsScreen && !right.WindowFillsScreen && left.IsVisible && !right.IsVisible &&
                first.Core == firstController && second.Core == secondController &&
                await first.Execute("document.cookie === 'owner=Personal' && localStorage.owner === 'Personal' && window.oneWindowMarker === 17") == "true",
                "Full-screen switching retains both controllers and the original document.");
            left.ExecuteCommand("fullscreen");

            var group = app.SavedWindows().Where(window => window.MergeId == left.ProfileMergeId).ToArray();
            Check(group.Length == 2 && group.Count(window => !window.Tucked) == 1 &&
                group.Single(window => !window.Tucked).SpaceId == personal.Id,
                "Session capture keeps both records and remembers the front profile.");

            var separate = Open([new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N") }]);
            opened.Add(separate);
            left.CloseRequested();
            Check(left.IsClosed && right.IsClosed && !separate.IsClosed, "Closing a group closes only its profile windows.");
            separate.ExecuteCommand("reopen");
            var reopened = app.NextRegularWindow(personal.Profile) ??
                throw new InvalidOperationException("Reopen from another profile did not restore the merged window.");
            opened.Add(reopened);
            Check(reopened.IsVisible && reopened.CurrentProfile == personal.Profile &&
                app.SavedWindows().Count(window => window.MergeId == reopened.ProfileMergeId && window.Tucked) == 1 &&
                app.OneWindowSpaces(reopened).Where(space => space.Profile == personal.Profile || space.Profile == work.Profile)
                    .Select(space => space.Id).SequenceEqual(new[] { personal.Id, work.Id, otherWork.Id }),
                "Reopening a closed group restores its active profile and tucked sibling.");

            prefs.ProfilesInOneWindow = false;
            app.UnmergeProfileWindows();
            var standalone = app.NextRegularWindow(work.Profile)!;
            opened.Add(standalone);
            Check(reopened.IsVisible && standalone.IsVisible && reopened.ProfileMergeId == null && standalone.ProfileMergeId == null &&
                !app.TryJoinProfile(reopened, work.Profile), "Turning off the option reveals the tucked window on its own.");

            if (canCloseLast)
            {
                separate.CloseRequested();
                prefs.ProfilesInOneWindow = true;
                Check(app.TryJoinProfile(reopened, work.Profile), "Separate profile windows can join again.");
                standalone.CloseRequested();
                Check(app.NextRegularWindow() == null && app.SavedWindows().Count == 2,
                    "The last merged window is kept with both profile records when closed.");
                var last = app.OpenWindow(show: false);
                opened.Add(last);
                var tucked = app.NextRegularWindow(personal.Profile)!;
                opened.Add(tucked);
                Check(last.CurrentProfile == work.Profile && !last.IsTucked && tucked.IsTucked &&
                    last.ProfileMergeId == tucked.ProfileMergeId, "New Window restores the last whole group and its front profile.");
                Check(app.DeleteOneWindowProfile(last) && last.IsClosed && tucked.IsVisible && tucked.ProfileMergeId == null,
                    "Removing the visible profile promotes the remaining member.");
            }
        }
        finally
        {
            foreach (var window in opened.Where(window => !window.IsClosed).ToArray())
                if (!window.IsClosed) window.CloseRequested();
            (prefs.ProfilesInOneWindow, prefs.UsesSpaces, prefs.SaveHistory, prefs.KeepsSignIns, prefs.RestoreSession,
                prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover, prefs.WrapSpaces, prefs.ShowsPlayer,
                prefs.OneWindowProfileOrder) = before;
        }

        BrowserWindow Open(List<Workspace> spaces)
        {
            var window = app.OpenWindow(new WindowSession { Spaces = spaces, Left = -30000, Top = -30000 }, show: false);
            window.WindowStartupLocation = WindowStartupLocation.Manual;
            window.Left = window.Top = -30000;
            window.ShowActivated = false;
            window.Show();
            return window;
        }

        Workspace ProfileSpace(string name, string path)
        {
            var tab = new Tab { Url = origin + path };
            return new Workspace
            {
                Name = name, Profile = "Profile-" + Guid.NewGuid().ToString("N"),
                ActiveId = tab.Id, Tabs = [tab]
            };
        }
    }
}
