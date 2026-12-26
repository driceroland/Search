using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePeekCards(App app, string origin, CancellationToken token)
    {
        var stage = new Size(345, 251);
        var front = PeekFan.Frame(stage, 0);
        var behind = PeekFan.Frame(stage, 1);
        Check(new Rect(stage).Contains(behind) && front.Left > behind.Left && front.Top < behind.Top &&
            front.Width > behind.Width && front.Right + 28 <= stage.Width,
            "The fan offsets the lower page within the stage and leaves room for controls.");
        Check(PeekFan.Frame(stage, 17) == PeekFan.Frame(stage, PeekFan.MaxDepth) &&
            PeekFan.Frame(stage, 0, expansion: 1) == new Rect(stage), "The fan has bounded depth and expands to the page.");

        var wide = new Size(1300, 620);
        var roomy = PeekMissionLayout.Create([2, 1, 1], wide, .68);
        Check(roomy.Height == wide.Height && roomy.Groups[0].Cards[0].Top == roomy.Groups[0].Cards[1].Top &&
            roomy.Groups[0].Header.Top == roomy.Groups[1].Header.Top, "Mission Control lays cards and opener groups out in rows.");
        var narrow = new Size(320, 220);
        var packed = PeekMissionLayout.Create([9, 1, 1], narrow, .68);
        var rects = packed.Groups.SelectMany(group => group.Cards).ToArray();
        Check(packed.Height > narrow.Height && rects.All(rect => rect.Width >= PeekMissionLayout.MinCardWidth &&
            new Rect(0, 0, narrow.Width, packed.Height).Contains(rect)), "A crowded grid scrolls at a readable width.");
        Check(rects.SelectMany((rect, index) => rects.Skip(index + 1).Select(other => !rect.IntersectsWith(other))).All(clear => clear),
            "Mission Control keeps every card clear of its neighbours.");
        Check(Peek.Route(new Uri("#fragment", UriKind.Relative), new Uri(origin), false, true, true) == PinWay.Stays,
            "A relative target never becomes a Peek or a new tab.");

        var prefs = app.Prefs;
        var before = (prefs.PeekLinks, prefs.PeekModifier, prefs.PeekOverview, prefs.KeepPeeksOpen,
            prefs.InstantMotion, prefs.AltClickSplits);
        prefs.PeekLinks = prefs.PeekOverview = prefs.KeepPeeksOpen = prefs.InstantMotion = true;
        prefs.PeekModifier = LinkPeekKey.Alt;
        prefs.AltClickSplits = false;
        var profile = "PeekCards-" + Guid.NewGuid().ToString("N");
        var first = new Tab { Name = "Regular owner", Url = origin + "/card-owner" };
        var second = new Tab { Name = "Private owner", Url = origin + "/card-private-owner", Private = true };
        var space = new Workspace { Profile = profile, ActiveId = first.Id, Tabs = [first, second] };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space], Width = 520, Height = 410 });
        try
        {
            var opener = window.GetPage(first);
            await WaitFor(opener, "/card-owner", token);
            await Idle(window, token);
            await PutLink(opener, "/card-front");
            await Click(opener, modifier: 1);
            var one = await Front("/card-front");
            one.Tab.Name = "Regular card";
            await one.Execute("window.peekCardMarker = 17");
            window.PeekLink(one, new Uri(origin + "/card-upper"));
            var two = await Front("/card-upper");
            two.Tab.Name = "Upper card";
            await Idle(window, token);
            var visible = Find<Border>("PeekCard")!;
            var back = Find<Border>("PeekBehind")!;
            Check(visible.Clip is RectangleGeometry { RadiusX: > 0 } &&
                back.Clip is RectangleGeometry { RadiusX: > 0 } && !back.IsHitTestVisible && !one.View.IsVisible &&
                one.Core!.IsMuted && two.View.IsVisible, "A fanned page is clipped, quiet and outside the input path.");

            var privateOpener = window.GetPage(second);
            window.Select(second);
            await WaitFor(privateOpener, "/card-private-owner", token);
            window.PeekLink(privateOpener, new Uri(origin + "/card-private"));
            var secret = await Front("/card-private");
            secret.Tab.Name = "Private card";
            Check(secret.Tab.Private && secret.Core!.Profile.IsInPrivateModeEnabled && secret.PreviewImage == null,
                "The private Peek uses an in-private WebView and has no captured preview.");

            window.Activate();
            Press(Button("Show all peeks"));
            await Idle(window, token);
            var mission = Find<Grid>("PeekMissionControl")!;
            Check(mission.ActualWidth >= window.ActualWidth - 1 && mission.ActualHeight >= window.ActualHeight - 1 &&
                mission.ClipToBounds && !mission.HasAnimatedProperties, "Reduced motion shows a clipped, window-wide Mission Control at once.");
            var privateCard = Button("Show peek Private card");
            Check(AutomationProperties.GetItemStatus(privateCard) == "In front" &&
                !VisualChildren(privateCard).OfType<Image>().Any(), "The front status is exposed and private cards show a placeholder.");
            if (window.IsActive) Check(Button("Back to peek").IsKeyboardFocused, "Mission Control takes keyboard focus.");
            Check(window.RunShortcut(Key.W, ModifierKeys.Control) && Find<Grid>("PeekMissionControl") == null &&
                window.FrontPeek == secret && !secret.IsDisposed, "Ctrl+W returns to the Peek without closing it.");

            Press(Button("Show all peeks"));
            await Idle(window, token);
            Press(Button("Close peek Upper card"));
            await Idle(window, token);
            Check(two.IsDisposed && window.PeeksFor(first).SequenceEqual([one]) && window.FrontPeek == secret,
                "Removing a parked card leaves its sibling and the active Peek in place.");
            Press(Button("Show peek Regular card"));
            await Idle(window, token);
            Check(window.FrontPeek == one && window.Active == first && await one.Execute("window.peekCardMarker") == "17",
                "Selecting a parked card focuses its opener and restores the same live document.");
            if (window.IsActive)
            {
                var focused = await one.Execute("document.hasFocus()");
                Check(one.FindView.HasFocusWithin() || focused == "true",
                    $"Picking a card returns focus to its page (HTML focus {focused}, WPF focus {Keyboard.FocusedElement?.GetType().Name}).");
            }

            prefs.PeekOverview = false;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(!VisualChildren(window).OfType<Button>().Any(button => button.IsVisible &&
                AutomationProperties.GetName(button) == "Show all peeks"), "The overview setting gates the Mission Control button.");

            await one.Execute("""
                (() => {
                globalThis.peekTestKey = null;
                addEventListener('keydown', e => {
                    if (e.key === 'Enter' && e.ctrlKey) {
                        peekTestKey = e.defaultPrevented;
                        if (document.activeElement?.id === 'peekTestEditor') document.activeElement.blur();
                    }
                });
                const editor = document.createElement('textarea');
                editor.id = 'peekTestEditor';
                document.body.append(editor);
                editor.focus();
                })();
                """);
            async Task PageEnter(int modifiers)
            {
                foreach (var type in new[] { "rawKeyDown", "keyUp" })
                    await one.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchKeyEvent", $$"""
                        {"type":"{{type}}","modifiers":{{modifiers}},"key":"Enter","code":"Enter","windowsVirtualKeyCode":13}
                        """).WaitAsync(token);
                await Idle(window, token);
            }
            await PageEnter(2);
            Check(one.IsPeek && await one.Execute("peekTestKey") == "false",
                "Ctrl+Enter reaches a Peek's text area, even when its handler moves focus.");
            await one.Execute("""
                (() => {
                peekTestKey = null;
                const host = document.createElement('div');
                document.body.append(host);
                const root = host.attachShadow({mode:'open'});
                const editor = document.createElement('div');
                editor.contentEditable = 'true';
                root.append(editor);
                editor.focus();
                })();
                """);
            await PageEnter(3);
            Check(one.IsPeek && await one.Execute("peekTestKey") == "false",
                "Ctrl+Alt+Enter reaches the editable element inside a Peek's shadow root.");
            await one.Execute("document.activeElement.shadowRoot.activeElement.blur(); peekTestKey = null");
            await PageEnter(2);
            Check(await one.Execute("peekTestKey") == "true", "The page shortcut takes Ctrl+Enter outside an editor.");
            if (one.IsPeek && !one.View.IsKeyboardFocusWithin) window.RunShortcut(Key.Enter, ModifierKeys.Control);
            Check(!one.IsPeek && window.GetPage(one.Tab) == one &&
                await one.Execute("window.peekCardMarker") == "17", "Ctrl+Enter keeps a Peek with its original WebView.");
            window.Select(first);
            window.PeekLink(opener, new Uri(origin + "/loading"));
            var slow = window.FrontPeek!;
            for (var attempt = 0; attempt < 120 && Find<Grid>("PeekSkeleton") == null; attempt++)
                await Task.Delay(20, token);
            Check(Find<Grid>("PeekSkeleton") is { HasAnimatedProperties: false, IsHitTestVisible: false },
                "A slow Peek draws a noninteractive skeleton without motion.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(slow.IsDisposed && Find<Grid>("PeekSkeleton") == null, "Closing a loading Peek removes the skeleton.");
            prefs.PeekLinks = false;
            window.RefreshPreferences();
            await PutLink(opener, "/card-normal");
            await Click(opener, modifier: 1);
            await WaitFor(opener, "/card-normal", token);
            Check(window.FrontPeek == null, "Turning Peek at links off restores the modified link's normal navigation.");
            Check(window.Capture().Spaces.SelectMany(item => item.Tabs).All(tab =>
                tab.Id != secret.Tab.Id && tab.Id != two.Tab.Id), "Peek cards stay out of captured sessions.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
            (prefs.PeekLinks, prefs.PeekModifier, prefs.PeekOverview, prefs.KeepPeeksOpen,
                prefs.InstantMotion, prefs.AltClickSplits) = before;
            app.PreferencesChanged();
        }

        T? Find<T>(string id) where T : FrameworkElement => VisualChildren(window).OfType<T>().FirstOrDefault(element =>
            element.IsVisible && AutomationProperties.GetAutomationId(element) == id);
        Button Button(string name) => VisualChildren(window).OfType<Button>().Single(button =>
            button.IsVisible && AutomationProperties.GetName(button) == name);
        static void Press(Button button) => button.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Button.ClickEvent, button));

        async Task<TabPage> Front(string path)
        {
            for (var attempt = 0; attempt < 120 && window.FrontPeek?.Tab.Url != origin + path; attempt++)
                await Task.Delay(25, token);
            var page = window.FrontPeek ?? throw new InvalidOperationException(
                $"Missing Peek {path}. Active page {window.Active?.Url}; opener {window.GetPage(first).Source}.");
            await WaitFor(page, path, token);
            return page;
        }

        static Task<string?> PutLink(TabPage page, string path) => page.Execute($$"""
            (() => {
              const link = document.createElement('a');
              link.href = '{{path}}';
              link.textContent = 'Local Peek fixture';
              link.style.cssText = 'display:block;position:fixed;inset:0;z-index:2000';
              document.body.replaceChildren(link);
            })()
            """);

        async Task Click(TabPage page, int modifier)
        {
            foreach (var action in new[] { "mousePressed", "mouseReleased" })
                await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    $$"""{"type":"{{action}}","x":24,"y":24,"button":"left","clickCount":1,"modifiers":{{modifier}}}""")
                    .WaitAsync(token);
        }
    }
}
