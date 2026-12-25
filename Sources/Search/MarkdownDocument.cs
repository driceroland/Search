using System.Text;
using Markdig;
using Markdig.Renderers;
using Markdig.Syntax;
using Markdig.Syntax.Inlines;

namespace Search.Core;

public static class MarkdownDocument
{
    private static readonly MarkdownPipeline Pipeline = new MarkdownPipelineBuilder()
        .DisableHtml().UsePipeTables().UseAutoLinks().UseAutoIdentifiers().UseTaskLists().UseEmphasisExtras().Build();

    public static bool IsMarkdown(Uri uri)
    {
        var extension = Path.GetExtension(uri.AbsolutePath);
        return extension.Equals(".md", StringComparison.OrdinalIgnoreCase) ||
            extension.Equals(".markdown", StringComparison.OrdinalIgnoreCase);
    }

    public static bool IsLink(Uri? uri) => uri is not null && uri.UserInfo.Length == 0 &&
        (uri.Scheme is "http" or "https" || uri.IsFile && !uri.IsUnc);

    public static string RenderFragment(string source, Uri baseAddress)
    {
        if (Encoding.UTF8.GetByteCount(source) > LocalText.Limit || LocalText.Normalize(source).Count(c => c == '\n') >= 50_000)
            throw new InvalidDataException("The preview limit is 5 MiB or 50,000 lines.");
        var document = Markdown.Parse(source, Pipeline);
        foreach (var link in document.Descendants<LinkInline>())
        {
            var url = link.GetDynamicUrl?.Invoke() ?? link.Url;
            link.GetDynamicUrl = null;
            if (url?.StartsWith('#') == true)
                link.Url = url;
            else
                link.Url = !string.IsNullOrEmpty(url) && Uri.TryCreate(baseAddress, url, out var address) &&
                    IsLink(address) && (!address.IsFile || baseAddress.IsFile)
                    ? address.AbsoluteUri : "#";
        }
        using var html = new StringWriter();
        var renderer = new HtmlRenderer(html);
        Pipeline.Setup(renderer);
        renderer.Render(document);
        var body = html.ToString();
        if (Encoding.UTF8.GetByteCount(body) > 2 * LocalText.Limit)
            throw new InvalidDataException("This Markdown preview is too large to display.");
        return body;
    }

    public static string Render(string source, Uri baseAddress, bool dark)
    {
        var body = RenderFragment(source, baseAddress);
        var color = dark ? "dark" : "light";
        return $$"""
            <!doctype html>
            <html lang="en" style="color-scheme:{{color}}">
            <meta charset="utf-8">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>Markdown preview</title>
            <style>{{Style}}</style>
            <main>{{body}}</main>
            </html>
            """;
    }

    public const string Style = """
        html { background:Canvas; color:CanvasText; }
        body { max-width:42rem; margin:4rem auto 7rem; padding:0 1.65rem; font:18px/1.68 Georgia,serif; overflow-wrap:break-word; }
        h1,h2,h3,h4 { font-family:system-ui,sans-serif; line-height:1.28; }
        a { color:inherit; text-underline-offset:.18em; }
        pre,code,kbd { font-family:Consolas,monospace; font-size:.86em; }
        code,pre { background:color-mix(in srgb, CanvasText 8%, Canvas); border-radius:.3em; padding:.15em .4em; }
        pre { padding:.85em; overflow:auto; }
        pre code { background:none; padding:0; }
        blockquote { margin-left:0; padding-left:1.15em; border-left:2px solid GrayText; }
        table { border-collapse:collapse; font: .9em/1.5 system-ui,sans-serif; }
        td,th { text-align:left; padding:.4em .65em; border-bottom:1px solid GrayText; }
        img { max-width:100%; }
        """;
}
