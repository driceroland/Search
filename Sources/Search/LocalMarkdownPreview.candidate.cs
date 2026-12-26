// Generated from Sources/Search/LocalMarkdownPreview.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct LocalMarkdownPreview(MarkdownDocument.Draft draft, Uri url, bool fullWidth, Action<Uri> openLink) : NSViewRepresentable
{
    public Coordinator makeCoordinator()
    {
        return new Coordinator();
    }

    public WKWebView makeNSView(Context context)
    {
        return context.coordinator.makeWebView();
    }

    public void updateNSView(WKWebView view, Context context)
    {
        context.coordinator.update(this, view: view);
    }

    public static void dismantleNSView(WKWebView view, Coordinator coordinator)
    {
        coordinator.cancel();
        view.stopLoading();
        view.navigationDelegate = null;
    }

    public sealed class Coordinator : NSObject, WKNavigationDelegate, WKURLSchemeHandler
    {
        private LocalMarkdownPreview? previous;

        private Task<void, Never>? render;

        private Uri? displayedFile;

        private (WKNavigation navigation, double offset)? restoreScroll;

        public LocalPreviewDocument? document;

        public void cancel()
        {
            render?.cancel();
            render = null;
            document = null;
            previous = null;
            restoreScroll = null;
            displayedFile = null;
        }

        public void webView(WKWebView webView, WKURLSchemeTask stop)
        {
        }
    }
}

internal record struct LocalPreviewDocument(Uri url, string html)
{
    public Uri url { get; init; } = url;
    public string html { get; init; } = html;
    public static readonly string scheme = "search-md-preview";

    private readonly Dictionary<Uri, Resource> images;

    public record struct Resource(string mime, Data data)
    {
        public string mime { get; init; } = mime;
        public Data data { get; init; } = data;
    }

    public Resource? resource(Uri at)
    {
        if (((at == url) || isAnchor(at)))
        {
            return new Resource(mime: "text/html", data: new Data(html.utf8));
        }
        return images[at];
    }

    public static string body(Markdown.Page page)
    {
        return (((page.title.map((__swiftArg2_0) => $"<h1>{(Markdown.escape(__swiftArg2_0))}</h1>") ?? "")) + page.html);
    }

    public static bool fitsPreview(string text)
    {
        var bytes = text.utf8;
        if (!((bytes.count <= LocalText.largest)))
        {
            return false;
        }
        if (!((bytes.count >= 50_000)))
        {
            return true;
        }
        long lines = 1;
        byte previous = 0;
        foreach (var @byte in bytes)
        {
            if (((@byte == 13) || (((@byte == 10) && (previous != 13)))))
            {
                lines += 1;
                if ((lines > 50_000))
                {
                    return false;
                }
            }
            previous = @byte;
        }
        return true;
    }
}

private sealed class LocalRasterAssets
{
    private long remainingPixels = 32_000_000;

    private readonly int directory;

    private readonly Uri folder;

    private readonly Uri origin;

    private Dictionary<string, Uri> paths = new Dictionary<string, Uri> {  };

    public Dictionary<Uri, LocalPreviewDocument.Resource> images = new Dictionary<Uri, LocalPreviewDocument.Resource> {  };

    public LocalRasterAssets(Uri document, Uri origin)
    {
        this.origin = origin;
        folder = document.deletingLastPathComponent();
        if (!(document.isFileURL && new[] { "", "localhost" }.contains((document.host?.lowercased() ?? ""))))
        {
            directory = (-1);
            return;
        }
        var path = folder.path;
        if ((((path.hasPrefix("/var/") || path.hasPrefix("/tmp/")) || (path == "/tmp")) || (path == "/var")))
        {
            path = ("/private" + path);
        }
        directory = open(path, (((O_RDONLY | O_DIRECTORY) | O_CLOEXEC) | O_NOFOLLOW_ANY));
    }
}
