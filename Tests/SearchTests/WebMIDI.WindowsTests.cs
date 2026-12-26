using System.Text.Json;
using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseWebMIDI(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Web MIDI smoke uses an isolated profile and a loopback fixture.");
        var before = app.Prefs.WebMIDI;
        var window = app.OpenWindow(new WindowSession());
        var fixtures = new List<SmokeMIDIInput>();
        try
        {
            Check(!before, "Web MIDI defaults off.");
            var tab = window.OpenTab(origin + "/midi-off");
            var page = window.GetPage(tab);
            await WaitFor(page, "/midi-off", token);
            page.MIDIInputFixture = () =>
            {
                var input = new SmokeMIDIInput();
                fixtures.Add(input);
                return input;
            };
            const string hidden = "typeof navigator.requestMIDIAccess === 'undefined' && typeof MIDIAccess === 'undefined' && typeof MIDIInput === 'undefined'";
            Check(await page.Execute(hidden) == "true", "The default document has no MIDI API.");

            app.Prefs.WebMIDI = true;
            window.RefreshPreferences();
            await page.UpdateDocumentScript();
            page.Navigate(new Uri(origin + "/midi-on"));
            await WaitFor(page, "/midi-on", token);
            Check(await page.Execute("""
                typeof navigator.requestMIDIAccess === 'function' && typeof MIDIAccess === 'function' &&
                typeof MIDIInput === 'function' && typeof MIDIOutput === 'undefined' && typeof __searchMIDIHost === 'undefined'
                """) == "true", "The input API is visible and the host binding stays isolated.");

            var privateTab = window.OpenTab(origin + "/midi-private", isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await WaitFor(privatePage, "/midi-private", token);
            Check(await privatePage.Execute(hidden) == "true", "Private tabs hide MIDI even when enabled.");
            window.Select(tab);
            window.Activate();
            Check(await page.Execute("""
                (() => {
                  const blank = document.createElement('iframe');
                  document.body.append(blank);
                  const hidden = typeof blank.contentWindow.navigator.requestMIDIAccess === 'undefined' &&
                    typeof blank.contentWindow.MIDIAccess === 'undefined';
                  blank.remove();
                  return hidden;
                })()
                """) == "true", "The initial about:blank frame cannot expose the native MIDI API.");
            await page.Execute("""
                var subframe = document.createElement('iframe');
                subframe.src = '/midi-subframe';
                subframe.onload = () => window.midiFrameHidden = typeof subframe.contentWindow.navigator.requestMIDIAccess === 'undefined' &&
                  typeof subframe.contentWindow.MIDIAccess === 'undefined';
                document.body.append(subframe);
                """);
            await WaitForDocumentCheck(page, "window.midiFrameHidden === true", "MIDI is unavailable in a same-origin subframe.", token);

            await Evaluate(page, """
                Object.defineProperty(navigator, 'userActivation', { value: { isActive: true } });
                window.midiResult = '';
                void navigator.requestMIDIAccess().then(() => window.midiResult = 'allowed', error => window.midiResult = error.name);
                """, gesture: false);
            await WaitForDocumentCheck(page, "window.midiResult === 'NotAllowedError'", "A page cannot spoof the required gesture.", token);
            Check(!page.PermissionPending && fixtures.Count == 0, "Ungestured requests reach neither the prompt nor an input backend.");

            await Request(page, sysex: true);
            await WaitForDocumentCheck(page, "window.midiResult === 'NotSupportedError'", "SysEx is rejected before consent.", token);
            Check(!page.PermissionPending && fixtures.Count == 0, "SysEx never opens an input session.");

            await Request(page);
            await Answer("Deny MIDI input");
            await WaitForDocumentCheck(page, "window.midiResult === 'NotAllowedError'", "Deny answers the page.", token);
            await Request(page);
            await WaitForDocumentCheck(page, "window.midiResult === 'NotAllowedError'", "Deny suppresses later prompts in this document.", token);
            Check(!page.PermissionPending && fixtures.Count == 0, "Denial never opens an input session.");

            page.Navigate(new Uri(origin + "/midi-next"));
            await WaitFor(page, "/midi-next", token);
            await Request(page);
            await Answer("Allow MIDI input");
            await WaitForDocumentCheck(page, "window.midiResult === 'allowed'", "A new document can request fresh consent.", token);
            Check(fixtures.Count == 1, "The input session starts once after explicit consent.");
            Check(await page.Execute("""
                window.access instanceof MIDIAccess && access.inputs.get('fixture') instanceof MIDIInput &&
                access.outputs.size === 0 && access.sysexEnabled === false
                """) == "true", "The granted API exposes only input.");
            await page.Execute("""
                access.inputs.get('fixture').onmidimessage = e => window.midiByte = e.data[0];
                history.pushState(null, '', '/midi-next#same-document');
                """);
            fixtures[0].Emit();
            await WaitForDocumentCheck(page, "window.midiByte === 254", "An input update reaches the approved document after same-document navigation.", token);
            fixtures[0].SetConnected(false);
            await WaitForDocumentCheck(page, "access.inputs.size === 0", "Disconnect removes the input.", token);
            fixtures[0].SetConnected(true);
            await WaitForDocumentCheck(page, "access.inputs.get('fixture')?.connection === 'open'", "Reconnect restores the open input.", token);

            page.Navigate(new Uri(origin + "/midi-new-document"));
            await WaitFor(page, "/midi-new-document", token);
            Check(fixtures[0].Disposed && fixtures.Count == 1, "A navigation closes the old input without granting its replacement.");
            await Request(page);
            await Answer("Allow MIDI input");
            await WaitForDocumentCheck(page, "window.midiResult === 'allowed'", "A replacement document needs its own consent.", token);
            Check(fixtures.Count == 2, "The two documents have separate input sessions.");

            app.Prefs.WebMIDI = false;
            window.RefreshPreferences();
            Check(fixtures[1].Disposed, "Turning the preference off closes the active input immediately.");
            await WaitForDocumentCheck(page, "access.inputs.size === 0", "The existing page loses its input after the setting is turned off.", token);
            await page.UpdateDocumentScript();
            page.Navigate(new Uri(origin + "/midi-disabled"));
            await WaitFor(page, "/midi-disabled", token);
            Check(await page.Execute(hidden) == "true", "A new document has no MIDI API after disabling.");
        }
        finally
        {
            app.Prefs.WebMIDI = before;
            window.CloseRequested();
        }

        async Task Request(TabPage page, bool sysex = false)
        {
            var options = sysex ? "{ sysex: true }" : "{}";
            await Evaluate(page, $$"""
                (() => {
                  window.midiResult = '';
                  const button = document.createElement('button');
                  button.style.cssText = 'position:fixed;left:8px;top:8px;width:80px;height:40px;z-index:2147483647';
                  button.textContent = 'Ask for input';
                  button.onclick = () => {
                    button.remove();
                    navigator.requestMIDIAccess({{options}}).then(access => {
                      window.access = access;
                      window.midiResult = 'allowed';
                    }, error => window.midiResult = error.name);
                  };
                  document.body.append(button);
                })();
                """, gesture: false);
            foreach (var type in new[] { "mousePressed", "mouseReleased" })
                await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    JsonSerializer.Serialize(new { type, x = 25, y = 25, button = "left", clickCount = 1 })).WaitAsync(token);
        }

        async Task Evaluate(TabPage page, string expression, bool gesture)
        {
            var result = await page.Core!.CallDevToolsProtocolMethodAsync("Runtime.evaluate",
                JsonSerializer.Serialize(new { expression, userGesture = gesture })).WaitAsync(token);
            Check(!result.Contains("exceptionDetails", StringComparison.Ordinal), result);
        }

        async Task Answer(string label)
        {
            Button? choice = null;
            for (var attempt = 0; attempt < 120; attempt++)
            {
                choice = VisualChildren(window).OfType<Button>().FirstOrDefault(candidate =>
                    candidate.IsVisible && candidate.IsEnabled && AutomationProperties.GetName(candidate) == label);
                if (choice is not null) break;
                await Task.Delay(25, token);
            }
            Check(choice is not null, "Web MIDI shows the consent choice " + label + ".");
            Check(VisualChildren(window).OfType<TextBlock>().Any(label => label.Text == $"Allow {origin} to read MIDI input?"),
                "The consent card identifies the document origin.");
            Invoke(window, label);
        }
    }

    private sealed class SmokeMIDIInput : IWebMIDIInput
    {
        public IReadOnlyList<WebMIDIDevice> Inputs { get; private set; } = [new("fixture", "Test input")];
        public event Action<IReadOnlyList<WebMIDIDevice>?, IReadOnlyList<WebMIDIMessage>?>? Changed;
        internal bool Disposed { get; private set; }
        public Task StartAsync() => Task.CompletedTask;
        public void Dispose() => Disposed = true;
        internal void Emit() => Changed?.Invoke(null, [new("fixture", [0xFE])]);
        internal void SetConnected(bool connected)
        {
            Inputs = connected ? [new("fixture", "Test input")] : [];
            Changed?.Invoke(Inputs, null);
        }
    }
}
