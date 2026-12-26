using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class App
{
    // Neither the pause nor measurements of visited sites belong in preferences.
    internal bool DuskPaused { get; private set; }
    internal Dictionary<string, bool> DuskSeen { get; } = new(StringComparer.OrdinalIgnoreCase);

    internal void PauseDusk()
    {
        if (!Prefs.DarkenPages) return;
        DuskPaused = !DuskPaused;
        RefreshDuskPages();
    }

    internal void RefreshDuskPages()
    {
        foreach (var window in windows.ToArray()) window.RefreshDuskPages();
    }
}

internal sealed partial class BrowserWindow
{
    internal void RefreshDuskPages()
    {
        foreach (var page in web.Values) page.RefreshDusk();
        foreach (var page in peekStacks.Values.SelectMany(stack => stack)) page.RefreshDusk();
        peek?.RefreshDusk();
    }
}

internal sealed partial class TabPage
{
    private sealed record DuskOptions(string Host, bool? Choice, bool Glass);
    private DuskOptions? duskOptions;
    private readonly Dictionary<string, int> duskContexts = [];
    private bool? duskNative, privateDusk;
    private Task? duskBinding;
    private int? duskTop;
    private int duskFrameRevision;
    private int duskGeneration;
    internal bool DuskShown { get; private set; }
    internal string DuskMode { get; private set; } = "none";

    internal static string? DuskHost(Uri? url)
    {
        if (url is not { IsAbsoluteUri: true, Scheme: "https" or "http" }) return null;
        var name = url.IdnHost.ToLowerInvariant();
        return name.StartsWith("www.", StringComparison.Ordinal) ? name[4..] : name;
    }

    internal bool CanDusk => app.Prefs.DarkenPages && !app.DuskPaused && !Reading && !SystemParameters.HighContrast &&
        Design.IsDark(app.Prefs.Look) && DuskHost(Source) is { Length: > 0 };

    internal void ToggleDusk()
    {
        if (!CanDusk || DuskHost(Source) is not { } host) return;
        var next = !DuskShown;
        if (Tab.Private)
        {
            privateDusk = next;
            RefreshDusk();
            return;
        }
        var measured = host != "docs.google.com" && duskNative != true;
        var choices = app.Prefs.DuskSites;
        if (next == measured) choices.Remove(host);
        else choices[host] = next;
        app.Dirty();
        app.RefreshDuskPages();
    }

    private void ResetDusk()
    {
        duskGeneration++;
        duskContexts.Clear();
        duskTop = null;
        duskOptions = null;
        duskNative = privateDusk = null;
        DuskShown = false;
        DuskMode = "none";
    }

    // WebView2 raises ContentLoading before DOMContentLoaded. A familiar
    // site can start as soon as the root exists, without measuring a blank frame.
    internal void StartKnownDusk()
    {
        if (Tab.Private || !CanDusk || DuskHost(Source) is not { } host) return;
        if (app.Prefs.DuskSites.GetValueOrDefault(host) ||
            app.DuskSeen.TryGetValue(host, out var native) && !native) RefreshDusk();
    }

    internal void RefreshDusk(bool again = false)
    {
        if (disposed || Core is not { } core) return;
        var host = DuskHost(Source);
        bool? choice = Tab.Private ? privateDusk : host != null && app.Prefs.DuskSites.TryGetValue(host, out var saved) ? saved : null;
        var next = CanDusk && host != null && choice != false &&
            (host != "docs.google.com" || choice == true) ? new DuskOptions(host, choice, owner.PagesOnGlass) : null;
        if (next == duskOptions && (!again || next == null)) return;
        duskOptions = next;
        _ = ApplyDusk(core, next, ++duskGeneration, again);
    }

    private static bool DuskError(Exception error) => error is InvalidOperationException or COMException or
        JsonException or KeyNotFoundException or ArgumentException or IOException or NotSupportedException;

