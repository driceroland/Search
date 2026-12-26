using System.Globalization;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal void TranslatePage()
    {
        if ((peek ?? ActivePage) is { } page) _ = page.ToggleTranslation();
    }
}

internal sealed partial class WpfSettings
{
    internal void AddTranslationSettings(string query, Func<string, bool> found)
    {
        var target = TranslationLanguage.Code(Prefs.TranslateTarget) ?? "";
        const string title = "Translation language";
        if (found(title + " translate target translate.target"))
        {
            var languages = CultureInfo.GetCultures(CultureTypes.NeutralCultures)
                .Select(culture => TranslationLanguage.Code(culture.Name))
                .Concat([target, "zh-Hans", "zh-Hant"]).OfType<string>().Where(code => code.Length != 0).Distinct()
                .OrderBy(TranslationLanguage.Name, StringComparer.CurrentCulture);
            var options = new[] { "" }.Concat(languages).Select<string, (string, Action?)>(code =>
                (Label(code), () => { Prefs.TranslateTarget = code; Changed(); Render(); }));
            Row(title, Picker(title, Label(target), options));
        }
        if (query.Length > 0 && found("translate pages on this device language offline local privacy note.translate"))
        {
            var hint = Design.Text("Right-click a page and choose Translate Page. Translation uses the language models already available on this device.", "Muted");
            hint.TextWrapping = TextWrapping.Wrap;
            hint.MaxWidth = 325;
            Row("Translate pages on this device", hint);
        }

        static string Label(string code) => code.Length == 0 ? "System Default" : TranslationLanguage.Name(code);
    }
}

internal sealed partial class TabPage
{
    private DocumentTranslation? translation;
    private Border? translationNotice;
    private bool endingTranslation;
    private long translationDocument;

    internal TranslationMark? TranslationStatus { get; private set; }
    internal Func<string, string, string[], CancellationToken, Task<string[]>>? TranslationTestEngine { get; set; }

    internal void InstallTranslationMenu(CoreWebView2 core)
    {
        core.SourceChanged += (_, args) => { if (args.IsNewDocument) DiscardTranslation(); };
        core.ProcessFailed += (_, args) =>
        {
            if (args.ProcessFailedKind is CoreWebView2ProcessFailedKind.RenderProcessExited or CoreWebView2ProcessFailedKind.BrowserProcessExited)
                DiscardTranslation();
        };
        core.ContextMenuRequested += (_, args) =>
        {
            if (disposed || !CanTranslate || args.ContextMenuTarget.Kind != CoreWebView2ContextMenuTargetKind.Page) return;
            var target = TranslationLanguage.Target(app.Prefs.TranslateTarget, CultureInfo.CurrentUICulture.Name);
            var label = translation is not null && TranslationStatus is { Phase: not TranslationPhase.Failed } status
                ? status.Action : $"Translate Page to {TranslationLanguage.Name(target)}";
            var action = core.Environment.CreateContextMenuItem(label, null, CoreWebView2ContextMenuItemKind.Command);
            var document = translationDocument;
            action.CustomItemSelected += (_, _) => owner.Dispatcher.BeginInvoke(() =>
            {
                if (!disposed && translationDocument == document) _ = ToggleTranslation();
            });
            var reload = args.MenuItems.FirstOrDefault(item => item.Name == "reload");
            args.MenuItems.Insert(reload is null ? 0 : args.MenuItems.IndexOf(reload) + 1, action);
        };
    }

    private bool CanTranslate => !Loading && Core is { IsSuspended: false } && Source is { Scheme: "http" or "https" or "file" };

    internal Task ToggleTranslation()
    {
        if (disposed || endingTranslation) return Task.CompletedTask;
        if (translation is { } previous) return EndTranslation(previous);
        if (!CanTranslate || Core is not { } core) return Task.CompletedTask;
        var target = TranslationLanguage.Target(app.Prefs.TranslateTarget, CultureInfo.CurrentUICulture.Name);
        var substitute = app.IsTest && Source?.IsLoopback == true ? TranslationTestEngine : null;
        var run = new DocumentTranslation(core, target, substitute);
        translation = run;
        SetTranslationNotice(new(target, TranslationPhase.Working));
        _ = TranslateDocument(run);
        return Task.CompletedTask;
    }

