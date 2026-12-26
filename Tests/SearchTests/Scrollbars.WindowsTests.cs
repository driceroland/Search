namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseScrollbars(App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback)
            throw new InvalidOperationException("Scrollbar tests require a loopback test profile.");

        var saved = app.Prefs.ScrollbarsFade;
        var motion = app.Prefs.InstantMotion;
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 730 });
        const string fadeOn = "getComputedStyle(document.documentElement).scrollbarWidth === 'none'";
        try
        {
            await SetFade(false);
            var page = window.GetPage(window.OpenTab(origin + "/scrollbars"));
            await WaitFor(page, "/scrollbars", token);
            await page.Execute("""
                document.head.insertAdjacentHTML('beforeend', `<style>
                    html::-webkit-scrollbar, #scroller::-webkit-scrollbar { width: 18px; height: 18px; }
                    body { margin: 0; min-height: 2600px; }
                    #scroller { width: 230px; height: 115px; overflow: auto; margin: 90px; }
                    #scroller > div { width: 720px; height: 800px; }
                </style>`);
                document.body.innerHTML = '<div id="scroller"><div></div></div>' +
                    '<iframe srcdoc="<body style=\'height:1200px\'>Frame</body>"></iframe>';
                window.scrollbarSentinel = {};
                window.normalScrollbarPolicy = getComputedStyle(document.documentElement).scrollbarWidth;
                window.normalGutter = innerWidth - document.documentElement.clientWidth;
                """);
            await WaitForDocumentCheck(page, "Boolean(document.querySelector('iframe').contentDocument?.body)",
                "The loopback child document should be ready.", token);
            Check(await page.Execute("""
                normalScrollbarPolicy !== 'none' && normalGutter > 0 &&
                !document.querySelector('[data-search-scrollbars]')
                """) == "true", "The default preference leaves the WebView2 scrollbar and its gutter intact.");

            await SetFade(true);
            await WaitForDocumentCheck(page, fadeOn + """
                 && innerWidth === document.documentElement.clientWidth &&
                getComputedStyle(document.querySelector('iframe').contentDocument.documentElement).scrollbarWidth === 'none'
                """, "Live enable should overlay the already-open document and its loaded iframe.", token);
            Check(await page.Execute("Boolean(window.scrollbarSentinel)") == "true", "Enabling the setting keeps the current document.");
            var core = page.Core ?? throw new InvalidOperationException("WebView2 is unavailable.");
            await core.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                """{"type":"mouseWheel","x":35,"y":35,"deltaX":0,"deltaY":275}""").WaitAsync(token);
            await WaitForDocumentCheck(page, """
                scrollY > 0 && Boolean(document.querySelector('[data-search-scrollbars]')?.shadowRoot
                    .querySelector('[data-axis=vertical][style*="height"]'))
                """, "A real WebView2 wheel scroll should move the page and show a vertical thumb.", token);
            await WaitForDocumentCheck(page, """
                document.querySelector('[data-search-scrollbars]').shadowRoot.childElementCount === 0
                """, "The WebView2 thumb should fade away after scrolling stops.", token);

            await page.Execute("window.scrollTo(0, 0); document.getElementById('scroller').scrollTo(105, 235)");
            await WaitForDocumentCheck(page, """
                (() => {
                    const scroller = document.getElementById('scroller');
                    const shadow = document.querySelector('[data-search-scrollbars]').shadowRoot;
                    const scrollerTop = scroller.getBoundingClientRect().top;
                    return scroller.scrollTop === 235 && scroller.scrollLeft === 105 &&
                        [...shadow.children].filter(bar => bar.clientWidth > 0 &&
                            bar.getBoundingClientRect().top >= scrollerTop).length === 2;
                })()
                """, "A nested WebView2 scroller should show horizontal and vertical overlay thumbs.", token);
            app.Prefs.InstantMotion = true;
            await SetFade(true);
            Check(await page.Execute("""
                [window,frames[0]].every(w => w[Symbol.for('Search.fadeScrollbars')]?.instant)
                """) == "true", "Reduce animations changes both live documents without a reload.");
            await page.Execute("window.scrollTo(0, 42); window.scrollbarOffset = scrollY");

            await SetFade(false);
            await WaitForDocumentCheck(page, """
                Boolean(window.scrollbarSentinel) && scrollY === window.scrollbarOffset &&
                getComputedStyle(document.documentElement).scrollbarWidth === window.normalScrollbarPolicy &&
                innerWidth - document.documentElement.clientWidth === window.normalGutter &&
                !document.querySelector('[data-search-scrollbars]') &&
                getComputedStyle(document.querySelector('iframe').contentDocument.documentElement).scrollbarWidth !== 'none'
                """, "Live disable should restore the current WebView2 document and iframe without resetting the page.", token);

            await SetFade(true);
            page.Navigate(new Uri(origin + "/scrollbars-next"));
            await WaitFor(page, "/scrollbars-next", token);
            Check(await page.Execute(fadeOn) == "true", "The enabled preference applies to the next document.");
            await SetFade(false);
            page.Navigate(new Uri(origin + "/scrollbars-default"));
            await WaitFor(page, "/scrollbars-default", token);
            Check(await page.Execute(fadeOn) == "false", "A document opened with fading off uses its default scrollbar.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.Prefs.ScrollbarsFade = saved;
            app.Prefs.InstantMotion = motion;
            await app.ApplyScrollbarPreference();
        }

        Task SetFade(bool fade)
        {
            app.Prefs.ScrollbarsFade = fade;
            return app.ApplyScrollbarPreference().WaitAsync(token);
        }
    }
}
