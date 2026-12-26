using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static class RemoteMarkdown
{
    private sealed class Navigation(Uri address, ulong id)
    {
        internal readonly Uri Address = address;
        internal readonly ulong Id = id;
        internal string? Mime;
        internal long Length = -1;
        internal bool Attachment;
        internal bool Ready;
        internal CancellationTokenSource? Render;
    }

    private sealed class Observation
    {
        internal Navigation? Current;
    }

    private static readonly ConditionalWeakTable<TabPage, Observation> Responses = new();

    private static string ResponseUrl(Uri address) =>
        address.GetComponents(UriComponents.SchemeAndServer | UriComponents.PathAndQuery, UriFormat.UriEscaped);

    private static bool SameResponse(Uri first, Uri second) =>
        ResponseUrl(first) == ResponseUrl(second);

    internal static string? ContentType(TabPage page, Uri address) =>
        Responses.TryGetValue(page, out var observation) && observation.Current is { } response &&
        SameResponse(response.Address, address) ? response.Mime : null;

    // Keep only the main navigation's metadata. The bytes are read from the document WebView2
    // already loaded, so a redirect or an authenticated export never needs a second request.
    internal static void Observe(TabPage page, CoreWebView2 core)
    {
        var observation = Responses.GetOrCreateValue(page);
        core.NavigationStarting += (_, args) =>
        {
            observation.Current?.Render?.Cancel();
            observation.Current = Uri.TryCreate(args.Uri, UriKind.Absolute, out var address)
                ? new Navigation(address, args.NavigationId) : null;
        };
        core.NavigationCompleted += (_, args) =>
        {
            if (observation.Current is { } response && response.Id == args.NavigationId)
                response.Ready = args.IsSuccess;
        };
        core.WebResourceResponseReceived += (_, args) =>
        {
            if (page.IsDisposed || observation.Current is not { Ready: false, Mime: null } response) return;
            try
            {
                if (!Uri.TryCreate(args.Request.Uri, UriKind.Absolute, out var url) || !SameResponse(response.Address, url) ||
                    args.Response.StatusCode is < 200 or >= 300) return;
                var requestHeaders = args.Request.Headers;
                if (requestHeaders.Contains("Sec-Fetch-Dest") &&
                    requestHeaders.GetHeader("Sec-Fetch-Dest") != "document") return;
                var headers = args.Response.Headers;
                if (headers.Contains("Content-Type"))
                    response.Mime = headers.GetHeader("Content-Type").Split(';', 2)[0].Trim().ToLowerInvariant();
                if (headers.Contains("Content-Length") && long.TryParse(headers.GetHeader("Content-Length"), out var length))
                    response.Length = length;
                if (headers.Contains("Content-Disposition"))
                    response.Attachment = headers.GetHeader("Content-Disposition").Split(';', 2)[0].Trim()
                        .Equals("attachment", StringComparison.OrdinalIgnoreCase);
            }
            catch (Exception error) when (error is COMException or InvalidOperationException) { }
        };
    }

    internal static async Task Display(TabPage page, Uri address, bool dark, int statusCode = 200)
    {
        if (page.IsDisposed || address.Scheme is not ("https" or "http") || statusCode is < 200 or >= 300 ||
            !Responses.TryGetValue(page, out var observation) ||
            observation.Current is not { Ready: true, Attachment: false, Render: null } response ||
            !SameResponse(response.Address, address) || response.Length > LocalText.Limit ||
            response.Mime != null && !MarkdownDocument.AcceptsResponse(address, response.Mime, statusCode, response.Length))
            return;
        using var render = new CancellationTokenSource();
        response.Render = render;
        var cancellation = render.Token;
        var documentToken = JsonSerializer.Serialize(Guid.NewGuid().ToString("N"));
        var expected = JsonSerializer.Serialize(ResponseUrl(address));
        try
        {
            var raw = await page.Execute($$"""
                (() => {
                    const url = new URL(location.href);
                    url.hash = '';
                    const type = document.contentType.toLowerCase();
                    const mime = {{JsonSerializer.Serialize(response.Mime)}};
                    if (url.href !== new URL({{expected}}).href || (mime && mime !== type)) return null;
                    if (type !== 'text/markdown' && type !== 'text/x-markdown' &&
                        !(type === 'text/plain' && {{JsonSerializer.Serialize(MarkdownDocument.IsMarkdown(address))}})) return null;
                    const pre = document.body?.querySelector(':scope > pre');
                    const text = pre?.textContent;
                    if (text == null || text.length > {{LocalText.Limit}}) return null;
                    pre.searchMarkdownToken = {{documentToken}};
                    return text;
                })()
                """);
            cancellation.ThrowIfCancellationRequested();
            if (page.IsDisposed || raw is null or "null") return;
            var fragment = await Task.Run(() => JsonSerializer.Deserialize<string>(raw) is { } source
                ? MarkdownDocument.RenderFragment(source, address, cancellation) : null, cancellation);
            cancellation.ThrowIfCancellationRequested();
            if (page.IsDisposed || fragment == null) return;
            await page.Execute($$"""
                (() => {
                    const pre = document.body?.querySelector(':scope > pre');
                    const url = new URL(location.href);
                    url.hash = '';
                    if (url.href !== new URL({{expected}}).href || pre?.searchMarkdownToken !== {{documentToken}}) return;
                    const style = document.createElement('style');
                    style.textContent = {{JsonSerializer.Serialize(MarkdownDocument.Style)}};
                    document.head.append(style);
                    document.documentElement.style.colorScheme = {{JsonSerializer.Serialize(dark ? "dark" : "light")}};
                    const template = document.createElement('template');
                    template.innerHTML = {{JsonSerializer.Serialize(fragment)}};
                    const main = document.createElement('main');
                    main.append(template.content);
                    pre.replaceWith(main);
                    document.title = main.querySelector('h1')?.textContent ||
                        {{JsonSerializer.Serialize(Uri.UnescapeDataString(Path.GetFileName(address.AbsolutePath)))}};
                    const hash = location.hash.slice(1);
                    if (hash) {
                        try { document.getElementById(decodeURIComponent(hash))?.scrollIntoView(); }
                        catch { document.getElementById(hash)?.scrollIntoView(); }
                    }
                })()
                """);
        }
        catch (Exception error) when (error is JsonException or InvalidDataException or OperationCanceledException) { }
        finally { response.Render = null; }
    }
}
