using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private ReaderSession? reading;
    private Border? readerControls;
    private Task? openingReader;
    private int readerGeneration;
    internal bool Reading => reading != null;

    internal Task ToggleReader()
    {
        if (reading != null)
        {
            // Reload the actual document, including its event listeners.
            ResetReader();
            Reload();
            return Task.CompletedTask;
        }
        if (openingReader != null) return openingReader;
        if (Core is not { IsSuspended: false } core || Source is not { Scheme: "https" or "http" } source ||
            !string.IsNullOrEmpty(source.UserInfo)) return Task.CompletedTask;
        var session = new ReaderSession(this, core, source, core.Source, ++readerGeneration);
        return openingReader = OpenReader(session);
    }

    private static bool ReaderError(Exception error) => error is InvalidOperationException or ArgumentException or
        COMException or TimeoutException or JsonException or KeyNotFoundException or
        NotSupportedException or InvalidDataException or RegexMatchTimeoutException;

    private async Task OpenReader(ReaderSession session)
    {
        await Task.Yield();
        try
        {
            if (await session.Open() && session.Current)
            {
                reading = session;
                RefreshReader();
                return;
            }
        }
        catch (Exception error) when (ReaderError(error)) { }
        finally
        {
            if (session.Attached) openingReader = null;
        }
        if (session.Current && visible) owner.Status("Nothing to read on this page");
    }

    private void ResetReader()
    {
        ++readerGeneration;
        openingReader = null;
        reading = null;
        if (readerControls != null) container.Children.Remove(readerControls);
        readerControls = null;
    }

    internal void RefreshReader()
    {
        if (reading is not { Attached: true } session || !visible) return;
        var prefs = app.Prefs;
        var size = Reader.TextSize(prefs.ReaderFontSize);
        var look = prefs.ArticleLook;
        _ = session.Apply(look, size);
        if (readerControls != null) container.Children.Remove(readerControls);

        void Choose(Action change)
        {
            if (reading != session) return;
            change();
            app.Dirty();
            foreach (var window in app.Windows.OfType<BrowserWindow>()) window.RefreshVisibleArticles();
        }

        var row = new StackPanel { Orientation = Orientation.Horizontal };
        void Add(string glyph, string title, Action run, bool icon = true, bool selected = false, bool enabled = true)
        {
            var button = Design.Button(icon ? Design.Icon(glyph, selected ? "Ink" : "Muted", 11) :
                Design.Text(glyph, "Ink", 11), title, run, selected ? "Wash" : null);
            button.Width = 24;
            button.MinHeight = button.Height = 22;
            button.Padding = new Thickness(0);
            button.Tag = new CornerRadius(11);
            button.Margin = new Thickness(row.Children.Count > 0 ? 2 : 0, 0, 0, 0);
            button.IsEnabled = enabled;
            row.Children.Add(button);
        }
        if (prefs.ReaderFollowsLook)
        {
            Add("\uE793", "Light", () => Choose(() => prefs.ReaderLook = Look.Light), selected: look == Look.Light);
            Add("\uE790", "As the window is", () => Choose(() => prefs.ReaderLook = Look.System), selected: look == Look.System);
            Add("\uE708", "Dark", () => Choose(() => prefs.ReaderLook = Look.Dark), selected: look == Look.Dark);
            var rule = new Border { Width = 1, Margin = new Thickness(5, 3, 3, 3) };
            Design.Use(rule, Border.BackgroundProperty, "Hairline");
            row.Children.Add(rule);
        }
        Add("A−", "Smaller text", () => Choose(() => prefs.ReaderFontSize = Reader.TextSize(size - 1)),
            icon: false, enabled: size > 12);
        Add(size.ToString("0.#"), "Reset reading text size", () => Choose(() => prefs.ReaderFontSize = Reader.DefaultSize),
            icon: false);
        Add("A+", "Larger text", () => Choose(() => prefs.ReaderFontSize = Reader.TextSize(size + 1)),
            icon: false, enabled: size < 32);
        Add("\uE711", "Exit reading mode", () => _ = ToggleReader());
        var pill = new Border
        {
            Child = row, Padding = new Thickness(3), CornerRadius = new CornerRadius(15), BorderThickness = new Thickness(1),
            Margin = new Thickness(14), HorizontalAlignment = HorizontalAlignment.Right,
            VerticalAlignment = VerticalAlignment.Top, Opacity = .55
        };
        AutomationProperties.SetAutomationId(pill, "ReaderControls");
        Design.Apply(pill, look == Look.System ? prefs.Look : look);
        Design.Use(pill, Border.BackgroundProperty, "Ground");
        Design.Use(pill, Border.BorderBrushProperty, "Hairline");
        void Highlight() => pill.Opacity = pill.IsMouseOver || pill.IsKeyboardFocusWithin ? 1 : .55;
        pill.MouseEnter += (_, _) => Highlight();
        pill.MouseLeave += (_, _) => Highlight();
        pill.IsKeyboardFocusWithinChanged += (_, _) => Highlight();
        readerControls = pill;
        Panel.SetZIndex(pill, 4);
        container.Children.Add(pill);
    }

    private sealed class ReaderSession(TabPage page, CoreWebView2 core, Uri source, string expected, int generation)
    {
        private int context;
        internal bool Attached => !page.disposed && page.readerGeneration == generation;
        internal bool Current => Attached && page.Core == core && core.Source == expected;

        private async Task<JsonDocument> Call(string method, object arguments)
        {
            if (!Attached) throw new InvalidOperationException();
            var value = await core.CallDevToolsProtocolMethodAsync(method, JsonSerializer.Serialize(arguments))
                .WaitAsync(TimeSpan.FromSeconds(9));
            if (!Attached) throw new InvalidOperationException();
            return JsonDocument.Parse(value);
        }

        // Passing arguments through CDP keeps the text of an article out of
        // script source. The isolated world uses the tab's own browser context
        // and does not inherit a site's replacements for fetch or DOM helpers.
        private async Task<JsonElement> Invoke(string function, params object?[] values)
        {
            using var reply = await Call("Runtime.callFunctionOn", new
            {
                functionDeclaration = function, executionContextId = context,
                arguments = values.Select(value => new { value }).ToArray(), awaitPromise = true, returnByValue = true
            });
            return reply.RootElement.GetProperty("result").TryGetProperty("value", out var value) ? value.Clone() : default;
        }

        internal async Task<bool> Open()
        {
            if (!Current) return false;
            using var tree = await Call("Page.getFrameTree", new { });
            var frameId = tree.RootElement.GetProperty("frameTree").GetProperty("frame").GetProperty("id").GetString();
            if (!Current || frameId == null) return false;
            using var world = await Call("Page.createIsolatedWorld", new { frameId, worldName = "Search.Reader" });
            context = world.RootElement.GetProperty("executionContextId").GetInt32();
            var prefs = page.app.Prefs;
            object? twin = null;
            if (Current && prefs.ReadsTwins)
            {
                try { twin = await FindTwin(); }
                catch (Exception error) when (ReaderError(error)) { }
            }
            if (!Current) return false;
            var script = PageScripts.Reader(prefs.ArticleLook, Reader.TextSize(prefs.ReaderFontSize));
            var answer = await Invoke("function(readerTwin, expected) { if (location.href !== expected || !document.body) return null; return (\n" +
                script + "\n); }", prefs.ReadsTwins ? twin : null, expected);
            return answer.ValueKind == JsonValueKind.String && answer.GetString() == "read";
        }

        private async Task<object?> FindTwin()
        {
            var about = await Invoke("""
                function(expected, limit) {
                  if (location.href !== expected || !document.body || document.getElementById('office-reader')) return null;
                  const type = document.contentType.toLowerCase();
                  const own = ['text/markdown','text/x-markdown'].includes(type) ||
                    (type === 'text/plain' && /\.(md|markdown)$/i.test(location.pathname));
                  const main = own && document.querySelector('body > main');
                  const text = own && !main ? document.body.textContent : '';
                  const links = Array.from(document.querySelectorAll('link[rel~="alternate" i][type]'))
                    .filter(link => /^text\/(x-)?markdown$/i.test(link.type.split(';')[0].trim()))
                    .slice(0,128).map(link => link.href).filter(link => link.length <= 16384);
                  return { type, links, preview: !!main, text: text.length <= limit ? text : null,
                    title: (document.querySelector('h1')?.innerText.trim() || document.title).slice(0,4096) };
                }
                """, expected, Reader.Limit);
            if (!Current || about.ValueKind != JsonValueKind.Object) return null;
            var title = about.GetProperty("title").GetString() ?? "";
            var type = about.GetProperty("type").GetString();
            var from = Reader.Credit(source);
            if (Reader.IsOwnCopy(source, type))
            {
                if (about.GetProperty("preview").GetBoolean()) return new { title, from, preview = true };
                return await Render(new(source, true), source, type, about.GetProperty("text").GetString());
            }

            var links = about.GetProperty("links").EnumerateArray().Select(value => value.GetString() ?? "");
            foreach (var request in Reader.Requests(source, page.app.Prefs.ReadsTwins, links))
            {
                if (!Current || !page.app.Prefs.ReadsTwins) return null;
                var result = await Invoke(ReadCopy, expected, request.Address.AbsoluteUri, request.Named,
                    request.Timeout, Reader.Limit);
                if (!Current) return null;
                if (result.ValueKind != JsonValueKind.Object ||
                    !Uri.TryCreate(result.GetProperty("url").GetString(), UriKind.Absolute, out var address)) continue;
                return await Render(request, address, result.GetProperty("type").GetString(), result.GetProperty("text").GetString());
            }
            return null;

            async Task<object?> Render(Reader.Request request, Uri url, string? contentType, string? text)
            {
                var copy = await Task.Run(() => Reader.Twin(source, request, url, contentType, text));
                return copy == null ? null : new { title = copy.Title ?? title, from, html = copy.Html };
            }
        }

        private const string ReadCopy = """
            async function(expected, address, named, timeout, limit) {
              if (location.href !== expected) return null;
              const url = new URL(address);
              if (url.origin !== location.origin || url.username || url.password) return null;
              const stop = new AbortController();
              const timer = setTimeout(() => stop.abort(), timeout);
              try {
                // Same-origin mode also checks each redirect before the next request.
                const response = await fetch(url.href, {
                  headers: {Accept:'text/markdown, text/plain;q=0.5'},
                  mode:'same-origin', credentials:'same-origin', cache:'no-store',
                  referrerPolicy:'same-origin', redirect:'follow', signal:stop.signal
                });
                const type = (response.headers.get('content-type') || '').toLowerCase().split(';')[0].trim();
                const accepted = type === 'text/markdown' || type === 'text/x-markdown' || (named && type === 'text/plain');
                if (!response.ok || !response.body || !accepted || new URL(response.url).origin !== location.origin ||
                    +response.headers.get('content-length') > limit * 4) return null;
                const body = response.body.getReader(), decoder = new TextDecoder();
                let text = '', bytes = 0;
                for (;;) {
                  const part = await body.read();
                  if (part.done) break;
                  bytes += part.value.byteLength;
                  if (bytes > limit * 4) return null;
                  text += decoder.decode(part.value, {stream:true});
                  if (text.length > limit) return null;
                }
                text += decoder.decode();
                if (text.length > limit || /^\s*<(!doctype|html)/i.test(text)) return null;
                return {text, type, url:response.url};
              } catch { return null; }
              finally { clearTimeout(timer); stop.abort(); }
            }
            """;

        internal async Task Apply(Look look, double size)
        {
            try
            {
                await Invoke("""
                    function(look, size) {
                      const article = document.getElementById('office-reader');
                      if (!article) return;
                      if (look === 'system') document.documentElement.removeAttribute('data-office-look');
                      else document.documentElement.setAttribute('data-office-look', look);
                      article.style.fontSize = size + 'px';
                    }
                    """, look.ToString().ToLowerInvariant(), size);
            }
            catch (Exception error) when (ReaderError(error)) { }
        }
    }
}

internal sealed partial class BrowserWindow
{
    internal void RefreshVisibleArticles()
    {
        foreach (var page in web.Values) page.RefreshReader();
        peek?.RefreshReader();
    }
}