    private async Task TranslateDocument(DocumentTranslation run)
    {
        try
        {
            await run.Run(mark => { if (translation == run) SetTranslationNotice(mark); });
        }
        catch (OperationCanceledException) when (run.Stopped) { }
        catch (Exception error) when (DocumentTranslation.Disconnected(error) || error is TranslationFailure)
        {
            if (translation != run || run.Stopped) return;
            var message = error is TranslationFailure ? error.Message : "Search couldn't translate this page on this device.";
            await EndTranslation(run, new(run.Target, TranslationPhase.Failed, run.Source, message));
        }
        finally { run.Dispose(); }
    }

    private async Task EndTranslation(DocumentTranslation run, TranslationMark? failure = null)
    {
        var document = translationDocument;
        translation = null;
        endingTranslation = true;
        run.Stop();
        try { await run.Restore(); }
        finally
        {
            if (translationDocument == document)
            {
                endingTranslation = false;
                SetTranslationNotice(failure);
            }
        }
    }

    internal void DiscardTranslation()
    {
        translationDocument++;
        endingTranslation = false;
        var run = translation;
        translation = null;
        if (run is not null)
        {
            run.Stop();
            _ = run.Restore();
        }
        SetTranslationNotice(null);
    }

    private void SetTranslationNotice(TranslationMark? mark)
    {
        TranslationStatus = mark;
        if (translationNotice is not null) container.Children.Remove(translationNotice);
        translationNotice = null;
        if (mark is null) return;

        var actions = new StackPanel();
        var heading = Design.Text(mark.Heading, "Ink", 12);
        heading.TextWrapping = TextWrapping.Wrap;
        heading.Margin = new Thickness(0, 0, 0, 5);
        actions.Children.Add(heading);
        var button = Design.Button(mark.Action, mark.Action, () =>
        {
            if (mark.Phase == TranslationPhase.Failed) SetTranslationNotice(null);
            else _ = ToggleTranslation();
        }, "Tile");
        button.HorizontalAlignment = HorizontalAlignment.Right;
        actions.Children.Add(button);
        translationNotice = new Border
        {
            Child = actions, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(8),
            HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top,
            Margin = new Thickness(12), Padding = new Thickness(12, 8, 12, 8), MaxWidth = 330
        };
        Design.Use(translationNotice, Border.BackgroundProperty, "Ground");
        Design.Use(translationNotice, Border.BorderBrushProperty, "Hairline");
        container.Children.Add(translationNotice);
    }
}

internal sealed class TranslationFailure(string message) : Exception(message);

