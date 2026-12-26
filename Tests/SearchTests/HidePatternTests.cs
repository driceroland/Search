using System.Text.Json;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseHideElements(App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback) throw new InvalidOperationException("Hide Elements tests require local pages.");
        var prefs = app.Prefs;
        var saved = (prefs.HidingShapes, prefs.PrivateTabsInSeparateWindow);
        prefs.PrivateTabsInSeparateWindow = false;
        prefs.HidingShapes = false;
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 730 });
        var host = Curtain.Host(new Uri(origin))!;
        try
        {
            var tab = window.OpenTab(origin + "/hide-pattern");
            var page = window.GetPage(tab);
            await WaitFor(page, "/hide-pattern", token);
            foreach (var (tag, classes, expected) in new[]
            {
                ("DIV", "card tile sponsored", "div.card.tile.sponsored"),
                ("LI", "  product   product--promo  ", "li.product.product--promo"),
                ("DIV", "card css-1x2y3z sc-abc item123456 promo", "div.card.promo"),
                ("DIV", "css-abc", ""),
                ("A", "one two three four five six seven", "a.one.two.three.four.five.six")
            })
            {
                var element = JsonSerializer.Serialize(new { tagName = tag, className = classes });
                Check(await page.Execute("(()=>{\n" + Veiling.Pattern + "\nreturn pattern(" + element + ");})()")
                    == JsonSerializer.Serialize(expected), "Stable classes in " + classes);
            }
            await ExerciseVeilingTabSwitch(window, page, origin, token);
            await ExerciseShaping(app, window, page, host, token);
            await ExerciseDynamicHiding(app, window, page, host, token);
            await ExercisePrivateVeil(app, window, origin, token);
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.Curtain.Restore(host);
            await app.Reveil(host);
            (prefs.HidingShapes, prefs.PrivateTabsInSeparateWindow) = saved;
        }
    }

    private static async Task ExerciseShaping(App app, BrowserWindow window, TabPage page, string host, CancellationToken token)
    {
        const string fixture = """
            document.body.innerHTML='<style>#box{position:fixed;left:40px;top:40px;width:160px;height:80px}</style><div id=box>Box</div>'
            """;
        const string changed = """
            (() => {
              const el = document.getElementById('box'), r = el.getBoundingClientRect();
              return !el.style.translate && !el.style.width && r.x === 100 && r.y === 70 && r.width === 200 && r.height === 100;
            })()
            """;
        await page.Execute(fixture);
        await page.PickElement();
        await VeilMouse(page, 80, 60, 110, 75);
        await WaitForDocumentCheck(page, "getComputedStyle(document.getElementById('box')).display === 'none'",
            "Without opt-in a drag still hides the element.", token);
        Check(window.RunShortcut(Key.Z, ModifierKeys.Control), "Ctrl+Z is handled by the picker.");
        await WaitForDocumentCheck(page, "document.getElementById('box').offsetWidth === 160",
            "Ctrl+Z immediately restores the hidden element.", token);
        page.CancelPicker();
        app.Prefs.HidingShapes = true;
        await page.PickElement();
        await VeilMouse(page, 80, 60, 140, 90);
        await WaitForDocumentCheck(page, """
            (()=>{const el=document.getElementById('box'), r=el.getBoundingClientRect();
            return !el.style.translate && r.left === 100 && r.top === 70 && r.width === 160;})()
            """, "A drag moves the item, leaving its layout width unchanged.", token);
        await VeilMouse(page, 258, 148, 298, 168);
        await WaitForDocumentCheck(page, changed, "Dragging the bottom-right corner resizes the moved item.", token);
        var saved = app.Curtain.Veils(host).Single();
        Check(saved.Shape == new VeilShape(200, 100, 60, 30) && saved.Label.StartsWith("Moved and resized"),
            "Both changes are kept together.");
        await page.Execute("location.href='/hide-resized'");
        await WaitFor(page, "/hide-resized", token);
        await page.Execute(fixture);
        await WaitForDocumentCheck(page, changed, "Both changes survive a new document.", token);
        await page.PickElement();
        Check(window.RunShortcut(Key.Z, ModifierKeys.Control), "Ctrl+Z restores the last reshaped element.");
        await WaitForDocumentCheck(page, """
            (()=>{const r=document.getElementById('box').getBoundingClientRect();
            return r.x === 40 && r.y === 40 && r.width === 160 && r.height === 80;})()
            """, "The stylesheet installed at document start responds to undo.", token);
        await VeilMouse(page, 100, 90);
        await WaitForDocumentCheck(page, "document.getElementById('box').offsetWidth === 0",
            "With shaping enabled a click still hides.", token);
        page.UndoPicking();
        page.CancelPicker();
        app.Prefs.HidingShapes = false;
    }

    private static async Task ExerciseDynamicHiding(App app, BrowserWindow window, TabPage page, string host, CancellationToken token)
    {
        await page.Execute("""
            document.body.innerHTML = '<style>body{margin:0}.card{width:160px;height:55px}</style>' +
              '<div class="card tile sponsored">Offers</div><div class="card tile sponsored">Ads</div>' +
              '<div class="card tile">Books for sale</div><div class="card tile">Shopping cart</div>';
            """);
        await page.PickElement();
        await VeilMouse(page, 50, 25, alt: true);
        await WaitForDocumentCheck(page, """
            [...document.querySelectorAll('.card')].map(e=>e.offsetWidth).join(',') === '0,0,160,160'
            """, "Alt-click hides only all like the sponsored card.", token);
        await VeilMouse(page, 60, 25);
        await WaitForDocumentCheck(page, "document.querySelectorAll('.card')[2].offsetWidth === 0",
            "The guarded product card is hidden.", token);
        await page.Execute("document.body.appendChild(document.querySelectorAll('.card')[2])");
        await WaitForDocumentCheck(page, """
            [...document.querySelectorAll('.card')].map(e=>e.offsetWidth).join(',') === '0,0,160,0'
            """, "A guarded rule follows the exact product, leaving the cart visible.", token);
        Check(app.Curtain.Veils(host).Count == 2, "Two different picks were kept.");
        window.ExecuteCommand("hidden");
        await Idle(window, token);
        Check(!page.Picking, "The review panel closes the picker.");
        Invoke(window, "Restore " + app.Curtain.Veils(host)[1].Label);
        await Idle(window, token);
        await WaitForDocumentCheck(page, "document.querySelectorAll('.card')[3].offsetWidth === 160",
            "Restoring from the panel brings the product back.", token);
        Check(app.Curtain.Veils(host).Count == 1, "The restored row leaves the list at once.");
        Invoke(window, "Restore all hidden elements");
        await Idle(window, token);
        await WaitForDocumentCheck(page, "[...document.querySelectorAll('.card')].every(e=>e.offsetWidth===160)",
            "Restore all clears the remaining pattern.", token);
        Check(app.Curtain.Veils(host).Count == 0, "The empty site has no more records.");
    }

    private static async Task VeilMouse(TabPage page, int x, int y, int? toX = null, int? toY = null, bool alt = false)
    {
        async Task Mouse(string type, int px, int py, int buttons)
        {
            var options = JsonSerializer.Serialize(new { type, x = px, y = py, button = "left", buttons,
                clickCount = type == "mouseMoved" ? 0 : 1, modifiers = alt ? 1 : 0 });
            await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent", options);
        }
        await Mouse("mouseMoved", x, y, 0);
        await Mouse("mousePressed", x, y, 1);
        // Stop the intermediate move halfway. WebView2 may deliver the final
        // position only on release, especially when another window has focus.
        if (toX != null || toY != null) await Mouse("mouseMoved", (x + (toX ?? x)) / 2, (y + (toY ?? y)) / 2, 1);
        await Mouse("mouseReleased", toX ?? x, toY ?? y, 0);
    }
}
