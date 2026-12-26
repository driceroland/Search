namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSleepActivity(App app, string origin, CancellationToken token)
    {
        var old = DateTimeOffset.UtcNow.AddDays(-2);
        var tab = new Tab { Url = origin + "/sleep-call" };
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N"), Tabs = [tab], ActiveId = tab.Id };
        var window = app.OpenWindow(new WindowSession { Spaces = [space], SpaceId = space.Id });
        var prefs = app.Prefs;
        var previous = (prefs.SleepTabs, prefs.CloseAfterHours);
        prefs.SleepTabs = true;
        prefs.CloseAfterHours = 12;
        try
        {
            var page = window.GetPage(tab);
            await WaitFor(page, "/sleep-call", token);
            await CheckSyntheticCapture(page);
            await page.Execute("""
                const frame = document.createElement('iframe');
                frame.srcdoc = '<p>Silent call fixture</p>';
                document.body.append(frame);
                """);
            const string frameLoaded = "!!document.querySelector('iframe').contentDocument.querySelector('p')";
            for (var attempt = 0; attempt < 60 && await page.Execute(frameLoaded) != "true"; attempt++)
                await Task.Delay(20, token);
            Check(await page.Execute(frameLoaded) == "true", "The call fixture frame loaded.");
            var idle = page.SleepState;
            await page.Execute("""
                (() => {
                  const child = document.querySelector('iframe').contentWindow;
                  const peer = child.testPeer = new child.RTCPeerConnection({ iceServers: [] });
                  // Supply negotiated state without opening devices, adding tracks or connecting a peer.
                  Object.defineProperty(peer, 'connectionState', { value: 'connected', configurable: true });
                  peer.getTransceivers = () => [{ currentDirection: 'recvonly', sender: { track: null },
                    receiver: { track: { readyState: 'live', muted: true } } }];
                  peer.dispatchEvent(new child.Event('connectionstatechange'));
                })()
                """);
            await Poll(() => page.SleepState != idle ? page : null, token, "The iframe reported its new activity.");
            Check(page.SleepDocument == idle.Navigation, "A call invalidates the sleep check within the same document.");
            Check(await window.PutToSleep(tab, manual: true, leaveFront: true) == "on a call" && window.Active == tab,
                "Putting the front tab to sleep keeps a silent child-frame call in front.");

            var other = window.OpenTab(origin + "/sleep-call-other");
            await WaitFor(window.GetPage(other), "/sleep-call-other", token);
            tab.LastUsed = old;
            tab.LeftScreen = null;
            await window.CheckInactive(DateTimeOffset.UtcNow, false, MemoryPressure.Critical);
            Check(space.Tabs.Contains(tab) && page.Core?.IsSuspended == false,
                "A silent call protects a background tab from both critical-pressure sleep and auto-close.");

            var active = page.SleepState;
            await page.Execute("""
                (() => {
                  const peer = document.querySelector('iframe').contentWindow.testPeer;
                  delete peer.connectionState;
                  peer.close();
                })()
                """);
            await Poll(() => page.SleepState != active ? page : null, token, "The iframe reported the call ending.");
            Check(await window.PutToSleep(tab) == null && page.Core?.IsSuspended == true,
                "A tab can sleep once its call ends.");
            await window.CloseLeftAlone(DateTimeOffset.UtcNow);
            Check(!space.Tabs.Contains(tab), "Once the call ends an idle tab can retire.");
        }
        finally
        {
            (prefs.SleepTabs, prefs.CloseAfterHours) = previous;
            window.CloseRequested();
        }
    }

    private static async Task CheckSyntheticCapture(TabPage page)
    {
        var result = await page.Execute($$"""
            (() => {
              class Track extends EventTarget {
                readyState = 'live';
                enabled = false;
                stop() { this.readyState = 'ended'; }
                clone() { return new Track(); }
              }
              class Devices {
                getUserMedia() {
                  return {then: (resolve, reject) => {
                    this.complete = resolve;
                    this.reject = reject;
                  } };
                }
                getDisplayMedia() { return {then: resolve => resolve({getTracks: () => [screen]})}; }
              }
              const globalThis = { __officeDrafts: () => false, MediaDevices: Devices, MediaStreamTrack: Track };
              {{TabPage.SleepProbeScript("sleepFixture")}}
              const devices = new Devices(), device = new Track(), screen = new Track();
              const reason = () => globalThis.sleepFixture()[1];
              const result = [];
              devices.getUserMedia();
              result.push(reason());
              devices.reject();
              result.push(reason());
              devices.getUserMedia();
              result.push(reason());
              devices.complete({getTracks: () => [device]});
              result.push(reason());
              const clone = device.clone();
              device.stop();
              result.push(reason());
              clone.stop();
              result.push(reason());
              devices.getDisplayMedia();
              result.push(reason());
              screen.readyState = 'ended';
              screen.dispatchEvent(new Event('ended'));
              result.push(reason());
              return result;
            })()
            """);
        Check(result == """["a question waiting",null,"a question waiting","on a call","on a call",null,"recording the screen",null]""",
            "Only pending and live capture, including muted and cloned tracks, protect the tab.");
    }
}
