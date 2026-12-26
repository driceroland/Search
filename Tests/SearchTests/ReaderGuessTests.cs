using System.Text;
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
                "/reader-article" => Html(Named("/reader-named.txt"), $"""
                    <h1>The headline</h1><div class="BasicByline">By Someone</div>
                    <ul class="Takeaways"><li>One point</li><li>Another</li></ul>
                    <main><figure class="topper"><img width="720" height="360" alt="Opening" src="/reader-photo.svg"></figure>
                    <article><h1>The headline</h1>{prose}
                    <button><img alt="Enlarged" src="/reader-photo.svg"></button>
                    <div class="video-js"><video src="blob:{origin}/abc" autoplay>
                    <source src="/reader-clip.mp4"></video><div class="vjs-control-bar">Play</div></div>
                    <iframe src="about:blank#flourish-chart" height="300" style="border:0"></iframe>
                    <iframe src="about:blank#advert"></iframe>
                    <p class="mobile">Mobile copy</p><div class="newsletter-box">Sign up</div>
                    <ol><li>one</li><li>two</li></ol></article>
                    <section class="comments"><p>Not the story</p><p>Another comment</p></section></main>
                    <footer><img alt="Footer" src="/reader-photo.svg"></footer>
                    """),
                "/reader-photo.svg" => Type("image/svg+xml",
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
                _ => Html()
            };
            if (path == "/reader-move.md") { code = 302; extra = "Location: " + elsewhere + "\r\n"; }
            if (path == "/reader-local-start.md") { code = 302; extra = "Location: " + origin + "/reader-local/copy.md\r\n"; }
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
            Check(window.RunShortcut(Key.R, ModifierKeys.Control | ModifierKeys.Shift), "Ctrl+Shift+R opens reading mode.");
            await Expect("r && r.querySelectorAll('h1').length===1 && r.querySelector('h1').innerText==='The headline'",
                "A cited article has its own single heading.");
            await Idle(window, token);
            Check(page.Reading && !requests.Contains("/reader-named.txt") && !requests.Contains("/reader-article.md"),
                "No extra Markdown is requested with the option off.");
            await Expect("""
                r.querySelectorAll('.office-above').length === 2 && r.innerText.includes('By Someone') &&
                r.querySelector('img[alt=Opening]') && r.querySelector('img[alt=Enlarged]') &&
                !r.querySelector('button,.topper,.mobile,.newsletter-box,.comments,.vjs-control-bar') &&
                r.querySelectorAll('iframe').length === 1 && r.querySelector('iframe').className === 'office-chart' &&
                r.querySelector('iframe').style.height === '300px' && r.querySelector('video').controls &&
                !r.querySelector('video').autoplay && r.querySelector('video').src.endsWith('/reader-clip.mp4')
                """, "Reader keeps the byline, takeaways, opening image, chart and playable video without surrounding clutter.");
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
            await Expect("!r && document.querySelector('.comments')", "Exit reloads the actual page.");
            Check(Pill() == null && !page.Reading, "Leaving reading mode removes its controls.");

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
        }
        finally
        {
            hold?.Complete();
            if (page.Core != null) page.Core.WebResourceRequested -= Respond;
            window.CloseRequested();
            (prefs.ReaderFollowsLook, prefs.ReadsTwins, prefs.ReaderLook, prefs.ReaderFontSize, prefs.PreviewMarkdown) = before;
        }
    }
}