    // As in the release, measure an unknown page from outside it first. The
    // image stays in memory. A dark page gets no injected sheet or observer.
    private static async Task<bool?> MeasureDusk(CoreWebView2 core)
    {
        using var buffer = new MemoryStream();
        try
        {
            await core.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Jpeg, buffer);
            buffer.Position = 0;
            var image = new BitmapImage();
            image.BeginInit();
            image.DecodePixelWidth = 48;
            image.StreamSource = buffer;
            image.CacheOption = BitmapCacheOption.OnLoad;
            image.EndInit();
            var source = new FormatConvertedBitmap(image, PixelFormats.Bgr32, null, 0);
            var count = source.PixelWidth * source.PixelHeight;
            if (count == 0) return null;
            var pixels = new byte[4 * count];
            source.CopyPixels(pixels, source.PixelWidth * 4, 0);
            var bright = 0;
            for (var i = 0; i < pixels.Length; i += 4)
                if (.2126 * Linear(pixels[i + 2]) + .7152 * Linear(pixels[i + 1]) + .0722 * Linear(pixels[i]) > .35)
                    bright++;
            return bright * 2 < count;
        }
        catch (Exception error) when (DuskError(error) || error is FormatException) { return null; }

        static double Linear(byte channel)
        {
            var c = channel / 255d;
            return c <= .04045 ? c / 12.92 : Math.Pow((c + .055) / 1.055, 2.4);
        }
    }

    // A site may change its theme after the first paint. Only the isolated
    // world's top frame may report a measurement for the current host.
    private async Task BindDusk(CoreWebView2 core)
    {
        try
        {
            await core.CallDevToolsProtocolMethodAsync("Runtime.addBinding",
                """{"name":"searchDuskState","executionContextName":"Search.Dusk"}""");
            if (disposed || Core != core) return;
            core.GetDevToolsProtocolEventReceiver("Runtime.bindingCalled").DevToolsProtocolEventReceived += (_, args) =>
            {
                if (disposed || Core != core || duskTop == null || duskOptions is not { } options) return;
                try
                {
                    using var call = JsonDocument.Parse(args.ParameterObjectAsJson);
                    var root = call.RootElement;
                    if (root.GetProperty("name").GetString() != "searchDuskState" ||
                        root.GetProperty("executionContextId").GetInt32() != duskTop ||
                        DuskHost(Source) != options.Host) return;
                    using var message = JsonDocument.Parse(root.GetProperty("payload").GetString()!);
                    var state = message.RootElement;
                    if (state.GetProperty("known").GetBoolean())
                    {
                        duskNative = state.GetProperty("dark").GetBoolean();
                        if (!Tab.Private) app.DuskSeen[options.Host] = duskNative.Value;
                    }
                    var shown = state.GetProperty("on").GetBoolean();
                    if (shown == DuskShown) return;
                    DuskShown = shown;
                    UpdateDuskFrames();
                }
                catch (Exception error) when (DuskError(error)) { }
            };
        }
        catch (Exception error) when (DuskError(error)) { }
    }

    private async void UpdateDuskFrames()
    {
        if (duskOptions == null || disposed) return;
        var revision = ++duskFrameRevision;
        var generation = duskGeneration;
        await Task.Delay(75);
        if (disposed || revision != duskFrameRevision || generation != duskGeneration ||
            duskOptions == null || Core is not { } core) return;
        await ApplyDusk(core, duskOptions, generation, false, childrenOnly: true);
    }

    private async Task ApplyDusk(CoreWebView2 core, DuskOptions? next, int generation, bool again, bool childrenOnly = false)
    {
        bool Current() => !disposed && Core == core && generation == duskGeneration;
        try
        {
            if (next != null && duskNative == null && !Tab.Private &&
                app.DuskSeen.TryGetValue(next.Host, out var known) && !known) duskNative = false;
            if (next is { Choice: null } && duskNative == null && duskContexts.Count == 0)
            {
                // DOMContentLoaded can precede the first composited frame.
                await Task.Delay(90);
                if (!Current()) return;
                var dark = await MeasureDusk(core);
                if (!Current()) return;
                duskNative = dark;
                if (!Tab.Private && dark.HasValue) app.DuskSeen[next.Host] = dark.Value;
            }
            if (next is { Choice: null } && duskNative == true) next = null;
            if (next == null)
            {
                DuskShown = false;
                DuskMode = "none";
                if (duskContexts.Count == 0) return;
            }
            await (duskBinding ??= BindDusk(core));
            if (!Current()) return;
            using var tree = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getFrameTree", "{}"));
            if (!Current()) return;
            var frames = Frames(tree.RootElement.GetProperty("frameTree")).ToArray();
            foreach (var obsolete in duskContexts.Keys.Except(frames.Select(frame => frame.Key)).ToArray())
                duskContexts.Remove(obsolete);
            for (var i = childrenOnly ? 1 : 0; i < frames.Length; i++)
            {
                var (key, frameId) = frames[i];
                var child = i > 0;
                var on = next != null && (!child || DuskShown);
                var installed = duskContexts.TryGetValue(key, out var context);
                if (!installed && !on) continue;
                try
                {
                    if (!installed)
                    {
                        using var world = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync(
                            "Page.createIsolatedWorld", JsonSerializer.Serialize(new { frameId, worldName = "Search.Dusk" })));
                        if (!Current()) return;
                        context = world.RootElement.GetProperty("executionContextId").GetInt32();
                        duskContexts[key] = context;
                    }
                    if (!child) duskTop = context;
                    var config = JsonSerializer.Serialize(new
                    {
                        on, host = child ? "" : next?.Host, mode = "colours", glass = next?.Glass == true,
                        filter = next?.Host != "docs.google.com", choice = child ? null : next?.Choice,
                        known = child ? null : duskNative
                    });
                    var install = !installed || again ? "(" + Dusk.Script + ")(config);" : "window.__officeDusk?.update(config);";
                    var expression = $$"""
                        (() => {
                          const config = {{config}};
                          if (!document.documentElement) return;
                          if (config.on && document.querySelector('#office-reader')) return;
                          if (config.on && window === top && location.hostname.toLowerCase().replace(/^www\./,'') !== config.host) return;
                          {{install}}
                          const engine = window.__officeDusk;
                          if (!engine) return;
                          if (window !== top) { engine.top(config.on); return; }
                          if ({{(again ? "true" : "false")}}) engine.again();
                          const state = () => { const {native,shown,mode} = engine.state(); return {native,shown,mode}; };
                          if (!config.on || state().native !== undefined) return state();
                          return new Promise(resolve => setTimeout(() => resolve(state()), 125));
                        })()
                        """;
                    using var reply = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Runtime.evaluate",
                        JsonSerializer.Serialize(new { contextId = context, expression, awaitPromise = true, returnByValue = true })));
                    if (!Current()) return;
                    if (reply.RootElement.TryGetProperty("exceptionDetails", out _))
                    {
                        duskContexts.Remove(key);
                        continue;
                    }
                    if (child || !on || !reply.RootElement.GetProperty("result").TryGetProperty("value", out var state)) continue;
                    DuskShown = state.GetProperty("shown").GetBoolean();
                    DuskMode = state.GetProperty("mode").GetString() ?? "none";
                    if (state.TryGetProperty("native", out var native))
                    {
                        duskNative = native.GetBoolean();
                        if (!Tab.Private) app.DuskSeen[next!.Host] = duskNative.Value;
                    }
                }
                catch (Exception error) when (DuskError(error))
                {
                    if (!Current()) return;
                    // The subframe can be replaced while its isolated world opens.
                    duskContexts.Remove(key);
                }
            }
        }
        catch (Exception error) when (DuskError(error)) { }

        static IEnumerable<(string Key, string Id)> Frames(JsonElement tree)
        {
            var frame = tree.GetProperty("frame");
            var id = frame.GetProperty("id").GetString()!;
            yield return (id + "/" + frame.GetProperty("loaderId").GetString(), id);
            if (tree.TryGetProperty("childFrames", out var children))
                foreach (var child in children.EnumerateArray())
                    foreach (var entry in Frames(child)) yield return entry;
        }
    }
}
