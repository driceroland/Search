using System.Text;
using System.Text.Json;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    // Tests/SearchTests/ReaderGuessTests.swift and ReaderTwinTests.swift run
    // against local documents in this window's real WebView2 profile.
    private static async Task ExerciseReader(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Reader fixtures use the disposable local server.");
        var prefs = app.Prefs;
        var before = (prefs.ReaderFollowsLook, prefs.ReadsTwins, prefs.ReaderLook, prefs.ReaderFontSize, prefs.PreviewMarkdown);
        var appearance = (prefs.Look, prefs.DarkenPages, prefs.FindCenters);
        prefs.ReaderFollowsLook = true;
        prefs.ReadsTwins = prefs.PreviewMarkdown = false;
        prefs.ReaderLook = Look.Light;
        prefs.ReaderFontSize = 18;
        var window = app.OpenWindow(new WindowSession { Width = 1120, Height = 740 }, show: false);
        window.ShowActivated = false;
        window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        var tab = window.OpenTab(origin + "/reader-initial");
        var page = window.GetPage(tab);
        var requests = new List<string>();
        var text = string.Concat(Enumerable.Repeat("Words to read here. ", 18));
        var prose = string.Concat(Enumerable.Repeat($"<p>{text}<a href='/reader-source'>Source</a></p>", 6));
        var thread = string.Concat(Enumerable.Repeat($"<p>Not the story. {text}</p>", 16));
        var ordinary = "<h1>The headline</h1><article>" + prose + "</article>";
        var elsewhere = new UriBuilder(origin) { Host = "localhost", Path = "/reader-foreign.md" }.Uri.AbsoluteUri;
        var slow = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        CoreWebView2Deferral? hold = null;
        static string Named(string path) => $"<link rel='alternate' type='text/markdown' href='{path}'>";
        void Respond(object? sender, CoreWebView2WebResourceRequestedEventArgs args)
        {
            var url = new Uri(args.Request.Uri);
            var path = url.AbsolutePath;
            if (!path.StartsWith("/reader-", StringComparison.Ordinal)) return;
            requests.Add(path);
            var code = 200;
            var extra = "";
            var type = "text/html";
            string Type(string mime, string body) { type = mime; return body; }
            string Html(string head = "", string? content = null) =>
                "<!doctype html><meta charset='utf-8'><title>Page title</title>" +
                "<style>ol {list-style:none} body {font-family:Papyrus} .mobile {display:none}</style>" +
                "<style id='office-veil'>.banner {display:none}</style>" + head + "<body>" + (content ?? ordinary) + "</body>";
            var body = path switch
            {
                "/reader-article" => Html(Named("/reader-named.txt") + """
                    <style>.glyph {width:27px;height:18px} .only-screen-readers {clip-path:inset(50%);overflow:hidden;
                    position:absolute;width:1px;height:1px} html {scroll-behavior:smooth}</style>
                    <script>addEventListener('DOMContentLoaded', () => {
                      const original = document.querySelector('#reload-input');
                      original.addEventListener('click', () => document.body.dataset.originalListener = 'ran');
                    });</script>
                    """, $"""
                    <h1>The headline</h1><div class="BasicByline">By Someone</div>
                    <ul class="Takeaways"><li>One point</li><li>Another</li></ul>
                    <main><figure class="topper"><img width="720" height="360" alt="Opening" src="/reader-photo.svg"></figure>
                    <article><h1 id="article-headline">The headline</h1>{prose}
                    <button><img alt="Enlarged" src="/reader-photo.svg"></button>
                    <picture><source srcset="/reader-responsive.svg"><img alt="Responsive" src="/reader-photo.svg"></picture>
                    <img alt="Lazy" width="40" height="20" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"
                         data-src="/reader-lazy.svg">
                    <svg class="glyph" viewBox="0 0 27 18"><defs><linearGradient id="glyph-fill"><stop stop-color="red"/></linearGradient></defs>
                        <rect width="27" height="18" fill="url(#glyph-fill)"/></svg>
                    <div class="video-js"><video src="blob:{origin}/abc" preload="none">
                    <source src="/reader-clip.mp4"></video><div class="vjs-control-bar">Play</div></div>
                    <iframe src="about:blank#flourish-chart" height="300" style="border:0"></iframe>
                    <iframe src="about:blank#advert"></iframe>
                    <div class="mobile"><p>Mobile copy</p></div><div class="newsletter-box">Sign up</div>
                    <span class="only-screen-readers">Screen reader label</span>
                    <details><summary>More context</summary><p>Recoverable details.</p></details>
                    <ol><li>one</li><li>two</li></ol>
                    <a id="go-to-headline" href="#article-headline">Back to the headline</a>
                    <button id="reload-input">Page script button</button></article>
                    <section class="comments">{thread}</section></main>
                    <footer><img alt="Footer" src="/reader-photo.svg"></footer>
                    """),
                "/reader-constructed" => Html("""
                    <style>html { background: white }</style>
                    <script>
                      const siteType = new CSSStyleSheet();
                      siteType.replaceSync(`
                        h1, p { font: 37px/2 monospace !important }
                        #office-reader { font-size: 41px !important }
                        #office-reader h2, #office-reader pre { font-size: 38px !important }
                      `);
                      document.adoptedStyleSheets.push(siteType);
                    </script>
                    """, $"""
                    <h1>The constructed article</h1><article>{prose}
                    <h2>Reader matchword</h2><pre>Reader matchword</pre></article>
                    <aside>Reader matchword</aside>
                    """),
                "/reader-photo.svg" or "/reader-responsive.svg" or "/reader-lazy.svg" => Type("image/svg+xml",
                    "<svg xmlns='http://www.w3.org/2000/svg' width='800' height='450'><rect width='800' height='450' fill='#888'/></svg>"),
                "/reader-clip.mp4" => Type("video/mp4", ""),
                "/reader-named" => Html(Named("/reader-named.txt") + "<script>window.fetch=()=>Promise.reject('blocked')</script>"),
                "/reader-named.txt" => Type("text/plain", $"# Named\n\nRead [the copy](next).\n\n1. one\n2. two\n\n![Off-site image]({elsewhere})"),
                "/reader-guide" => Html(Named(elsewhere)),
                "/reader-guide.md" => Type("text/markdown", "---\ntitle: Guide\n---\n\n## Step one\n\nDo [this](next)."),
                "/reader-folder/" => Html(),
                "/reader-folder/index.html.md" => Type("text/x-markdown", "# Folder\n\nFolder copy."),
                "/reader-raw.md" => Type("text/plain", "# Read me\n\n- one\n- two"),
                "/reader-preview.markdown" => Type("text/plain", "# A preview\n\nMarkdown already rendered by Search."),
                "/reader-stale" => Html(Named("/reader-slow.md")),
                "/reader-slow.md" => Type("text/markdown", "# Gone\n\nThis belongs to an old article."),
                "/reader-redirect" => Html(Named("/reader-move.md")),
                "/reader-redirect.md" => Type("text/plain", "# Not vouched for\n\nNo."),
                "/reader-local-redirect" => Html(Named("/reader-local-start.md")),
                "/reader-local/copy.md" => Type("text/markdown", "# Moved\n\nRead [next](after)."),
                "/reader-local-start.md" or "/reader-move.md" => "",
                "/reader-short" => Html("", "<h1>Short</h1><p>Nothing else here.</p>"),
                "/reader-links" => Html("", "<main><h1>A directory</h1>" + string.Concat(Enumerable.Repeat(
                    $"<p>   <a href='/reader-article'>{text}</a>   </p>\n", 12)) + "</main>"),
                _ => Html()
            };
            if (path == "/reader-move.md") { code = 302; extra = "Location: " + elsewhere + "\r\n"; }
            if (path == "/reader-local-start.md") { code = 302; extra = "Location: " + origin + "/reader-local/copy.md\r\n"; }
            if (path == "/reader-policy") extra = "Content-Security-Policy: style-src 'none'\r\n";
            var bytes = Encoding.UTF8.GetBytes(body);
            args.Response = page.Core!.Environment.CreateWebResourceResponse(new MemoryStream(bytes, false), code,
                code == 302 ? "Found" : "OK", $"Content-Type: {type}; charset=utf-8\r\nContent-Length: {bytes.Length}\r\nCache-Control: no-store\r\n{extra}");
            if (path == "/reader-slow.md") { hold = args.GetDeferral(); slow.TrySetResult(); }
        }

        async Task Open(string path)
        {
            page.Navigate(new Uri(origin + path));
            await WaitFor(page, path, token);
            await Idle(window, token);
        }
        async Task Expect(string expression, string behavior)
        {
            for (var attempt = 0; attempt < 50; attempt++)
            {
                var value = await page.Execute("(() => {const r=document.getElementById('office-reader');return !!(" + expression + ")})()");
                if (value == "true") return;
                await Task.Delay(25, token);
            }
            throw new InvalidOperationException(behavior + " " + await page.Execute(
                "[location.pathname,document.documentElement.dataset.officeLook,document.body.innerText.slice(0,120),document.querySelector('#office-reader h1')?.textContent]"));
        }
        Border? Pill() => VisualChildren(window).OfType<Border>().FirstOrDefault(candidate =>
            AutomationProperties.GetAutomationId(candidate) == "ReaderControls");
        void Choose(string name) => VisualChildren(Pill() ?? throw new InvalidOperationException("Missing Reader controls"))
            .OfType<Button>().Single(button => AutomationProperties.GetName(button) == name)
            .RaiseEvent(new RoutedEventArgs(Button.ClickEvent));

        try
        {
            await WaitFor(page, "/reader-initial", token);
            page.Core!.WebResourceRequested += Respond;
            await Open("/reader-article");
            await Expect("document.querySelector('img[alt=Responsive]').currentSrc.endsWith('/reader-responsive.svg')",
                "Chromium selected the source picture before Reading mode starts.");
            await page.Execute("window.scrollTo({top:550,behavior:'instant'})");
            await Expect("window.scrollY===550", "The source article has a distinct scroll position.");
            Check(window.RunShortcut(Key.R, ModifierKeys.Control | ModifierKeys.Shift), "Ctrl+Shift+R opens reading mode.");
            await Expect("r && r.querySelectorAll('h1').length===1 && r.querySelector('#article-headline').innerText==='The headline'",
                "A cited article has one heading and keeps its fragment target.");
            await Idle(window, token);
            Check(page.Reading && !requests.Contains("/reader-named.txt") && !requests.Contains("/reader-article.md"),
                "No extra Markdown is requested with the option off.");
            await Expect("""
                r.querySelectorAll('.office-above').length === 2 && r.innerText.includes('By Someone') &&
                r.querySelector('img[alt=Opening]') && r.querySelector('img[alt=Enlarged]') &&
                r.querySelector('img[alt=Responsive]').currentSrc.endsWith('/reader-responsive.svg') &&
                r.querySelector('img[alt=Lazy]').currentSrc.endsWith('/reader-lazy.svg') &&
                !r.querySelector('button,.topper,.mobile,.newsletter-box,.comments,.vjs-control-bar,.only-screen-readers') &&
                r.querySelectorAll('p > a').length === 6 && !r.textContent.includes('Not the story') &&
                r.querySelector('details:not([open]) p').textContent === 'Recoverable details.' &&
                r.querySelector('.glyph').getBoundingClientRect().width === 27 && r.querySelector('#glyph-fill stop') &&
                r.querySelectorAll('iframe').length === 1 && r.querySelector('iframe').className === 'office-chart' &&
                r.querySelector('iframe').style.height === '300px' && r.querySelector('video').controls &&
                !r.querySelector('video').autoplay && r.querySelector('video').preload === 'none' &&
                r.querySelector('video').src.endsWith('/reader-clip.mp4') && window.scrollY === 0
                """, "Reader keeps the byline, takeaways, opening image, chart and playable video without surrounding clutter.");
            Check(!requests.Contains("/reader-clip.mp4"), "The reading copy waits for play before requesting video.");
            await page.Core!.CallDevToolsProtocolMethodAsync("Runtime.evaluate", JsonSerializer.Serialize(new
            {
                expression = "void document.querySelector('#office-reader video').play().catch(() => {})",
                userGesture = true
            })).WaitAsync(token);
            for (var attempt = 0; attempt < 50 && !requests.Contains("/reader-clip.mp4"); attempt++)
                await Task.Delay(25, token);
            Check(requests.Contains("/reader-clip.mp4"), "Playing the reading copy requests the plain stream.");
            await Expect("""
                getComputedStyle(r.querySelector('ol')).listStyleType==='decimal' && document.getElementById('office-veil') &&
                !getComputedStyle(r).fontFamily.includes('Papyrus') && getComputedStyle(r).fontSize==='18px'
                """, "The release stylesheet replaces site resets while retaining Search styles.");
            Choose("Dark");
            Choose("Larger text");
            await Expect("getComputedStyle(r).fontSize==='19px' && document.documentElement.dataset.officeLook==='dark' && " +
                "getComputedStyle(r).color==='rgb(224, 224, 224)' && getComputedStyle(document.body).backgroundColor==='rgb(28, 28, 28)'",
                "The article changes appearance and type size without reloading.");
            Choose("Smaller text");
            Choose("Reset reading text size");
            Choose("As the window is");
            await Expect("!document.documentElement.hasAttribute('data-office-look') && getComputedStyle(r).fontSize==='18px'",
                "System uses the current window scheme and resets the type size.");
            Choose("Dark");
            Choose("Exit reading mode");
            await Expect("!r && document.querySelector('.comments') && window.scrollY===550",
                "Exit reloads the actual page and restores its viewport.");
            Check(Pill() == null && !page.Reading, "Leaving reading mode removes its controls.");
            await page.Execute("document.querySelector('#reload-input').click()");
            await Expect("document.body.dataset.originalListener==='ran'", "Exit restores the site's live event listeners.");

            await page.ToggleReader();
            await ClickLink("#office-reader #go-to-headline");
            await Expect("r && location.hash==='#article-headline' && r.querySelector('#article-headline').getBoundingClientRect().top<=1",
                "A pointer click can jump to the copied heading without leaving the article.");
            Check(page.Reading && Pill() != null, "Following a fragment keeps the reading controls attached.");
            await ClickLink("#office-reader p > a");
            await WaitFor(page, "/reader-source", token);
            Check(!page.Reading && Pill() == null, "Following a reader link with the pointer leaves the previous reader.");
            await page.ToggleReader();
            await Expect("r && location.pathname==='/reader-source'", "Reading mode opens the linked article on the first toggle.");
            var requestsBeforeReload = requests.Count(path => path == "/reader-source");
            await page.ReloadWithDeveloperMode();
            await Expect("!r && document.querySelector('article')", "An ordinary reload leaves Reading mode.");
            await WaitFor(page, "/reader-source", token);
            await page.ToggleReader();
            await Expect("r && r.querySelector('h1').textContent==='The headline'", "The first toggle after reload reads the article again.");
            Check(requests.Count(path => path == "/reader-source") == requestsBeforeReload + 1,
                "Opening Reader after reload does not send a second document request.");

            await Open("/reader-links");
            await page.ToggleReader();
            Check(!page.Reading && Pill() == null, "A directory of links does not become an article.");

            await Open("/reader-policy");
            await page.ToggleReader();
            await Expect("r && getComputedStyle(r.querySelector('h1')).fontSize==='30px' && " +
                "getComputedStyle(document.body).backgroundColor==='rgb(28, 28, 28)'",
                "The article retains Reader typography and appearance when the site disallows inline styles.");

            prefs.ReadsTwins = true;
            await Open("/reader-named");
            await Task.WhenAll(page.ToggleReader(), page.ToggleReader()).WaitAsync(token);
            await Expect("""
                r && r.querySelector('h1').textContent==='Named' && r.querySelector('.office-from').textContent.endsWith(' · markdown') &&
                r.querySelector('a').href===location.origin+'/next' && !r.querySelector('img') &&
                getComputedStyle(r.querySelector('ol')).listStyleType==='decimal' && document.documentElement.dataset.officeLook==='dark'
                """, "A named Markdown document may be plain text and inherits the saved look in an isolated world.");
            Check(requests.Count(path => path == "/reader-named.txt") == 1 && !requests.Contains("/reader-named.md"),
                "A second shortcut while loading shares the request and a named copy needs no guess.");
            prefs.ReaderFollowsLook = false;
            page.RefreshReader();
            await Expect("document.documentElement.dataset.officeLook==='light'", "Disabling appearance matching forces light.");
            Check(!VisualChildren(Pill()!).OfType<Button>().Any(button => AutomationProperties.GetName(button) == "Dark"),
                "The look selector is hidden when appearance matching is off.");
            prefs.ReaderFollowsLook = true;

            await Open("/reader-guide");
            await page.ToggleReader();
            await Expect("r?.querySelector('#step-one') && r.querySelector('h1').innerText==='Guide'",
                "A foreign alternate is skipped in favor of the local .md copy.");
            await Open("/reader-folder/");
            await page.ToggleReader();
            await Expect("r?.querySelector('h1').textContent==='Folder'", "Folder pages use index.html.md.");
            await Open("/reader-redirect");
            await page.ToggleReader();
            await Expect("r?.querySelector('h1').textContent==='The headline'", "Foreign redirects and guessed text/plain fall back to prose.");
            Check(!requests.Contains("/reader-foreign.md"), "No foreign alternate, image or redirect was fetched.");
            await Open("/reader-local-redirect");
            await page.ToggleReader();
            await Expect("r?.querySelector('a')?.href===location.origin+'/reader-local/after'",
                "A same-origin redirect resolves relative links against the final address.");
            await Open("/reader-raw.md");
            await page.ToggleReader();
            await Expect("r?.querySelector('h1').textContent==='Read me' && r.querySelectorAll('li').length===2",
                "A Markdown page is its own copy.");
            Check(requests.Count(path => path.StartsWith("/reader-raw", StringComparison.Ordinal)) == 1,
                "A Markdown page is read without a second request.");
            prefs.PreviewMarkdown = true;
            await Open("/reader-preview.markdown");
            await Expect("document.querySelector('body > main h1')?.textContent==='A preview'",
                "Search first previews an ordinary Markdown response.");
            await page.ToggleReader();
            await Expect("r && r.querySelectorAll('h1').length===1 && r.querySelector('p:not(.office-from)')?.textContent===" +
                "'Markdown already rendered by Search.'", "Reading mode reuses a Markdown preview without losing its structure.");
            Check(requests.Count(path => path.StartsWith("/reader-preview", StringComparison.Ordinal)) == 1,
                "An already rendered preview is never requested a second time.");
            prefs.PreviewMarkdown = false;
            await Open("/reader-short");
            await page.ToggleReader();
            Check(!page.Reading && Pill() == null, "A short page remains untouched when no article is found.");

            await Open("/reader-stale");
            var pending = page.ToggleReader();
            await slow.Task.WaitAsync(TimeSpan.FromSeconds(4), token);
            await page.Execute("history.pushState(null, '', '/reader-left')");
            hold!.Complete();
            hold = null;
            await pending.WaitAsync(token);
            Check(!page.Reading && await page.Execute("!document.getElementById('office-reader')") == "true",
                "A delayed Markdown response cannot overwrite a newer page.");

            prefs.Look = Look.Dark;
            prefs.DarkenPages = true;
            prefs.FindCenters = false;
            prefs.ReaderFollowsLook = true;
            prefs.ReaderLook = Look.Light;
            prefs.ReaderFontSize = Reader.DefaultSize;
            prefs.ReadsTwins = false;
            page.ApplyPreferences(refreshScript: false);
            await page.UpdateDocumentScript().WaitAsync(token);
            await Open("/reader-constructed");
            const string siteTypography = "document.adoptedStyleSheets.includes(siteType) && " +
                "getComputedStyle(document.querySelector('article p')).fontSize === '37px' && " +
                "getComputedStyle(document.body).color !== 'rgb(0, 0, 0)' && " +
                "getComputedStyle(document.documentElement).filter === 'none'";
            await Expect(siteTypography, "The site's constructed sheet and Dusk style the original page.");

            window.ExecuteCommand("find");
            await Idle(window, token);
            var field = VisualChildren(window).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Find on page");
            var status = VisualChildren(window).OfType<TextBlock>().Single(item =>
                AutomationProperties.GetAutomationId(item) == "Find result status");
            field.Text = "matchword";
            await FindStatus("1 of 3");
            await page.Execute("""
                window.readerFindSheet = document.adoptedStyleSheets.find(sheet =>
                  Array.from(sheet.cssRules).some(rule => rule.selectorText === '::highlight(search-find-match)'));
                """);

            await page.ToggleReader().WaitAsync(token);
            await Expect("""
                r && !document.adoptedStyleSheets.includes(siteType) &&
                getComputedStyle(r.querySelector('p:not(.office-from)')).fontSize === '18px' &&
                getComputedStyle(r.querySelector('h1')).fontSize === '30px' &&
                getComputedStyle(r.querySelector('h2')).fontSize === '20px' &&
                getComputedStyle(r.querySelector('pre')).fontSize === '14px'
                """, "The site's constructed sheet no longer overrides Reader typography.");
            await Expect("""
                getComputedStyle(document.documentElement).filter === 'none' &&
                getComputedStyle(document.body).backgroundColor === 'rgb(255, 255, 255)'
                """, "Reader's light appearance applies with Dusk enabled.");
            await FindStatus("1 of 2");
            await Expect("""
                document.adoptedStyleSheets.includes(window.readerFindSheet) &&
                CSS.highlights.get('search-find-match')?.size === 2 &&
                r.contains(getSelection().anchorNode)
                """, "Live Find paints the reading copy with its existing highlight sheet.");
            Check(window.RunShortcut(Key.F3, ModifierKeys.None), "Find Next remains available in Reader.");
            await FindStatus("2 of 2");
            Choose("Dark");
            Choose("Larger text");
            await Expect("""
                getComputedStyle(r).fontSize === '19px' &&
                parseFloat(getComputedStyle(r.querySelector('h2')).fontSize) > 20 &&
                getComputedStyle(document.body).backgroundColor === 'rgb(28, 28, 28)' &&
                getComputedStyle(document.documentElement).filter === 'none'
                """, "Live Reader controls update typography and dark appearance with Dusk enabled.");
            await page.ToggleReader().WaitAsync(token);
            await Expect("!r && " + siteTypography, "Exiting Reader restores the site's constructed sheet and Dusk.");
            await FindStatus("1 of 3");

            async Task FindStatus(string expected)
            {
                for (var attempt = 0; attempt < 50 && status.Text != expected; attempt++) await Task.Delay(25, token);
                Check(status.Text == expected, $"Find should report {expected}, but shows '{status.Text}'.");
            }

            async Task ClickLink(string selector)
            {
                using var linkBox = JsonDocument.Parse((await page.Execute($$"""
                    (() => {
                      const link = document.querySelector({{JsonSerializer.Serialize(selector)}});
                      link.scrollIntoView({block:'center',behavior:'instant'});
                      const box = link.getClientRects()[0];
                      return {x: box.x + box.width / 2, y: box.y + box.height / 2};
                    })()
                    """))!);
                var x = linkBox.RootElement.GetProperty("x").GetDouble();
                var y = linkBox.RootElement.GetProperty("y").GetDouble();
                foreach (var (type, buttons) in new[] { ("mousePressed", 1), ("mouseReleased", 0) })
                    await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                        JsonSerializer.Serialize(new { type, x, y, button = "left", buttons, clickCount = 1 })).WaitAsync(token);
            }
        }
        finally
        {
            hold?.Complete();
            if (page.Core != null) page.Core.WebResourceRequested -= Respond;
            (prefs.ReaderFollowsLook, prefs.ReadsTwins, prefs.ReaderLook, prefs.ReaderFontSize, prefs.PreviewMarkdown) = before;
            (prefs.Look, prefs.DarkenPages, prefs.FindCenters) = appearance;
            page.ApplyPreferences(refreshScript: false);
            window.CloseRequested();
        }
    }
}
