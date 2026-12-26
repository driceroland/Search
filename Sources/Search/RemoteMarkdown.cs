using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static class RemoteMarkdown
{
    private sealed class Response
    {
        internal Uri? Address;
        internal string? Mime;
        internal long Length;
    }

    private static readonly ConditionalWeakTable<TabPage, Response> Responses = new();

    internal static string? ContentType(TabPage page, Uri address) =>
        Responses.TryGetValue(page, out var response) && response.Address == address ? response.Mime : null;

    // Keep only the main navigation's metadata. The bytes are read from the document WebView2
    // already loaded, so a redirect or an authenticated export never needs a second request.
    internal static void Observe(TabPage page, CoreWebView2 core)
    {
        var response = Responses.GetOrCreateValue(page);
        core.NavigationStarting += (_, args) =>
        {
            Uri.TryCreate(args.Uri, UriKind.Absolute, out response.Address);
            response.Mime = null;
            response.Length = -1;
        };
        core.WebResourceResponseReceived += (_, args) =>
        {
            if (page.IsDisposed || response.Address is null || response.Mime != null) return;
            try
            {
                if (!Uri.TryCreate(args.Request.Uri, UriKind.Absolute, out var url) || url != response.Address ||
                    args.Response.StatusCode is < 200 or >= 300) return;
                var headers = args.Response.Headers;
                if (headers.Contains("Content-Type"))
                    response.Mime = headers.GetHeader("Content-Type").Split(';', 2)[0].Trim().ToLowerInvariant();
                if (headers.Contains("Content-Length") && long.TryParse(headers.GetHeader("Content-Length"), out var length))
                    response.Length = length;
            }
            catch (Exception error) when (error is COMException or InvalidOperationException) { }
        };
    }

    internal static async Task Display(TabPage page, Uri address, bool dark, int statusCode = 200)
    {
        if (address.Scheme is not ("https" or "http") || statusCode is < 200 or >= 300) return;
        var observed = Responses.TryGetValue(page, out var response) && response.Address == address;
        var mime = observed ? response!.Mime : null;
        if (mime != null && !MarkdownDocument.AcceptsResponse(address, mime, statusCode, response!.Length))
            return;

        var token = JsonSerializer.Serialize(Guid.NewGuid().ToString("N"));
        var expected = JsonSerializer.Serialize(new UriBuilder(address) { Fragment = "" }.Uri.AbsoluteUri);
        var raw = await page.Execute($$"""
            (() => {
                const url = new URL(location.href);
                url.hash = '';
                const type = document.contentType.toLowerCase();
                const mime = {{JsonSerializer.Serialize(mime)}};
                if (url.href !== {{expected}} || (mime && mime !== type)) return null;
                if (type !== 'text/markdown' && type !== 'text/x-markdown' &&
                    !(type === 'text/plain' && {{JsonSerializer.Serialize(MarkdownDocument.IsMarkdown(address))}})) return null;
                const text = document.body?.querySelector(':scope > pre');
                if (!text || text.textContent.length > {{LocalText.Limit}}) return null;
                text.searchMarkdownToken = {{token}};
                return text.textContent;
            })()
            """);
        if (raw is null or "null") return;
        try
        {
            if (JsonSerializer.Deserialize<string>(raw) is not { } source) return;
            var fragment = await Task.Run(() => MarkdownDocument.RenderFragment(source, address));
            await page.Execute($$"""
                (() => {
                    const pre = document.body?.querySelector(':scope > pre');
                    const url = new URL(location.href);
                    url.hash = '';
                    if (url.href !== {{expected}} || pre?.searchMarkdownToken !== {{token}}) return;
                    const style = document.createElement('style');
                    style.textContent = {{JsonSerializer.Serialize(MarkdownDocument.Style)}};
                    document.head.append(style);
                    document.documentElement.style.colorScheme = {{JsonSerializer.Serialize(dark ? "dark" : "light")}};
                    const template = document.createElement('template');
                    template.innerHTML = {{JsonSerializer.Serialize(fragment)}};
                    const main = document.createElement('main');
                    main.append(template.content);
                    pre.replaceWith(main);
                    document.title = main.querySelector('h1')?.textContent || {{JsonSerializer.Serialize(Path.GetFileName(address.AbsolutePath))}};
                    const hash = location.hash.slice(1);
                    if (hash) {
                        try { document.getElementById(decodeURIComponent(hash))?.scrollIntoView(); }
                        catch { document.getElementById(hash)?.scrollIntoView(); }
                    }
                })()
                """);
        }
        catch (Exception error) when (error is JsonException or InvalidDataException) { }
    }
}
