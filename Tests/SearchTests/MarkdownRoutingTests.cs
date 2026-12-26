using System.Text;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseMarkdownRouting(BrowserWindow window, string origin, CancellationToken token)
    {
        ExerciseLocalRasterAssets(token);
        await ExerciseMarkdownHistory(window, token);
        var page = window.GetPage(window.Active!);
        var core = page.Core ?? throw new InvalidOperationException("The remote preview needs an initialized WebView2.");
        var enabled = window.Prefs.PreviewMarkdown;
        var requests = 0;
        const string archive = "/outputs/warehouse-access.MD?revision=2";
        const string login = "/outputs/login.md";
        const string denied = "/outputs/denied.md";
        const string raw = "/outputs/raw.markdown";
        void Respond(object? sender, CoreWebView2WebResourceRequestedEventArgs args)
        {
            if (args.ResourceContext != CoreWebView2WebResourceContext.Document) return;
            var url = new Uri(args.Request.Uri);
            if (url.GetLeftPart(UriPartial.Authority) != origin) return;
            var path = url.PathAndQuery;
            if (path is not (archive or login or denied or raw)) return;
            if (path == archive) requests++;
            var content = path switch
            {
                login => "<title>Sign in</title><pre># Sign in</pre>",
                denied => "# Access denied",
                raw => "# Raw Markdown",
                _ => "# Café\n\n[Details](details)\n\n<script>bad()</script>"
            };
            var bytes = Encoding.UTF8.GetBytes(content);
            var mime = path == login ? "text/html" : "text/plain";
            var status = path == denied ? 403 : 200;
            args.Response = core.Environment.CreateWebResourceResponse(new MemoryStream(bytes, writable: false),
                status, status == 403 ? "Forbidden" : "OK",
                $"Content-Type: {mime}; charset=utf-8\r\nContent-Length: {bytes.Length}\r\nCache-Control: no-store");
        }

        core.WebResourceRequested += Respond;
        try
        {
            window.Prefs.PreviewMarkdown = true;
            page.Navigate(new Uri(origin + archive));
            await WaitFor(page, archive, token);
            while (await page.Execute("document.title === 'Café'") != "true") await Task.Delay(60, token);
            Check(requests == 1 && window.CurrentMarkdown == null && window.Active?.Url == origin + archive,
                "A remote Markdown preview keeps the query, reads the loaded response once, and never opens a file editor.");
            Check(await page.Execute("""
                document.querySelector('main > h1')?.id === 'café' &&
                document.querySelector('main a')?.href === location.origin + '/outputs/details' &&
                document.body.textContent.includes('<script>bad()</script>')
                """) == "true", "Remote Markdown retains anchors, resolves relative links and displays raw HTML literally.");

            async Task ExpectRaw(string path, string heading)
            {
                page.Navigate(new Uri(origin + path));
                await WaitFor(page, path, token);
                Check(await page.Execute($"document.querySelector('pre')?.textContent === '# {heading}'") == "true",
                    "An HTML login, denied export, or disabled preview keeps its unmodified response.");
            }
            await ExpectRaw(login, "Sign in");
            await ExpectRaw(denied, "Access denied");
            window.Prefs.PreviewMarkdown = false;
            await ExpectRaw(raw, "Raw Markdown");
        }
        finally
        {
            core.WebResourceRequested -= Respond;
            window.Prefs.PreviewMarkdown = enabled;
        }
    }

    private static async Task ExerciseMarkdownHistory(BrowserWindow window, CancellationToken token)
    {
        var previous = window.Active!;
        var enabled = window.Prefs.PreviewMarkdown;
        var folder = Directory.CreateTempSubdirectory("search-md-routing-");
        var start = Path.Combine(folder.FullName, "start.html");
        var index = Path.Combine(folder.FullName, "index.html");
        var first = Path.Combine(folder.FullName, "note.md");
        var second = Path.Combine(folder.FullName, "next.markdown");
        var invalid = Path.Combine(folder.FullName, "invalid.md");
        var copy = Path.Combine(folder.FullName, "renamed.md");

        async Task<LocalMarkdownView> WaitForNote(string path, string expected)
        {
            var until = DateTime.UtcNow.AddSeconds(8);
            while (window.CurrentMarkdown == null || window.Active?.Url != new Uri(path).AbsoluteUri)
            {
                Check(DateTime.UtcNow < until, $"Opening {Path.GetFileName(path)} failed. The current URL is {window.Active?.Url}.");
                await Task.Delay(20, token);
            }
            await Idle(window, token);
            var view = window.CurrentMarkdown!;
            var source = VisualChildren(view).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Markdown source");
            Check(source.Text == expected && !window.HasLivePage(window.Active!),
                "Only the latest local draft owns the tab, with no site renderer behind it.");
            return view;
        }

        try
        {
            window.Prefs.PreviewMarkdown = true;
            File.WriteAllText(start, "<title>Start</title><a href='index.html'>Index</a>");
            File.WriteAllText(index, "<title>Index</title><a href='note.md'>Note</a><a href='start.html'>Start</a>");
            File.WriteAllText(first, "# First");
            File.WriteAllText(second, "# Second");
            File.WriteAllBytes(invalid, [255, 0, 128]);
            var tab = window.OpenTab(new Uri(start).AbsoluteUri);
            var page = window.GetPage(tab);
            await WaitFor(page, "/start.html", token);
            await page.Execute("document.querySelector('a').click()");
            await WaitFor(page, "/index.html", token);
            await page.Execute("document.querySelector('a').click()");
            await WaitForNote(first, "# First");
            Check(window.CanStep(true) && !window.CanStep(false), "A file link preserves Back from the native note.");

            File.WriteAllText(first, "# Reloaded");
            window.ExecuteCommand("reload");
            await WaitForNote(first, "# Reloaded");
            window.ExecuteCommand("back");
            await WaitFor(window.GetPage(tab), "/index.html", token);
            Check(window.CanStep(false), "The Markdown note stays reachable after going Back.");
            window.ExecuteCommand("back");
            await WaitFor(window.GetPage(tab), "/start.html", token);
            window.ExecuteCommand("forward");
            await WaitFor(window.GetPage(tab), "/index.html", token);
            window.ExecuteCommand("forward");
            await WaitForNote(first, "# Reloaded");
            Check(!window.CanStep(false), "Forward returns to the latest file revision exactly once.");
            window.ExecuteCommand("back");
            page = window.GetPage(tab);
            await WaitFor(page, "/index.html", token);
            await page.Execute("document.querySelector('a:last-child').click()");
            await WaitFor(page, "/start.html", token);
            Check(!window.CanStep(false), "Following a different WebView2 link clears the old Forward path.");

            Check(!window.DropMarkdown(new DataObject(DataFormats.FileDrop, new[] { index })),
                "The Markdown file handler leaves unrelated drops alone.");
            Check(window.DropMarkdown(new DataObject(DataFormats.FileDrop, new[] { first })), "Dropping a Markdown file opens a new tab.");
            var dropped = window.Active!;
            Check(dropped != tab, "A dropped note has its own tab.");
            window.Navigate(new Uri(second).AbsoluteUri);
            var draft = await WaitForNote(second, "# Second");
            Check(window.DropMarkdown(new DataObject(DataFormats.FileDrop, new[] { second })), "The .markdown extension is accepted.");
            var other = window.Active!;
            await WaitForNote(second, "# Second");
            Check(draft.SaveTo(copy) && dropped.Url == new Uri(copy).AbsoluteUri && dropped.Title == "renamed.md" &&
                other.Url == new Uri(second).AbsoluteUri, "Save As retargets only the tab that owns this draft.");
            window.ExecuteCommand("closeTab");
            window.Select(dropped);
            window.ExecuteCommand("closeTab");
            window.Select(tab);
            window.OpenTab(new Uri(invalid).AbsoluteUri);
            while (!VisualChildren(window).OfType<TextBlock>().Any(text =>
                text.Text.StartsWith("Couldn't open invalid.md", StringComparison.Ordinal))) await Task.Delay(20, token);
            Check(window.CurrentMarkdown == null && !window.HasLivePage(window.Active!) &&
                File.ReadAllBytes(invalid).SequenceEqual(new byte[] { 255, 0, 128 }),
                "Binary input opens neither an empty editor nor a site renderer.");
            window.ExecuteCommand("closeTab");
            window.Select(tab);
            window.ExecuteCommand("closeTab");
        }
        finally
        {
            window.Prefs.PreviewMarkdown = enabled;
            window.Select(previous);
            foreach (var path in new[] { start, index, first, second, invalid, copy }) File.Delete(path);
            folder.Delete();
        }
    }

    private static void ExerciseLocalRasterAssets(CancellationToken token)
    {
        var root = Directory.CreateTempSubdirectory("search-md-");
        var folder = root.CreateSubdirectory("notes");
        var media = folder.CreateSubdirectory("media");
        var image = Path.Combine(media.FullName, "a b.png");
        var unsupported = Path.Combine(media.FullName, "fake.png");
        var outside = Path.Combine(root.FullName, "secret.png");
        var bytes = Convert.FromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aAvsAAAAASUVORK5CYII=");
        try
        {
            File.WriteAllBytes(image, bytes);
            File.WriteAllBytes(outside, bytes);
            File.WriteAllText(unsupported, "<svg xmlns=\"http://www.w3.org/2000/svg\"/>");
            var document = LocalMarkdownPreview.Render("""
                [next](next.md)

                ![one](media/a%20b.png)

                ![two][img]

                [img]: media/a%20b.png
                ![blocked](../secret.png)
                ![blocked](%2e%2e/secret.png)
                ![blocked](media/fake.png)
                ![blocked](file:///a.png)
                ![blocked](https://test.invalid/pic.png)
                ![blocked](//test.invalid/pic.png)
                ![blocked](data:image/png;base64,AAAA)
                """, new Uri(Path.Combine(folder.FullName, "note.md")), false, true, token);
            var html = Encoding.UTF8.GetString(document.Find(document.Address)!.Bytes);
            var url = new Uri(document.Address, "/image-0");
            var link = new Uri(document.Address, "/link-0");
            Check(html.Contains(link.AbsoluteUri, StringComparison.Ordinal) && !html.Contains("file://", StringComparison.Ordinal) &&
                document.Find(link) == null && document.Link(link)?.LocalPath == Path.Combine(folder.FullName, "next.md"),
                "Local file links are click targets, never resources the preview can read.");
            Check(html.Split("<img ").Length == 3 && html.Split(url.AbsoluteUri).Length == 3 &&
                !html.Contains("test.invalid", StringComparison.Ordinal) && !html.Contains(folder.FullName, StringComparison.Ordinal) &&
                document.Find(url) is { Mime: "image/png" } resource && bytes.SequenceEqual(resource.Bytes) &&
                document.Find(new Uri(url.AbsoluteUri + "/secret.png")) == null,
                "Only local relative raster bytes are served, using the same snapshot for duplicate references.");
            Check(document.IsDocument(new Uri(document.Address, "#notes")) &&
                !document.IsDocument(new Uri("https://example.test/document#notes")), "Anchors stay on the preview's isolated origin.");
        }
        finally
        {
            File.Delete(image);
            File.Delete(unsupported);
            File.Delete(outside);
            media.Delete();
            folder.Delete();
            root.Delete();
        }
    }
}
