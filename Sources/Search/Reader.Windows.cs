using System.Globalization;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Windows.Automation;
using System.Windows.Media.Animation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private ReaderSession? reading;
    private ReaderControls? readerControls;
    private Task? openingReader;
    private int readerGeneration;
    internal bool Reading => reading != null;

    internal Task ToggleReader()
    {
        if (reading != null) return reading.Close(readerControls?.IsKeyboardFocusWithin == true);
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
                ReleasePointer();
                ClearLinkDestination();
                reading = session;
                RefreshDusk();
                RefreshReader();
                owner.RefreshArticleFind(this);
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
        _ = session.Apply(prefs.ArticleLook, size);
        if (readerControls == null)
        {
            readerControls = new ReaderControls(prefs, Choose, () => _ = ToggleReader());
            Panel.SetZIndex(readerControls, 4);
            container.Children.Add(readerControls);
        }
        readerControls.Refresh(size);

        void Choose(Action<Preferences> change)
        {
            if (reading != session || !visible) return;
            change(prefs);
            app.Dirty();
            foreach (var window in app.Windows.OfType<BrowserWindow>()) window.RefreshVisibleArticles();
        }
    }

    private sealed class ReaderControls : Border
    {
        private readonly Preferences prefs;
        private readonly WrapPanel row = new();
        private readonly (Look Look, Button Button)[] looks;
        private readonly Border rule;
        private readonly Button smaller;
        private readonly Button reset;
        private readonly Button larger;

        internal ReaderControls(Preferences prefs, Action<Action<Preferences>> choose, Action exit)
        {
            this.prefs = prefs;
            Child = row;
            Padding = new Thickness(3);
            CornerRadius = new CornerRadius(15);
            BorderThickness = new Thickness(1);
            Margin = new Thickness(14);
            HorizontalAlignment = HorizontalAlignment.Right;
            VerticalAlignment = VerticalAlignment.Top;
            Opacity = .55;
            AutomationProperties.SetAutomationId(this, "ReaderControls");
            AutomationProperties.SetName(this, "Reading mode controls");
            Design.Use(this, BackgroundProperty, "Ground");
            Design.Use(this, BorderBrushProperty, "Hairline");

            looks =
            [
                (Look.System, MakeButton(Design.Text("◐", "Muted", 13), "As the window is",
                    () => choose(value => value.ReaderLook = Look.System))),
                (Look.Light, MakeButton(Design.Icon("\uE793", "Muted", 11), "Light",
                    () => choose(value => value.ReaderLook = Look.Light))),
                (Look.Dark, MakeButton(Design.Icon("\uE708", "Muted", 11), "Dark",
                    () => choose(value => value.ReaderLook = Look.Dark)))
            ];
            rule = new Border { Width = 1, Height = 16, Margin = new Thickness(4, 3, 4, 3) };
            Design.Use(rule, Border.BackgroundProperty, "Hairline");
            smaller = MakeButton(Design.Text("A−", size: 11), "Smaller text",
                () => choose(value => value.ReaderFontSize = Reader.StepTextSize(value.ReaderFontSize, larger: false)));
            reset = MakeButton(Design.Text("", size: 11), "Reset reading text size",
                () => choose(value => value.ReaderFontSize = Reader.DefaultSize));
            larger = MakeButton(Design.Text("A+", size: 11), "Larger text",
                () => choose(value => value.ReaderFontSize = Reader.StepTextSize(value.ReaderFontSize, larger: true)));
            row.Children.Add(smaller);
            row.Children.Add(reset);
            row.Children.Add(larger);
            row.Children.Add(MakeButton(Design.Icon("\uE711", "Muted", 11), "Exit reading mode", exit));

            MouseEnter += (_, _) => Highlight();
            MouseLeave += (_, _) => Highlight();
            IsKeyboardFocusWithinChanged += (_, _) => Highlight();
        }

        private static Button MakeButton(TextBlock label, string title, Action run)
        {
            var button = Design.Button(label, title, run);
            button.Width = 24;
            button.MinHeight = button.Height = 22;
            button.Padding = new Thickness(0);
            button.Tag = new CornerRadius(11);
            button.Margin = new Thickness(1, 0, 1, 0);
            button.SetResourceReference(FrameworkElement.FocusVisualStyleProperty, SystemParameters.FocusVisualStyleKey);
            return button;
        }

        internal void Refresh(double size)
        {
            var look = prefs.ArticleLook;
            Design.Apply(this, look == Look.System ? prefs.Look : look);
            if (prefs.ReaderFollowsLook && !row.Children.Contains(rule))
            {
                for (var index = 0; index < looks.Length; index++) row.Children.Insert(index, looks[index].Button);
                row.Children.Insert(looks.Length, rule);
            }
            else if (!prefs.ReaderFollowsLook && row.Children.Contains(rule))
            {
                if (looks.Any(item => item.Button.IsKeyboardFocused)) reset.Focus();
                row.Children.RemoveRange(0, looks.Length + 1);
            }
            foreach (var (option, button) in looks)
            {
                var selected = option == look;
                if (selected) Design.Use(button, Control.BackgroundProperty, "Wash");
                else button.Background = Brushes.Transparent;
                Design.Use((TextBlock)button.Content, TextBlock.ForegroundProperty, selected ? "Ink" : "Muted");
                AutomationProperties.SetItemStatus(button, selected ? "Selected" : "");
            }
            smaller.IsEnabled = size > Reader.MinSize;
            larger.IsEnabled = size < Reader.MaxSize;
            var label = size.ToString("0.#", CultureInfo.CurrentCulture);
            ((TextBlock)reset.Content).Text = label;
            AutomationProperties.SetItemStatus(reset, label);
            Highlight();
        }

        private void Highlight()
        {
            var target = IsMouseOver || IsKeyboardFocusWithin || SystemParameters.HighContrast ? 1 : .55;
            var animate = !prefs.InstantMotion && SystemParameters.ClientAreaAnimation && !SystemParameters.HighContrast;
            if (animate && (double)GetAnimationBaseValue(OpacityProperty) == target) return;
            var previous = Opacity;
            BeginAnimation(OpacityProperty, null);
            Opacity = target;
            if (animate && previous != target)
                BeginAnimation(OpacityProperty, new DoubleAnimation(previous, target, TimeSpan.FromMilliseconds(140))
                {
                    EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut }, FillBehavior = FillBehavior.Stop
                });
        }
    }

    private sealed class ReaderSession(TabPage page, CoreWebView2 core, Uri source, string expected, int generation)
    {
        private int context;
        private double scrollX;
        private double scrollY;
        private Task? closing;
        internal bool Attached => !page.disposed && page.readerGeneration == generation;
        internal bool Current => Attached && page.Core == core && core.Source == expected;

        internal Task Close(bool restoreFocus) => closing ??= RestoreDocument(restoreFocus);

        private async Task RestoreDocument(bool restoreFocus)
        {
            await Task.Yield();
            if (!Attached || page.Core != core) return;

            // A reload restores the site's live document. Its viewport is independent
            // of how far the user scrolled through the reading copy.
            var address = core.Source;
            ulong? reload = null;
            var completed = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            core.NavigationStarting += Starting;
            core.NavigationCompleted += Completed;
            try
            {
                await page.ReloadWithDeveloperMode();
                if (restoreFocus) page.FocusPage();
                if (await completed.Task.WaitAsync(TimeSpan.FromSeconds(9)) && page.Core == core &&
                    page.currentNavigationId == reload && core.Source == address && address == expected)
                {
                    var coordinates = JsonSerializer.Serialize(new[] { scrollX, scrollY });
                    var expectedAddress = JsonSerializer.Serialize(address);
                    await page.Execute($$"""
                        if (location.href === {{expectedAddress}} && !document.getElementById('office-reader'))
                          window.scrollTo({ left: {{coordinates}}[0], top: {{coordinates}}[1], behavior: 'instant' });
                        """);
                }
            }
            catch (Exception error) when (ReaderError(error)) { }
            finally
            {
                core.NavigationStarting -= Starting;
                core.NavigationCompleted -= Completed;
                closing = null;
            }

            void Starting(object? sender, CoreWebView2NavigationStartingEventArgs args)
            {
                if (reload == args.NavigationId) return;
                if (reload == null && args.NavigationKind == CoreWebView2NavigationKind.Reload && args.Uri == address)
                    reload = args.NavigationId;
                else completed.TrySetResult(false);
            }

            void Completed(object? sender, CoreWebView2NavigationCompletedEventArgs args)
            {
                if (reload == args.NavigationId) completed.TrySetResult(args.IsSuccess);
            }
        }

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
            var look = prefs.ArticleLook;
            var size = Reader.TextSize(prefs.ReaderFontSize);
            var script = PageScripts.Reader(look, size);
            var answer = await Invoke($$"""
                function(readerTwin, expected, look, size, scale, typography, browserSheetSelector) {
                  if (location.href !== expected || !document.body) return null;
                  const position = globalThis.searchReaderOriginalScroll || [window.scrollX, window.scrollY];
                  const outcome = (
                    {{script}}
                  );
                  if (outcome !== 'read') return outcome;
                  for (const table of document.querySelectorAll('#office-reader table')) {
                    if (table.parentElement.classList.contains('office-wide')) continue;
                    const wide = document.createElement('div');
                    wide.className = 'office-wide';
                    table.before(wide);
                    wide.append(table);
                  }
                  ({{ApplyStyle}})(look, size, scale);
                  globalThis.searchReaderOriginalScroll = position;
                  return position;
                }
                """, prefs.ReadsTwins ? twin : null, expected, LookName(look), size, size / Reader.DefaultSize,
                Typography, PageScripts.BrowserSheetSelector);
            if (answer.ValueKind != JsonValueKind.Array) return false;
            scrollX = answer[0].GetDouble();
            scrollY = answer[1].GetDouble();
            return true;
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
                var copy = await Render(request, address, result.GetProperty("type").GetString(), result.GetProperty("text").GetString());
                if (copy != null) return copy;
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

        // Keep the release proportions at 18px and scale the whole type hierarchy together.
        private const string Typography = """
            #office-reader { overflow-wrap: anywhere; --office-reader-sans: "SF Pro Text", "SF Pro", "Segoe UI", system-ui, sans-serif }
            #office-reader :is(h1, h2, h3, h4, h5, h6, .office-from, .office-above, figcaption, table, .office-part) {
              font-family: var(--office-reader-sans);
              font-size: calc(var(--office-reader-base) * var(--office-reader-scale, 1));
            }
            #office-reader h1 { --office-reader-base: 30px }
            #office-reader :is(h2, h3) { --office-reader-base: 20px }
            #office-reader :is(h4, h5, h6, .office-part) { --office-reader-base: 16px }
            #office-reader .office-from { --office-reader-base: 12px }
            #office-reader figcaption { --office-reader-base: 13px }
            #office-reader .office-above { --office-reader-base: 14px }
            #office-reader table { --office-reader-base: 15px; overflow-wrap: normal }
            #office-reader :is(pre, code, kbd) {
              font-family: Consolas, ui-monospace, monospace;
              font-size: calc(14px * var(--office-reader-scale, 1));
            }
            """;

        private const string ApplyStyle = """
            function(look, size, scale) {
              const article = document.getElementById('office-reader');
              if (!article) return;
              if (look === 'system') document.documentElement.removeAttribute('data-office-look');
              else document.documentElement.setAttribute('data-office-look', look);
              article.style.fontSize = size + 'px';
              article.style.setProperty('--office-reader-scale', scale);
            }
            """;

        private static string LookName(Look look) => look.ToString().ToLowerInvariant();

        internal async Task Apply(Look look, double size)
        {
            try
            {
                await Invoke(ApplyStyle, LookName(look), size, size / Reader.DefaultSize);
            }
            catch (Exception error) when (ReaderError(error)) { }
        }
    }
}

internal sealed partial class BrowserWindow
{
    internal void RefreshArticleFind(TabPage page)
    {
        if (page != (peek ?? ActivePage) || string.IsNullOrWhiteSpace(findTerm)) return;
        ResetSearch();
        _ = FindText();
    }

    internal void RefreshVisibleArticles()
    {
        foreach (var page in web.Values) page.RefreshReader();
        peek?.RefreshReader();
    }
}
