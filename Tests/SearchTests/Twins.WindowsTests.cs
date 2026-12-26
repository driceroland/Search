namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseTwins(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.MirrorsTabs, prefs.MovesLivePages, prefs.LazyTabs, prefs.TabsOutPinless);
        prefs.MirrorsTabs = prefs.MovesLivePages = prefs.LazyTabs = true;
        prefs.TabsOutPinless = true;
        app.RefreshTwins();
        var pageTab = new Tab { Url = origin + "/twins-document" };
        var pin = new Tab { Url = origin + "/twins-pin" };
        pin.SetPin(true);
        var blank = new Tab();
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var space = new Workspace { Profile = profile, Tabs = [pin, pageTab], ActiveId = pageTab.Id };
        var left = app.OpenWindow(new WindowSession { Spaces = [space] }, show: false);
        var rightSpace = new Workspace
        {
            Id = space.Id, Profile = profile, Tabs = [blank], ActiveId = blank.Id
        };
        var right = app.OpenWindow(new WindowSession { Spaces = [rightSpace] }, show: false);
        var foreignSpace = new Workspace { Id = space.Id, Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var foreign = app.OpenWindow(new WindowSession { Spaces = [foreignSpace] }, show: false);
        try
        {
            PresentTwinWindow(left);
            PresentTwinWindow(right);
            var original = left.GetPage(pageTab);
            await WaitFor(original, "/twins-document", token);
            var controller = original.Core!;
            await original.Execute("history.pushState({kept: true}, '', '#draft'); window.twinsDraft = 'same document';");
            while (!pageTab.Url.EndsWith("#draft")) await Task.Delay(20, token);
            var privateTab = new Tab { Private = true, Url = origin + "/twins-private" };
            space.Tabs.Add(privateTab);
            app.FlushTwins();
            var twin = rightSpace.Tabs.Single(tab => tab.TwinId != null);
            Check(twin.TwinId == pageTab.TwinId && twin.Id != pageTab.Id && !right.HasLivePage(twin) &&
                twin.Url.EndsWith("#draft") && privateTab.TwinId == null && !foreignSpace.Tabs.Any(tab => tab.TwinId != null),
                "A matching window lists the sleeping twin, and the private tab, pin and foreign profile stay local.");

            right.Select(twin, focus: false);
            await Idle(right, token);
            Check(!left.HasLivePage(pageTab) && right.GetPage(twin).Core == controller &&
                await original.Execute("[window.twinsDraft, history.state.kept, location.hash]") == "[\"same document\",true,\"#draft\"]" &&
                VisualChildren(left).OfType<Button>().Any(button => Equals(button.Content, "Bring here")),
                "Picking the twin moves the controller, including script and history state, and leaves a Bring here button.");
            await original.Execute("document.title = 'Twins moved document'");
            for (var n = 0; n < 100 && !right.Title.Contains("Twins moved document"); n++) await Task.Delay(20, token);
            Check(right.Title.Contains("Twins moved document") && !left.HasLivePage(pageTab),
                "The receiving window displays subsequent WebView2 events while the donor stays asleep.");

            right.CloseRequested();
            await Idle(left, token);
            Check(left.HasLivePage(pageTab) && left.GetPage(pageTab).Core == controller &&
                await original.Execute("window.twinsDraft") == "\"same document\"",
                "Closing the window with the live page hands back the same controller and document.");
            await ExerciseTwinGuards(app, left, space, pageTab, pin, origin, token);
        }
        finally
        {
            foreign.CloseRequested();
            if (!right.IsClosed) right.CloseRequested();
            left.CloseRequested();
            (prefs.MirrorsTabs, prefs.MovesLivePages, prefs.LazyTabs, prefs.TabsOutPinless) = before;
            app.RefreshTwins();
        }
    }

    private static async Task ExerciseTwinGuards(App app, BrowserWindow left, Workspace space, Tab pageTab, Tab pin,
        string origin, CancellationToken token)
    {
        (BrowserWindow Window, Tab Pin) OpenPinPeer()
        {
            var otherPin = new Tab { Url = pin.PinHome!, LivePinId = pin.Id };
            otherPin.SetPin(true);
            var blank = new Tab();
            var row = new Workspace { Id = space.Id, Profile = space.Profile, Tabs = [otherPin, blank], ActiveId = blank.Id };
            var window = app.OpenWindow(new WindowSession { Spaces = [row] }, show: false);
            PresentTwinWindow(window);
            app.FlushTwins();
            return (window, otherPin);
        }

        left.Select(pin, focus: false);
        var livePin = left.GetPage(pin);
        await WaitFor(livePin, "/twins-pin", token);
        await livePin.Execute("window.twinsPinDraft = 17");
        var pinController = livePin.Core;
        left.TogglePinless();
        var hiddenPeer = OpenPinPeer();
        try
        {
            hiddenPeer.Window.Select(hiddenPeer.Pin, focus: false);
            var separate = hiddenPeer.Window.GetPage(hiddenPeer.Pin);
            await WaitFor(separate, "/twins-pin", token);
            Check(left.Capture().Pinless && left.HasLivePage(pin) && separate.Core != pinController,
                "A hidden pin keeps its controller when another window explicitly selects that pin.");
        }
        finally { hiddenPeer.Window.CloseRequested(); }
        left.TogglePinless();

        var visiblePeer = OpenPinPeer();
        try
        {
            visiblePeer.Window.Select(visiblePeer.Pin, focus: false);
            Check(!left.HasLivePage(pin) && visiblePeer.Window.GetPage(visiblePeer.Pin).Core == pinController &&
                await livePin.Execute("window.twinsPinDraft") == "17",
                "The same visible pin in the same space acquires the original live document.");

            var companion = left.OpenTab(origin + "/twins-split", foreground: false);
            space.Splits.Add([pageTab.Id, companion.Id]);
            left.Select(companion, focus: false);
            var original = left.GetPage(pageTab);
            var twin = visiblePeer.Window.TwinSpace.Tabs.Single(tab => tab.TwinId == pageTab.TwinId);
            visiblePeer.Window.Select(twin, focus: false);
            var independent = visiblePeer.Window.GetPage(twin);
            await independent.StartAsync().WaitAsync(token);
            Check(left.HasLivePage(pageTab) && independent.Core != null && independent.Core != original.Core,
                "Picking a twin of a split pane leaves the pane's controller in place.");
        }
        finally { visiblePeer.Window.CloseRequested(); }
    }

    private static void PresentTwinWindow(BrowserWindow window)
    {
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.ShowInTaskbar = window.ShowActivated = false;
        window.Show();
    }
}
