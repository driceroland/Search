using System.Windows.Controls.Primitives;
using System.Windows.Documents;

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
        var viewer = new ScrollViewer
        {
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            Content = new Border { Height = 1400 }
        };
        var nativeWindow = new Window
        {
            Owner = window, ShowInTaskbar = false, ShowActivated = false,
            Width = 220, Height = 240, Content = new AdornerDecorator { Child = viewer }
        };
        const string fadeOn = "getComputedStyle(document.documentElement).scrollbarWidth === 'none'";
        try
        {
            await SetFade(false);
            nativeWindow.Show();
            await WaitNative(() => viewer.ScrollableHeight > 0, "The native fixture should be scrollable.");
            Check(viewer.ComputedVerticalScrollBarVisibility == Visibility.Visible && NativeOverlay() is null,
                "The default preference leaves the native WPF scrollbar visible.");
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
            await WaitNative(() => NativeOverlay() is not null &&
                viewer.VerticalScrollBarVisibility == ScrollBarVisibility.Hidden &&
                viewer.HorizontalScrollBarVisibility == ScrollBarVisibility.Disabled,
                "The existing WPF viewer should gain an overlay and respect the disabled horizontal axis.");
            viewer.ScrollToVerticalOffset(145);
            await WaitNative(() => viewer.VerticalOffset == 145 && NativeThumb()?.Opacity == 1,
                "Scrolling the WPF viewer should show its overlay thumb.");
            await WaitNative(() => NativeThumb()?.Opacity == 0, "The WPF scrollbar should fade after scrolling stops.");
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
            viewer.ScrollToVerticalOffset(155);
            await WaitNative(() => NativeThumb()?.Opacity == 1, "The thumb still appears with reduced motion.");
            await WaitNative(() => NativeThumb() is { Opacity: 0, HasAnimatedProperties: false },
                "Reduced motion removes the thumb directly after the idle delay.");
            viewer.ScrollToVerticalOffset(145);
            await WaitNative(() => viewer.VerticalOffset == 145, "The reduced-motion viewer still scrolls.");
            await page.Execute("window.scrollTo(0, 42); window.scrollbarOffset = scrollY");

            await SetFade(false);
            await WaitNative(() => NativeOverlay() is null &&
                viewer.ComputedVerticalScrollBarVisibility == Visibility.Visible,
                "Live disable should restore the WPF template scrollbar.");
            Check(viewer.VerticalOffset == 145, "Restoring the WPF scrollbar keeps its offset.");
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
            nativeWindow.Close();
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

        ScrollbarAdorner? NativeOverlay() =>
            AdornerLayer.GetAdornerLayer(viewer)?.GetAdorners(viewer)?.OfType<ScrollbarAdorner>().SingleOrDefault();

        ScrollBar? NativeThumb() => NativeOverlay() is { } overlay
            ? VisualChildren(overlay).OfType<ScrollBar>().Single(bar => bar.Orientation == Orientation.Vertical)
            : null;

        async Task WaitNative(Func<bool> ready, string failure)
        {
            for (var attempt = 0; attempt < 80; attempt++)
            {
                if (ready()) return;
                await Task.Delay(35, token);
            }
            throw new InvalidOperationException(failure);
        }
    }
}
