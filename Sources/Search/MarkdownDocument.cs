using System.Text;
using System.Text.RegularExpressions;

namespace Search.Core;

public static class MarkdownDocument
{
    private const int PreviewLineLimit = 50_000;
    private const string SourceLimitMessage = "The preview limit is 5 MiB or 50,000 lines.";

    private static readonly Regex Keywords = new(
        @"\b(?:actor|async|await|break|case|class|const|def|else|enum|false|for|func|function|if|import|in|let|nil|null|return|struct|switch|true|var|while)\b",
        RegexOptions.NonBacktracking);

    public static bool IsMarkdown(Uri uri)
    {
        if (!uri.IsAbsoluteUri || uri.IsFile && !IsLink(uri)) return false;
        var extension = Path.GetExtension(uri.AbsolutePath);
        return extension.Equals(".md", StringComparison.OrdinalIgnoreCase) ||
            extension.Equals(".markdown", StringComparison.OrdinalIgnoreCase);
    }

    public static bool IsLink(Uri? uri) => uri is { IsAbsoluteUri: true } && uri.UserInfo.Length == 0 &&
        (uri.Scheme is "http" or "https" || uri.IsFile && !uri.IsUnc && uri.Host.Length == 0);

    public static bool AcceptsResponse(Uri address, string? contentType, int statusCode, long expectedBytes = -1)
    {
        if (!address.IsAbsoluteUri || address.Scheme is not ("http" or "https") || statusCode is < 200 or >= 300 ||
            expectedBytes > LocalText.Limit) return false;
        return contentType?.Split(';', 2)[0].Trim().ToLowerInvariant() switch
        {
            "text/markdown" or "text/x-markdown" => true,
            "text/plain" => IsMarkdown(address),
            _ => false
        };
    }

    internal static void CheckSourceBudget(string text, CancellationToken cancellation)
    {
        cancellation.ThrowIfCancellationRequested();
        if (text.Length > LocalText.Limit || Encoding.UTF8.GetByteCount(text) > LocalText.Limit)
            throw new InvalidDataException(SourceLimitMessage);
        if (text.Length < PreviewLineLimit) return;

        var lines = 1;
        var previous = '\0';
        foreach (var character in text)
        {
            if ((character == '\r' || character == '\n' && previous != '\r') && ++lines > PreviewLineLimit)
                throw new InvalidDataException(SourceLimitMessage);
            previous = character;
        }
        cancellation.ThrowIfCancellationRequested();
    }

    internal static string Code(string? language, string text)
    {
        var escaped = Markdown.Escape(text);
        switch (language?.ToLowerInvariant())
        {
            case "mermaid":
                return $"<figure><figcaption>Mermaid diagram source</figcaption><pre><code>{escaped}</code></pre></figure>";
            case "swift" or "javascript" or "js" or "typescript" or "ts" or "python" or "py" or "json":
                if (Encoding.UTF8.GetByteCount(escaped) <= 128 * 1024)
                    escaped = Keywords.Replace(escaped, "<span class=\"keyword\">$0</span>");
                break;
        }
        return $"<pre><code>{escaped}</code></pre>";
    }

    public static string RenderFragment(string source, Uri baseAddress, CancellationToken cancellation = default,
        Func<string, string?>? image = null, Func<Uri, Uri>? fileLink = null)
    {
        if (baseAddress.Scheme is "http" or "https")
        {
            image = raw =>
            {
                if (string.IsNullOrWhiteSpace(raw) || raw.StartsWith('#') || raw.Any(char.IsControl) ||
                    !Uri.TryCreate(baseAddress, raw, out var url) || url.UserInfo.Length != 0 ||
                    url.Scheme is not ("http" or "https") || baseAddress.Scheme == "https" && url.Scheme != "https")
                    return null;
                return url.AbsoluteUri;
            };
        }
        var document = Markdown.Preview(source, baseAddress, cancellation, image, fileLink);
        var body = document.Title is { } title
            ? $"<h1>{Markdown.Escape(title)}</h1>\n{document.Html}" : document.Html;
        if (Encoding.UTF8.GetByteCount(body) > 2 * LocalText.Limit)
            throw new InvalidDataException("This Markdown preview is too large to display.");
        return body;
    }

    public static string Render(string source, Uri baseAddress, bool dark, CancellationToken cancellation = default,
        bool fullWidth = false, Func<string, string?>? image = null, Func<Uri, Uri>? fileLink = null)
    {
        string body;
        try { body = RenderFragment(source, baseAddress, cancellation, image, fileLink); }
        catch (InvalidDataException error)
        {
            body = $"<h1>Preview paused</h1><p>{Markdown.Escape(error.Message)} Your source is available in Edit.</p>";
        }
        var color = dark ? "dark" : "light";
        return $$"""
            <!doctype html>
            <html lang="en" style="color-scheme:{{color}}">
            <meta charset="utf-8">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
            <meta http-equiv="x-dns-prefetch-control" content="off">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>Markdown preview</title>
            <style>{{Style}} {{(fullWidth ? "main { max-inline-size:none; }" : "")}}</style>
            <main>{{body}}</main>
            </html>
            """;
    }

    public const string Style = """
        :root { color-scheme:light dark; --line:color-mix(in srgb, CanvasText 20%, transparent);
            --panel:color-mix(in srgb, CanvasText 5%, Canvas); background:Canvas; color:CanvasText; }
        body { margin:0; padding:1.5em clamp(16px, 3vw, 32px) 5em;
            font:16px/1.55 "SF Pro Text","SF Pro","Segoe UI",system-ui,sans-serif; overflow-wrap:anywhere; }
        main { margin-inline:auto; max-inline-size:708px; }
        h1,h2,h3,h4,h5,h6 { line-height:1.24; margin:1.5em 0 .5em; }
        main > :first-child { margin-top:0; }
        a { color:LinkText; }
        img { max-width:100%; height:auto; }
        blockquote { margin-inline:0; border-inline-start:3px solid var(--line); padding-inline-start:1em; }
        code,kbd { font:.9em "SF Mono",Consolas,monospace; background:var(--panel); padding:.12em .28em; border-radius:3px; }
        pre { padding:.85em 1em; background:var(--panel); border-radius:6px; overflow:auto; }
        pre code { padding:0; background:none; line-height:1.5; }
        figure { margin:1em 0; }
        figcaption { font-size:.85em; font-weight:600; }
        .office-wide { overflow-x:auto; }
        table { border-collapse:collapse; }
        td,th { border:1px solid var(--line); padding:.35em .7em; }
        th { background:var(--panel); }
        li:has(> input[type=checkbox]:first-child) { list-style:none; }
        ul,ol { padding-inline-start:1.8em; }
        .keyword { color:#7334a2; }
        @media(prefers-color-scheme:dark) { .keyword { color:#d0a4ef; } }
        """;
}
