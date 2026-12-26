namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePopupGestures(App app, string origin, CancellationToken token)
    {
        var window = app.OpenWindow(new WindowSession());
        try
        {
            var first = window.OpenTab(origin + "/first-gesture");
            var page = window.GetPage(first);
            await WaitFor(page, "/first-gesture", token);
            var second = window.OpenTab(origin + "/second-gesture");
            var other = window.GetPage(second);
            await WaitFor(other, "/second-gesture", token);
            window.Select(first);
            await Idle(window, token);
            var result = await page.Execute($$"""
                (() => {
                  const listeners = {}, sent = [];
                  function addEventListener(type, cb) { listeners[type] = cb; }
                  function postGesture(value) { sent.push(value); }
                  {{PopupGestureRelay.Script}}
                  const link = {tagName:'A',href:'https://other.example/x'};
                  function fire(type, data) {
                    listeners[type]({type, isTrusted:true, ...data});
                  }
                  fire('mousedown', {button:0, composedPath:()=>[{},link]});
                  fire('mousedown', {button:0, composedPath:()=>[{}]});
                  fire('keydown', {key:'Enter', composedPath:()=>[link]});
                  fire('keydown', {key:'Enter', repeat:true});
                  fire('click', {detail:0});
                  fire('keyup', {key:'Enter'});
                  fire('contextmenu', {composedPath:()=>[link]});
                  link.href += 'x'.repeat(2000);
                  fire('contextmenu', {composedPath:()=>[link]});
                  for (const key of ['Control','Shift','Escape']) fire('keydown', {key});
                  for (const type of ['click','mousedown','keydown','contextmenu']) fire(type, {isTrusted:false});
                  fire('keydown', {key:'Enter',ctrlKey:true});
                  fire('keyup', {key:'Enter'});
                  fire('keydown', {key:'Enter',ctrlKey:true,shiftKey:true});
                  fire('keyup', {key:'Enter'});
                  fire('mousedown', {button:1,shiftKey:true});
                  fire('click', {detail:0});
                  return sent;
                })()
                """);
            var sent = System.Text.Json.JsonSerializer.Deserialize<string[]>(result ?? "[]")!;
            Check(sent.SequenceEqual(["input+mouse\nhttps://other.example/x", "input+mouse", "input\nhttps://other.example/x",
                "menu+mouse\nhttps://other.example/x", "menu+mouse", "input+cmd", "input+cmd+shift", "middle+shift+mouse", "click"]),
                "The translated relay preserves modifier, link and menu handling and ignores synthetic and repeated keys.");
            await page.Execute("""
                (() => {
                  const link = document.createElement('a');
                  link.href = '/one-click';
                  link.style.cssText = 'position:fixed;inset:0;z-index:9999;background:white';
                  link.addEventListener('click', e => { if(e.isTrusted) window.open('/one-click', '_blank'); });
                  document.body.replaceChildren(link);
                  link.dispatchEvent(new MouseEvent('mousedown', {bubbles:true,ctrlKey:true}));
                })()
                """);
            await Idle(window, token);
            Check(!page.Gesture.Recent(PopupGesture.Now), "Synthetic presses cannot activate a tab.");
            var count = window.CurrentTabs.Count();
            foreach (var action in new[] { "mousePressed", "mouseReleased" })
                await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    $$"""{"type":"{{action}}","x":22,"y":22,"button":"left","modifiers":2,"clickCount":1}""").WaitAsync(token);
            for (var n = 0; n < 80 && !window.CurrentTabs.Any(t => t.Url == origin + "/one-click"); n++)
                await Task.Delay(25, token);
            await Idle(window, token);
            Check(page.Gesture.Spent(PopupGesture.Now) && page.Gesture.Behind && !other.Gesture.Recent(PopupGesture.Now),
                "Only the view receiving a real Ctrl-click consumes a permission.");
            Check(window.CurrentTabs.Count() == count + 1 && first == window.Active && first.Popups.Requests.Count == 0,
                "A Ctrl-click and the site's own window.open create one background tab without a blocked duplicate.");
            var opened = window.CurrentTabs.Single(t => t.Url == origin + "/one-click");
            var background = window.GetPage(opened);
            await background.StartAsync().WaitAsync(TimeSpan.FromSeconds(5), token);
            for (var n = 0; n < 100 && background.Source?.AbsolutePath != "/one-click"; n++) await Task.Delay(25, token);
            Check(background.Source?.AbsolutePath == "/one-click",
                "The background WebView committed the link while the opener remained in front. Source " + background.Source);
            await WaitFor(background, "/one-click", token);
            page.Core!.Navigate(origin + "/after-gesture");
            await WaitFor(page, "/after-gesture", token);
            Check(!page.Gesture.Recent(PopupGesture.Now), "Navigation revokes the interaction.");
        }
        finally { window.CloseRequested(); }
    }
}
