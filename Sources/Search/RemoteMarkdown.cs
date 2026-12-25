using System.Text.Json;

namespace Search.Windows;

internal static class RemoteMarkdown
{
    internal static async Task Display(TabPage page, Uri address, bool dark)
    {
        if (address.Scheme is not ("https" or "http") || !MarkdownDocument.IsMarkdown(address))
            return;

        var token = JsonSerializer.Serialize(Guid.NewGuid().ToString("N"));
        var expected = JsonSerializer.Serialize(new UriBuilder(address) { Fragment = "" }.Uri.AbsoluteUri);
        var raw = await page.Execute($$"""
            (() => {
                const url = new URL(location.href);
                url.hash = '';
                if (url.href !== {{expected}} || document.contentType !== 'text/plain') return null;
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
                    if (document.contentType !== 'text/plain' || pre?.searchMarkdownToken !== {{token}}) return;
                    const style = document.createElement('style');
                    style.textContent = {{JsonSerializer.Serialize(MarkdownDocument.Style)}};
                    document.head.append(style);
                    document.documentElement.style.colorScheme = {{JsonSerializer.Serialize(dark ? "dark" : "light")}};
                    const template = document.createElement('template');
                    template.innerHTML = {{JsonSerializer.Serialize(fragment)}};
                    for (const image of template.content.querySelectorAll('img'))
                        image.replaceWith(document.createTextNode(image.alt));
                    const main = document.createElement('main');
                    main.append(template.content);
                    pre.replaceWith(main);
                    document.title = main.querySelector('h1')?.textContent || {{JsonSerializer.Serialize(Path.GetFileName(address.AbsolutePath))}};
                    const hash = location.hash.slice(1);
                    if (hash) document.getElementById(decodeURIComponent(hash))?.scrollIntoView();
                })()
                """);
        }
        catch (Exception error) when (error is JsonException or InvalidDataException) { }
    }
}
