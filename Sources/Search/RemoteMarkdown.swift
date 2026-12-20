import WebKit

/// Render the text WebKit received, in its original tab and history entry.
/// Cookies, redirects, and access checks belong to the original navigation.
enum RemoteMarkdown {
    static func accepts(_ response: HTTPURLResponse) -> Bool {
        guard (200..<300).contains(response.statusCode),
              let url = response.url,
              ["http", "https"].contains(url.scheme?.lowercased()),
              response.expectedContentLength <= LocalText.largest else {
            return false
        }
        switch response.mimeType?.lowercased() {
        case "text/markdown", "text/x-markdown":
            return true
        case "text/plain":
            return ["md", "markdown"].contains(url.pathExtension.lowercased())
        default:
            return false
        }
    }

    @MainActor
    static func display(in view: WKWebView, response: HTTPURLResponse) async {
        guard let url = response.url, let mime = response.mimeType else {
            return
        }
        // Mark the source node in the isolated world. If the user leaves or
        // reloads while rendering, the new document cannot receive its HTML.
        let token = UUID().uuidString
        let source = """
        const here = new URL(location.href), expected = new URL(address);
        here.hash = expected.hash = '';
        if (here.href !== expected.href || document.contentType !== mime) return null;
        const pre = document.body?.querySelector(':scope > pre');
        if (!pre) return null;
        const text = pre.textContent;
        if (text.length > limit) return null;
        pre.searchMarkdownToken = token;
        return text;
        """
        let arguments: [String: Any] = [
            "address": url.absoluteString,
            "limit": LocalText.largest,
            "mime": mime.lowercased(),
            "token": token,
        ]
        guard let text = try? await view.callAsyncJavaScript(
            source,
            arguments: arguments,
            in: nil,
            contentWorld: Web.world
        ) as? String else {
            return
        }
        let render = Task.detached(priority: .userInitiated) { () -> String? in
            guard LocalPreviewDocument.fitsPreview(text) else {
                return nil
            }
            let options = Markdown.LocalRendering(
                image: { Markdown.address($0, base: url) },
                code: LocalPreviewDocument.code
            )
            return LocalPreviewDocument.body(Markdown.page(text, base: url, local: options))
        }
        guard let html = await render.value else {
            return
        }
        let draw = """
        const pre = document.body?.querySelector(':scope > pre');
        if (pre?.searchMarkdownToken !== token) return;
        const main = document.createElement('main');
        main.innerHTML = html;
        const style = document.createElement('style');
        style.textContent = sheet;
        document.head.appendChild(style);
        pre.replaceWith(main);
        document.title = main.querySelector('h1')?.textContent || filename;
        if (location.hash) document.getElementById(decodeURIComponent(location.hash.slice(1)))?.scrollIntoView();
        """
        _ = try? await view.callAsyncJavaScript(draw, arguments: [
            "html": html,
            "sheet": LocalPreviewDocument.sheet(fullWidth: false),
            "token": token,
            "filename": url.lastPathComponent,
        ], in: nil, contentWorld: Web.world)
    }
}