internal sealed partial class DocumentTranslation(CoreWebView2 core, string target,
    Func<string, string, string[], CancellationToken, Task<string[]>>? substitute) : IDisposable
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private readonly CancellationTokenSource cancellation = new();
    private readonly string key = "Search.Translate." + Guid.NewGuid().ToString("N");
    private readonly Dictionary<Frame, WorldContext> worlds = new();
    private readonly Dictionary<string, string> frameSessions = new();
    private readonly Dictionary<string, string> availability = new();
    private readonly TranslationBatch batch = new();
    private bool stopped;

    internal string Target => target;
    internal string? Source { get; private set; }
    internal bool Stopped => stopped;

    internal void Stop()
    {
        if (stopped) return;
        stopped = true;
        cancellation.Cancel();
    }

    public void Dispose() => cancellation.Dispose();

    internal static bool Disconnected(Exception error) => error is InvalidOperationException or ArgumentException or COMException
        or JsonException or KeyNotFoundException or TimeoutException;

    private async Task<JsonElement> Call(string method, object args, string? session = null)
    {
        var json = JsonSerializer.Serialize(args);
        var reply = session is null ? await core.CallDevToolsProtocolMethodAsync(method, json) :
            await core.CallDevToolsProtocolMethodForSessionAsync(session, method, json);
        using var parsed = JsonDocument.Parse(reply);
        return parsed.RootElement.Clone();
    }

    private async Task<T?> Invoke<T>(WorldContext world, string method, object? argument = null, CancellationToken token = default)
    {
        token.ThrowIfCancellationRequested();
        var slot = "globalThis[" + JsonSerializer.Serialize(key) + "]";
        var function = method == "restore" ? $"function() {{ const run = {slot}; delete {slot}; return run?.restore(); }}" :
            $"function(arg) {{ return {slot}?.{method}(arg); }}";
        var value = await Call("Runtime.callFunctionOn", new
        {
            executionContextId = world.Id, functionDeclaration = function,
            arguments = new[] { new { value = argument } }, awaitPromise = true, returnByValue = true, userGesture = false
        }, world.Session).WaitAsync(TimeSpan.FromSeconds(25), token);
        token.ThrowIfCancellationRequested();
        if (value.TryGetProperty("exceptionDetails", out _)) throw new InvalidOperationException("The isolated translation operation failed.");
        return value.TryGetProperty("result", out var result) && result.TryGetProperty("value", out var output)
            ? output.Deserialize<T>(Json) : default;
    }

    private async Task<WorldContext> World(Frame frame, CancellationToken token)
    {
        if (worlds.TryGetValue(frame, out var existing)) return existing;
        var created = await Call("Page.createIsolatedWorld", new { frameId = frame.Id, worldName = "Search.Translate" }, frame.Session)
            .WaitAsync(TimeSpan.FromSeconds(10), token);
        var world = new WorldContext(created.GetProperty("executionContextId").GetInt32(), frame.Session);
        token.ThrowIfCancellationRequested();
        worlds.Add(frame, world);
        var setup = await Call("Runtime.evaluate", new { contextId = world.Id, expression = "globalThis[" + JsonSerializer.Serialize(key) + "] = " + Script }, world.Session)
            .WaitAsync(TimeSpan.FromSeconds(10), token);
        token.ThrowIfCancellationRequested();
        if (setup.TryGetProperty("exceptionDetails", out _) || !setup.TryGetProperty("result", out _))
            throw new InvalidOperationException("The isolated translation script could not be installed.");
        return world;
    }

    internal async Task Restore()
    {
        foreach (var world in worlds.Values.ToArray())
        {
            try { await Invoke<int>(world, "restore"); }
            catch (Exception error) when (Disconnected(error)) { }
        }
        foreach (var session in frameSessions.Values.ToArray()) await Detach(session);
        frameSessions.Clear();
    }

    internal async Task Run(Action<TranslationMark> show)
    {
        var token = cancellation.Token;
        var frames = await Frames(token);
        var main = await World(frames[0], token);
        var first = await Read(main, token);
        var initial = new List<(WorldContext World, PageWords Words)> { (main, first) };
        if (first.Units.Length == 0)
        {
            foreach (var frame in frames.Skip(1))
            {
                try
                {
                    var world = await World(frame, token);
                    initial.Add((world, await Read(world, token)));
                }
                catch (Exception error) when (Disconnected(error)) { worlds.Remove(frame); }
            }
            if (initial.All(item => item.Words.Units.Length == 0))
                throw new TranslationFailure("Search couldn't find any text to translate on this page.");
        }
        var hint = initial.Select(item => TranslationLanguage.Code(item.Words.Hint)).FirstOrDefault(code => code is not null);
        var lines = initial.SelectMany(item => item.Words.Units).Select(unit => unit.Plain);
        var sample = string.Join('\n', lines);
        var detected = await Detect(main, [sample[..Math.Min(sample.Length, 4000)]], token);
        Source = Confident(detected.FirstOrDefault(), hint is null ? .35 : .5) ?? hint;
        if (Source is null)
        {
            if (substitute is null && !await Invoke<bool>(main, "supported", token: token)) throw new TranslationFailure(Unavailable);
            throw new TranslationFailure("Search couldn't tell which language this page is in.");
        }
        if (!TranslationLanguage.Same(Source, target)) await CanTranslate(main, Source, required: true, token);

        show(new(target, TranslationPhase.Working, Source));
        var applied = 0;
        foreach (var (world, snapshot) in initial)
        {
            var words = snapshot;
            while (true)
            {
                applied += await Process(main, world, words, token);
                if (!words.More) break;
                words = await Read(world, token);
            }
        }
        foreach (var frame in frames.Skip(1)) applied += await ProcessFrame(main, frame, token);
        if (applied == 0)
        {
            if (TranslationLanguage.Same(Source, target))
                throw new TranslationFailure($"This page is already in {TranslationLanguage.Name(target)}.");
            throw new TranslationFailure("Search couldn't translate the text on this page.");
        }
        show(new(target, TranslationPhase.Done, Source));
        while (true)
        {
            await Task.Delay(750, token);
            if (core.IsSuspended) continue;
            frames = await Frames(token);
            foreach (var gone in worlds.Keys.Except(frames).ToArray()) worlds.Remove(gone);
            foreach (var frame in frames) await ProcessFrame(main, frame, token);
        }
    }

    private async Task<List<Frame>> Frames(CancellationToken token)
    {
        var frames = new List<Frame>();
        await ReadTree(null);
        if (frames.Count == 0) throw new TranslationFailure("Search couldn't read this page.");
        var remaining = await IframeTargets(token);
        var visited = new HashSet<string>();
        // Target discovery can include other tabs. Only attach to descendants of this tab's frame tree.
        for (var index = 0; index < frames.Count; index++)
        {
            var parent = frames[index].Id;
            foreach (var (id, _) in remaining.Where(target => target.Parent == parent))
            {
                if (!visited.Add(id)) continue;
                try
                {
                    if (!frameSessions.TryGetValue(id, out var session))
                    {
                        var attached = await Call("Target.attachToTarget", new { targetId = id, flatten = true })
                            .WaitAsync(TimeSpan.FromSeconds(5));
                        session = attached.GetProperty("sessionId").GetString() ?? throw new InvalidOperationException();
                        if (token.IsCancellationRequested) { await Detach(session); token.ThrowIfCancellationRequested(); }
                        frameSessions.Add(id, session);
                    }
                    await ReadTree(session);
                }
                catch (Exception error) when (Disconnected(error))
                {
                    if (frameSessions.Remove(id, out var lost)) await Detach(lost);
                }
            }
        }
        foreach (var (id, session) in frameSessions.Where(item => !visited.Contains(item.Key)).ToArray())
        {
            frameSessions.Remove(id);
            await Detach(session);
        }
        return frames;

        async Task ReadTree(string? session)
        {
            var reply = await Call("Page.getFrameTree", new { }, session).WaitAsync(TimeSpan.FromSeconds(5), token);
            Add(reply.GetProperty("frameTree"), session);
        }

        void Add(JsonElement tree, string? session)
        {
            if (tree.GetProperty("frame").GetProperty("id").GetString() is { } frame) frames.Add(new(frame, session));
            if (tree.TryGetProperty("childFrames", out var children))
                foreach (var child in children.EnumerateArray()) Add(child, session);
        }
    }

    private async Task<List<(string Id, string Parent)>> IframeTargets(CancellationToken token)
    {
        var targets = new List<(string, string)>();
        try
        {
            var reply = await Call("Target.getTargets", new { }).WaitAsync(TimeSpan.FromSeconds(5), token);
            foreach (var info in reply.GetProperty("targetInfos").EnumerateArray())
            {
                if (info.GetProperty("type").GetString() == "iframe" &&
                    info.TryGetProperty("parentFrameId", out var parent) && parent.GetString() is { } parentFrame &&
                    info.GetProperty("targetId").GetString() is { } id)
                    targets.Add((id, parentFrame));
            }
        }
        catch (Exception error) when (Disconnected(error)) { }
        return targets;
    }

    private async Task Detach(string session)
    {
        try { await Call("Target.detachFromTarget", new { sessionId = session }).WaitAsync(TimeSpan.FromSeconds(5)); }
        catch (Exception error) when (Disconnected(error)) { }
    }

    private async Task<int> ProcessFrame(WorldContext main, Frame frameId, CancellationToken token)
    {
        var applied = 0;
        try
        {
            var frame = await World(frameId, token);
            PageWords words;
            do
            {
                words = await Read(frame, token);
                applied += await Process(main, frame, words, token);
            } while (words.More);
        }
        catch (Exception error) when (Disconnected(error) &&
            (!worlds.TryGetValue(frameId, out var frame) || frame != main)) { worlds.Remove(frameId); }
        return applied;
    }

    private async Task<PageWords> Read(WorldContext frame, CancellationToken token) =>
        await Invoke<PageWords>(frame, "collect", token: token) ?? throw new InvalidOperationException("The page was replaced.");

    private async Task<int> Process(WorldContext main, WorldContext frame, PageWords words, CancellationToken token)
    {
        if (words.Units.Length == 0) return 0;
        var lines = words.Units.Select(unit => unit.Plain.Length >= 40 ? unit.Plain : "").ToArray();
        var languages = await Detect(main, lines, token);
        var fallback = (frame == main ? Source : TranslationLanguage.Code(words.Hint) ?? Source)!;
        var groups = words.Units.Select((unit, index) => (Unit: unit,
            Language: Confident(languages.ElementAtOrDefault(index), .8) ?? TranslationLanguage.Code(unit.Lang) ?? fallback))
            .GroupBy(item => item.Language);
        var translated = new Dictionary<int, string[]>();
        foreach (var group in groups)
        {
            if (TranslationLanguage.Same(group.Key, target) || !await CanTranslate(main, group.Key, required: false, token)) continue;
            var changes = await batch.Translate(group.Key, group.Select(item => item.Unit).ToArray(), async (texts, cancel) =>
            {
                if (substitute is not null) return await substitute(group.Key, target, texts, cancel);
                return await Invoke<string[]>(main, "translate", new { source = group.Key, texts }, cancel)
                    ?? throw new TranslationFailure("The on-device translator stopped responding.");
            }, token);
            foreach (var (id, parts) in changes) translated.Add(id, parts);
        }
        return await Invoke<int>(frame, "apply", translated, token);
    }

    private const string Unavailable = "On-device translation is unavailable in this WebView2 runtime or on this page.";

    private async Task<bool> CanTranslate(WorldContext main, string source, bool required, CancellationToken token)
    {
        if (substitute is not null) return true;
        if (!availability.TryGetValue(source, out var state))
        {
            state = await Invoke<string>(main, "open", new { source, target }, token) ?? "unavailable";
            availability.Add(source, state);
        }
        if (state == "available") return true;
        if (!required) return false;
        var pair = $"{TranslationLanguage.Name(source)} to {TranslationLanguage.Name(target)}";
        throw new TranslationFailure(state switch
        {
            "missing" => Unavailable,
            "downloadable" or "downloading" => $"The on-device model for {pair} isn’t ready on this device.",
            "error" => $"Search couldn't start the on-device model for {pair}.",
            _ => $"{pair} is unavailable for on-device translation."
        });
    }

    private async Task<LanguageGuess?[]> Detect(WorldContext main, string[] texts, CancellationToken token) =>
        substitute is not null || !texts.Any(text => text.Length > 0) ? [] :
        await Invoke<LanguageGuess?[]>(main, "detect", texts, token) ?? [];

    private static string? Confident(LanguageGuess? guess, double minimum) =>
        guess is { } result && result.Confidence >= minimum ? TranslationLanguage.Code(result.DetectedLanguage) : null;

    private sealed record PageWords(string? Hint, TranslationUnit[] Units, bool More);
    private sealed record LanguageGuess(string DetectedLanguage, double Confidence);
    private readonly record struct Frame(string Id, string? Session);
    private readonly record struct WorldContext(int Id, string? Session);
}

