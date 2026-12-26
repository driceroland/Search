using System.Text.Json;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePageInput(BrowserWindow window, string origin, CancellationToken token)
    {
        var previous = window.Active;
        var prefs = window.Prefs;
        var saved = (prefs.SingleKeyNavigation, prefs.TabHighlightsLinks, prefs.BackspaceGoesBack, prefs.AutoScroll, prefs.WheelGlides);
        prefs.SingleKeyNavigation = true;
        prefs.BackspaceGoesBack = true;
        prefs.TabHighlightsLinks = prefs.AutoScroll = prefs.WheelGlides = false;
        var tab = window.OpenTab(origin + "/keyboard-fixture");
        var page = window.GetPage(tab);
        try
        {
            await WaitFor(page, "/keyboard-fixture", token);
            var core = page.Core!;

            async Task Expect(string expression, string description)
            {
                for (var n = 0; n < 60; n++)
                {
                    if (await page.Execute(expression) == "true") return;
                    await Task.Delay(20, token);
                }
                var detail = await page.Execute("[document.activeElement?.id,document.documentElement.style.cursor,scrollY,window.steps]");
                throw new InvalidOperationException(description + " " + detail);
            }

            async Task KeyPress(string key, string code, int keyCode, int modifiers = 0)
            {
                foreach (var type in new[] { "rawKeyDown", "keyUp" })
                {
                    var input = new { type, key, code, windowsVirtualKeyCode = keyCode, modifiers };
                    await core.CallDevToolsProtocolMethodAsync("Input.dispatchKeyEvent", JsonSerializer.Serialize(input)).WaitAsync(token);
                }
            }

            async Task Mouse(string type, int y = 110)
            {
                var move = type == "mouseMoved";
                var input = new { type, x = 70, y, button = move ? "none" : "middle", clickCount = move ? 0 : 1 };
                await core.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent", JsonSerializer.Serialize(input)).WaitAsync(token);
            }

            await page.Execute("""
                document.body.innerHTML = '<input id="before"><a id="link" href="#next">Link</a><button id="after">OK</button>';
                document.body.style.cssText = 'height:5000px;margin:0';
                document.getElementById('before').focus();
                // WebView2 delivers preference messages asynchronously, independently of WPF idle.
                chrome.webview.addEventListener('message', event => {
                  if (event.data?.type === 'searchInputSettings') window.inputSettings = event.data;
                });
                """);
            await KeyPress("Tab", "Tab", 9);
            await Expect("document.activeElement.id === 'after' && !document.getElementById('link').hasAttribute('tabindex')",
                "Tab skips links by default and restores the author's tab order.");
            prefs.TabHighlightsLinks = true;
            page.ApplyPreferences();
            await Expect("window.inputSettings?.tabLinks === true && window.inputSettings.autoScroll === false",
                "The page receives the Tab navigation setting before the next key press.");
            await KeyPress("Tab", "Tab", 9, modifiers: 8);
            await Expect("document.activeElement.id === 'link'", "An open page immediately includes links in reverse Tab order.");
            await KeyPress("d", "KeyD", 68);
            await page.Execute("""
                document.activeElement.blur();
                addEventListener('keydown', e => { if (e.key === 'd') { e.preventDefault(); window.claimed = true; } });
                """);
            await KeyPress("d", "KeyD", 68);
            await Expect("window.claimed === true", "The page receives a late-registered key handler.");
            await Idle(window, token);
            Check(window.Active == tab, "A focused link and a page that claims D both keep their tab open.");

            // Exercise the same generated relay independently of the desktop's foreground window.
            var result = await page.Execute($$"""
                (() => {
                  const input = {keys:new Set(['j','k','d','v','/','space']),revision:1};
                  const sent = [], body = {hasAttribute:()=>false,getAttribute:()=>null};
                  const document = {body,documentElement:{matches:()=>false},activeElement:body};
                  let handler, work;
                  const listen = (_, fn) => handler = fn;
                  const postCommand = data => sent.push(data.key);
                  const setTimeout = fn => work = fn;
                  {{TabPage.NavigationKeys}}
                  function fire(key, flags, claim) {
                    const e = {isTrusted:true,key,composedPath:()=>[body],getModifierState:()=>false,
                        preventDefault() { this.defaultPrevented = true; }, ...flags};
                    work = null;
                    handler(e);
                    if (claim) e.preventDefault();
                    work?.();
                  }
                  for (const key of ['j','k','d','v','/',' ']) fire(key);
                  for (const flag of ['ctrlKey','metaKey','shiftKey','altKey','repeat','isComposing'])
                    fire('d', {[flag]:true});
                  fire('d', {isTrusted:false}); fire('d', {}, true); fire('d', {getModifierState:()=>true});
                  document.activeElement = {}; fire('d');
                  return sent;
                })()
                """);
            Check(JsonSerializer.Deserialize<string[]>(result ?? "[]")!.SequenceEqual(["j", "k", "d", "v", "/", "space"]),
                "Single-key navigation ignores repeats, composition, synthetic input, page shortcuts, focus and modifiers.");

            var historyResult = await page.Execute($$"""
                (() => {
                  const input = {backspace:false,revision:1}, sent = [], document = {designMode:'off'};
                  let handler, work;
                  const listen = (_, fn) => handler = fn;
                  const postCommand = data => sent.push(data.key);
                  const setTimeout = fn => work = fn;
                  {{TabPage.HistoryKeys}}
                  function press(flags={}, path=[], after=()=>{}) {
                    work = undefined;
                    const e = {key:'Backspace',isTrusted:true,composedPath:()=>path,...flags};
                    handler(e); after(e); work?.();
                  }
                  press(); input.backspace = true;
                  press(); press({shiftKey:true});
                  for (const tagName of ['INPUT','TEXTAREA','SELECT']) press({},[{}, {tagName}]);
                  press({},[{isContentEditable:true}]); press({},[{getAttribute:()=>'textbox'}]);
                  press({isTrusted:false}); press({repeat:true}); press({isComposing:true});
                  press({ctrlKey:true}); press({altKey:true}); press({metaKey:true});
                  press({},[],e=>e.defaultPrevented=true); press({},[],()=>input.revision++);
                  document.designMode = 'on'; press();
                  return sent;
                })()
                """);
            Check(JsonSerializer.Deserialize<string[]>(historyResult ?? "[]")!.SequenceEqual(["back", "forward"]),
                "Only unclaimed Backspace and Shift+Backspace outside editors dispatch history commands.");

            await Mouse("mousePressed");
            await Mouse("mouseReleased");
            Check(await page.Execute("document.documentElement.style.cursor !== 'all-scroll'") == "true",
                "A fresh page starts with middle-button scrolling off.");
            prefs.AutoScroll = true;
            page.ApplyPreferences();
            await Expect("window.inputSettings?.autoScroll === true",
                "The page receives the autoscroll setting before the next middle click.");
            await Mouse("mousePressed");
            await Mouse("mouseReleased");
            await Expect("document.documentElement.style.cursor === 'all-scroll'", "A middle click sets the autoscroll mark.");
            await Mouse("mouseMoved", 200);
            await Expect("window.scrollY > 0", "Movement below the middle-button mark scrolls the active page.");
            await KeyPress("Escape", "Escape", 27);
            await Expect("document.documentElement.style.cursor !== 'all-scroll'", "Escape stops middle-button scrolling.");

            Check(!page.StartWheelGlide(-120, 1, new Point(70, 110), ModifierKeys.None, false, false),
                "A disabled wheel setting leaves the native input untouched.");
            prefs.WheelGlides = true;
            page.ApplyPreferences();
            await Idle(window, token);
            await page.Execute("""
                scrollTo(0,0);
                window.steps = [];
                addEventListener('wheel', e => { steps.push(e.deltaY); e.preventDefault(); }, {passive:false});
                """);
            Check(page.StartWheelGlide(-120, 1, new Point(70, 110), ModifierKeys.None, false, false),
                "A plain mouse notch starts the spring.");
            await Expect("steps.length > 2 && steps.reduce((sum, step) => sum + step, 0) === 40 && scrollY === 0",
                "A page may cancel every pixel wheel event and keep its scroll position.");

            using var historyTimeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            historyTimeout.CancelAfter(TimeSpan.FromSeconds(15));
            page.Navigate(new Uri(origin + "/keyboard-history"));
            await WaitFor(page, "/keyboard-history", historyTimeout.Token);
            window.Activate();
            page.FocusPage();
            await Idle(window, token);
            Check(core.CanGoBack, "The live WebView2 tab has an earlier history entry.");

            async Task SetBackspace(bool enabled)
            {
                await page.Execute("""
                    window.backspaceSetting = undefined;
                    chrome.webview.addEventListener('message', function receive(event) {
                      if (event.data?.type !== 'searchInputSettings') return;
                      window.backspaceSetting = event.data.backspace;
                      chrome.webview.removeEventListener('message', receive);
                    });
                    """);
                prefs.BackspaceGoesBack = enabled;
                page.ApplyPreferences();
                await Expect($"window.backspaceSetting === {enabled.ToString().ToLowerInvariant()}",
                    "The open page receives the changed Backspace preference.");
            }

            await SetBackspace(false);
            await KeyPress("Backspace", "Backspace", 8);
            await Idle(window, token);
            Check(core.Source.EndsWith("/keyboard-history", StringComparison.Ordinal), "Backspace stays put while disabled.");
            await SetBackspace(true);
            await KeyPress("Backspace", "Backspace", 8);
            await WaitFor(page, "/keyboard-fixture", historyTimeout.Token);
            await KeyPress("Backspace", "Backspace", 8, modifiers: 8);
            await WaitFor(page, "/keyboard-history", historyTimeout.Token);

            await page.Execute("""
                document.body.insertAdjacentHTML('beforeend', '<input id="field" value="abc"><div id="editor" contenteditable>xyz</div>');
                field.focus(); field.setSelectionRange(3, 3);
                """);
            await KeyPress("Backspace", "Backspace", 8);
            await Expect("location.pathname === '/keyboard-history' && field.value === 'ab'", "Backspace edits a focused input.");
            await page.Execute("editor.focus(); getSelection().collapse(editor.firstChild, 3);");
            await KeyPress("Backspace", "Backspace", 8);
            await Expect("location.pathname === '/keyboard-history' && editor.textContent === 'xy'", "Backspace edits contenteditable.");
        }
        finally
        {
            (prefs.SingleKeyNavigation, prefs.TabHighlightsLinks, prefs.BackspaceGoesBack, prefs.AutoScroll, prefs.WheelGlides) = saved;
            if (window.Active == tab) window.ExecuteCommand("closeTab");
            if (previous != null) window.Select(previous);
        }
    }
}
