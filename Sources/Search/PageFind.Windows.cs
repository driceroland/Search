using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

/// <summary>A Find session belongs to one WebView2 document, including its isolated JavaScript world.</summary>
internal sealed class PageFindSession(CoreWebView2 core, CoreWebView2Environment environment)
{
    // Install the release engine once per document. The page cannot replace its RegExp,
    // Range or Selection functions. Search text is always a data argument, never script.
    private const string RendererMotion = """win.matchMedia("(prefers-reduced-motion: reduce)").matches""";
    private static readonly string Install =
        "globalThis.__searchFind = function({query,matchCase,wholeWords,center,reduceMotion,steps,limit,generation}) {\n" +
        PageFind.Script.Replace(RendererMotion, "reduceMotion || " + RendererMotion, StringComparison.Ordinal)
            .Replace("sheet.replaceSync(", $"sheet.replaceSync('{PageScripts.BrowserSheetMarker}' + ", StringComparison.Ordinal) +
        "\n}; void 0";
    private int? context;
    private CoreWebView2Find? native;
    private long nativeGeneration;
    private bool released;

    internal CoreWebView2 Core => core;
    internal PageFind.Requests Requests { get; } = new();
    internal bool Busy { get; set; }

    private async Task<JsonDocument> Call(string method, object arguments)
    {
        var json = await core.CallDevToolsProtocolMethodAsync(method, JsonSerializer.Serialize(arguments));
        return JsonDocument.Parse(json);
    }

    private async Task<bool> Prepare()
    {
        if (context.HasValue) return true;
        using var tree = await Call("Page.getFrameTree", new { });
        var frameId = tree.RootElement.GetProperty("frameTree").GetProperty("frame").GetProperty("id").GetString();
        if (released || frameId == null) return false;
        using var world = await Call("Page.createIsolatedWorld", new { frameId, worldName = "Search.Find" });
        var contextId = world.RootElement.GetProperty("executionContextId").GetInt32();
        if (released) return false;
        using var setup = await Call("Runtime.evaluate", new { contextId, expression = Install });
        if (released || setup.RootElement.TryGetProperty("exceptionDetails", out _)) return false;
        context = contextId;
        return true;
    }

    private async Task<PageFind.Result> Evaluate(PageFind.Request request, bool center, bool reduceMotion)
    {
        var spec = request.Search;
        var value = new
        {
            query = spec.Query, matchCase = spec.MatchCase, wholeWords = spec.WholeWords, center, reduceMotion,
            steps = request.Steps, limit = PageFind.Limit, generation = request.Generation
        };
        using var response = await Call("Runtime.callFunctionOn", new
        {
            executionContextId = context,
            functionDeclaration = "function(args) { return globalThis.__searchFind(args); }",
            arguments = new[] { new { value } },
            returnByValue = true
        });
        return response.RootElement.TryGetProperty("result", out var result) && result.TryGetProperty("value", out var reply)
            ? PageFind.Read(reply) : PageFind.Unavailable;
    }

    private static bool Disconnected(Exception error) => error is InvalidOperationException or COMException
        or OperationCanceledException or ArgumentException or JsonException or KeyNotFoundException;

    internal async Task<PageFind.Result> Update(PageFind.Request request, bool center, bool reduceMotion)
    {
        try
        {
            if (request.Generation != nativeGeneration) StopNative();
            if (!await Prepare()) return released ? PageFind.Stale : PageFind.Unavailable;
            if (released || request.Generation != Requests.Generation) return PageFind.Stale;
            var result = await Evaluate(request, center, reduceMotion);
            if (released || request.Generation != Requests.Generation) return PageFind.Stale;
            if (!result.NativeFallback || request.Search.WholeWords)
            {
                StopNative();
                return result;
            }

            // Chromium can search beyond the script's walk budget and inside frames that
            // this origin cannot inspect. Keep the release's whole-word behavior
            // when the script cannot determine word boundaries in that document.
            if (native == null)
            {
                native = core.Find;
                nativeGeneration = request.Generation;
                var options = environment.CreateFindOptions();
                options.FindTerm = request.Search.Query;
                options.IsCaseSensitive = request.Search.MatchCase;
                options.SuppressDefaultFindDialog = true;
                options.ShouldHighlightAllMatches = true;
                await native.StartAsync(options);
            }
            if (released || request.Generation != Requests.Generation || native == null) return PageFind.Stale;
            var count = native.MatchCount;
            if (count > 0)
                for (var n = request.Steps % count; n != 0; n -= Math.Sign(n))
                    if (n < 0) native.FindPrevious(); else native.FindNext();
            return result with { Found = count > 0 };
        }
        catch (Exception error) when (Disconnected(error))
        {
            context = null;
            return released ? PageFind.Stale : PageFind.Unavailable;
        }
    }

    private void StopNative()
    {
        if (native == null) return;
        try { native.Stop(); }
        catch (Exception error) when (Disconnected(error)) { }
        native = null;
    }

    internal async Task Clear()
    {
        if (released) return;
        released = true;
        StopNative();
        if (context == null) return;
        Requests.Set(new(""));
        try { await Evaluate(Requests.Take()!, center: false, reduceMotion: true); }
        catch (Exception error) when (Disconnected(error)) { } // The outgoing renderer may already be gone.
    }
}