internal sealed partial class DocumentTranslation
{
    // CDP runs this in Search's own world. Site scripts cannot replace the Translator,
    // intercept its arguments or call the DOM helpers from the page's global scope.
    private const string Script = """
        (() => {
          const skip = new Set('script style noscript textarea input select option code pre kbd samp var svg math canvas template iframe frame object embed video audio head'.split(' '));
          const inline = new Set('a abbr b bdi bdo big cite data del dfn em font i ins label mark nobr q s small span strike strong sub sup time tt u img wbr code kbd samp var'.split(' '));
          const fixedTags = new Set(['code', 'kbd', 'samp', 'var']);
          const attributes = ['title', 'alt', 'placeholder', 'aria-label'];
          const letters = /\p{L}/u;
          const records = new WeakMap();
          const changed = new Set();
          const watched = new WeakSet();
          const sessions = new Map();
          const controller = new AbortController();
          const active = new Map();
          let queue = [], next = 0, dirty = true, first = true, detector;

          function get(node, attr) { return attr ? node.getAttribute(attr) : node.nodeValue; }
          function set(node, attr, value) { if (attr) node.setAttribute(attr, value); else node.nodeValue = value; }
          function blocked(el) {
            const edit = el.getAttribute('contenteditable');
            return el.getAttribute('translate')?.toLowerCase() === 'no' || el.classList.contains('notranslate') ||
              (edit !== null && edit.toLowerCase() !== 'false');
          }
          function writable({node, attr, title}) {
            if (!node.isConnected || document.designMode.toLowerCase() === 'on') return false;
            let el = attr ? node : node.parentElement ?? node.parentNode;
            if (attr && skip.has(el.localName) && !['input', 'textarea'].includes(el.localName)) return false;
            if (attr) {
              if (blocked(el)) return false;
              el = el.parentNode;
            }
            if (title && el?.localName === 'title' && el.parentElement === document.head) el = document.documentElement;
            for (; el; el = el.parentNode ?? el.host) {
              if (el.nodeType === 1 && (skip.has(el.localName) || blocked(el))) return false;
            }
            return true;
          }
          function candidate(node, attr, title = false) {
            const value = get(node, attr);
            if (!value || !letters.test(value)) return null;
            let props = records.get(node);
            if (!props) records.set(node, props = new Map());
            let rec = props.get(attr);
            if (rec && (value === rec.ours || rec.ours === undefined && value === rec.original)) return null;
            if (rec) changed.delete(rec);
            props.set(attr, rec = {node, attr, original: value, title});
            return {text: value, rec};
          }
          function restoreOne(rec) {
            if (get(rec.node, rec.attr) === rec.ours) set(rec.node, rec.attr, rec.original);
          }
          const observer = new MutationObserver(list => {
            if (list.some(change => {
              if (change.type === 'childList') return true;
              const attr = change.attributeName || '';
              const rec = records.get(change.target)?.get(attr);
              return !rec || rec.ours !== get(change.target, attr);
            })) dirty = true;
          });
          function leave(event) { if (event.isTrusted) restore(); }
          function restore() {
            if (controller.signal.aborted) return 0;
            controller.abort();
            removeEventListener('pagehide', leave);
            observer.disconnect();
            for (const rec of changed) restoreOne(rec);
            for (const session of sessions.values()) session.destroy();
            detector?.destroy();
            sessions.clear();
            changed.clear();
            active.clear();
            queue = [];
            return 0;
          }
          addEventListener('pagehide', leave);
          function watch(root) {
            if (watched.has(root)) return;
            watched.add(root);
            observer.observe(root, {subtree: true, childList: true, characterData: true, attributes: true,
              attributeFilter: [...attributes, 'translate', 'class', 'lang', 'contenteditable']});
          }

          function scan() {
            watch(document);
            if (document.designMode.toLowerCase() === 'on' || blocked(document.documentElement)) return [];
            for (const rec of changed) {
              if (!rec.node.isConnected) { restoreOne(rec); changed.delete(rec); }
            }
            const units = [];
            let line;
            function close() {
              if (line?.recs.some(Boolean)) units.push(line);
              line = null;
            }
            function part({text, rec}, at, lang) {
              if (line && (line.lang !== lang || line.parts.length >= 16 || line.length + text.length > 1500)) close();
              if (!line) line = {parts: [], gaps: [], recs: [], at, lang, length: 0, space: false};
              line.gaps.push(line.parts.length > 0 && (line.space || /^\s/.test(text)));
              line.parts.push(text.trim());
              line.recs.push(rec);
              line.space = /\s$/.test(text);
              line.length += text.length;
            }
            function label(el, attr, lang) {
              if (attr === 'alt' && !['img', 'area', 'input'].includes(el.localName)) return;
              if (attr === 'placeholder' && !['input', 'textarea'].includes(el.localName)) return;
              const match = candidate(el, attr);
              if (match) units.push({parts: [match.text.trim()], gaps: [false], recs: [match.rec], at: el, lang});
            }
            function walk(root, inherited = null) {
              // Explicit entry/exit work avoids recursion over deeply nested page markup.
              const stack = [[root, inherited]];
              while (stack.length) {
                const [node, from] = stack.pop();
                if (!node) { close(); continue; }
                if (node.nodeType === 3) {
                  const text = node.nodeValue;
                  if (!text.trim()) { if (line) line.space = true; continue; }
                  const match = letters.test(text) ? candidate(node, '') : {text};
                  if (match) part(match, node.parentElement, from); else close();
                  continue;
                }
                if (node.nodeType !== 1 && node.nodeType !== 11) continue;
                const el = node.nodeType === 1 ? node : null;
                const tag = el?.localName;
                const lang = el?.getAttribute('lang') || from;
                if (el && blocked(el)) { close(); continue; }
                if (el && (!skip.has(tag) || tag === 'input' || tag === 'textarea'))
                  for (const attr of attributes) if (el.hasAttribute(attr)) label(el, attr, lang);
                if (tag === 'br') { close(); continue; }
                if (fixedTags.has(tag)) {
                  if (el.textContent.trim()) part({text: el.textContent}, el, lang);
                  continue;
                }
                if (skip.has(tag)) { close(); continue; }
                if (!inline.has(tag) || lang !== from) {
                  close();
                  stack.push([null, null]);
                }
                for (let child = node.lastChild; child; child = child.previousSibling) stack.push([child, lang]);
                if (el?.shadowRoot) {
                  watch(el.shadowRoot);
                  stack.push([el.shadowRoot, lang]);
                }
              }
              close();
            }

            const title = document.querySelector('head title')?.firstChild;
            if (window === window.top && title?.nodeType === 3) {
              const match = candidate(title, '', true);
              if (match) part(match, title.parentElement, null);
              close();
            }
            if (document.body) walk(document.body);
            const order = units.map(unit => {
              const rect = unit.at?.getBoundingClientRect();
              if (!rect || (!rect.width && !rect.height)) return 1e9;
              return rect.bottom < 0 ? 1e7 - rect.bottom : rect.top;
            });
            return units.map((_, i) => i).sort((a, b) => order[a] - order[b]).map(i => units[i]);
          }

          return {
            supported() { return typeof Translator !== 'undefined'; },
            collect() {
              const hint = document.documentElement?.lang || '';
              if (controller.signal.aborted) return {hint, units: [], more: false};
              if (!queue.length && dirty) {
                dirty = false;
                queue = scan();
                next = 0;
              }
              const units = [];
              let size = 0;
              while (next < queue.length && units.length < (first ? 24 : 96) && size < (first ? 3000 : 12000)) {
                const item = queue[next++];
                const id = next;
                active.set(id, item.recs);
                units.push({id, parts: item.parts, gaps: item.gaps, fixed: item.recs.map(rec => !rec), lang: item.lang});
                size += item.parts.reduce((sum, text) => sum + text.length, 0);
              }
              first = false;
              const more = next < queue.length;
              if (!more) queue = [];
              return {hint, units, more};
            },
            apply(values) {
              if (controller.signal.aborted) return 0;
              let count = 0;
              for (const [id, recs] of active) {
                const parts = values[id];
                if (!parts) continue;
                for (let i = 0; i < recs.length; i++) {
                  const rec = recs[i], text = parts[i];
                  if (!rec || !text?.trim()) continue;
                  if (!writable(rec) || get(rec.node, rec.attr) !== rec.original) {
                    records.get(rec.node)?.delete(rec.attr);
                    continue;
                  }
                  rec.ours = rec.original.match(/^\s*/)[0] + text.trim() + rec.original.match(/\s*$/)[0];
                  if (rec.ours !== rec.original) {
                    set(rec.node, rec.attr, rec.ours);
                    changed.add(rec);
                  }
                  count++;
                }
              }
              active.clear();
              return count;
            },
            async open({source, target}) {
              if (typeof Translator === 'undefined') return 'missing';
              const pair = {sourceLanguage: source, targetLanguage: target};
              try {
                const availability = await Translator.availability(pair);
                if (availability !== 'available') return availability;
                controller.signal.throwIfAborted();
                const session = await Translator.create({...pair, signal: controller.signal});
                if (controller.signal.aborted) { session.destroy(); return 'error'; }
                sessions.set(source, session);
                return 'available';
              } catch {
                return 'error';
              }
            },
            async translate({source, texts}) {
              const session = sessions.get(source);
              const output = [];
              for (const text of texts) {
                controller.signal.throwIfAborted();
                output.push(await session.translate(text, {signal: controller.signal}));
              }
              return output;
            },
            async detect(texts) {
              if (typeof LanguageDetector === 'undefined' || detector === null) return [];
              try {
                if (!detector && await LanguageDetector.availability() === 'available') {
                  controller.signal.throwIfAborted();
                  detector = await LanguageDetector.create({signal: controller.signal});
                  if (controller.signal.aborted) { detector.destroy(); return []; }
                }
                if (!detector) { detector = null; return []; }
                const guesses = [];
                for (const text of texts) {
                  controller.signal.throwIfAborted();
                  guesses.push(text ? (await detector.detect(text, {signal: controller.signal}))[0] ?? null : null);
                }
                return guesses;
              } catch {
                detector = null;
                return [];
              }
            },
            restore
          };
        })()
        """;
}
