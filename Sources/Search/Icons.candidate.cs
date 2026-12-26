// Generated from Sources/Search/Icons.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class Favicons
{
    public Action<string>? arrived;

    public sealed class Arrivals : ObservableObject
    {
        public long count = 0;
    }

    private record struct Page(string? light, string? dark, double seen);

    private Dictionary<string, Dictionary<string, Page>> pages = new Dictionary<string, Dictionary<string, Page>> {  };

    private Dictionary<string, Dictionary<string, Page>> shyPages = new Dictionary<string, Dictionary<string, Page>> {  };

    private sealed class Lookup
    {
        public readonly bool missing;

        public Lookup(NSImage? image)
        {
            this.image = image;
            missing = (image == null);
        }
    }

    private Dictionary<string, Lookup> lookups = new Dictionary<string, Lookup> {  };

    private bool loaded = false;

    private bool saving = false;

    private Dictionary<string, Data> shyImages = new Dictionary<string, Data> {  };

    private Dictionary<string, Data> pendingImages = new Dictionary<string, Data> {  };

    private Dictionary<Uri, DateTimeOffset> unreachable = new Dictionary<Uri, DateTimeOffset> {  };

    private static readonly TimeInterval backoff = 60;

    private Dictionary<string, NSImage> extensionIcons = new Dictionary<string, NSImage> {  };

    private static readonly long most = 4000;

    private static readonly long tried = 5;

    private static Uri folder
    {
        get
        {
            return Store.folder.appendingPathComponent("icons", isDirectory: true);
        }
    }

    private static Uri index
    {
        get
        {
            return folder.appendingPathComponent("pages.json");
        }
    }

    public void forgetShy()
    {
        if (!((!shyPages.isEmpty)))
        {
            return;
        }
        foreach (var site in shyPages.values)
        {
            foreach (var page in site.values)
            {
                dropped.formUnion(new[] { page.light, page.dark }.compactMap((__swiftArg3_0) => __swiftArg3_0));
            }
        }
        shyPages.removeAll();
        shyImages.removeAll();
        save();
    }

    private static Uri @file(string ident)
    {
        return folder.appendingPathComponent((ident + ".png"));
    }

    private static Uri svg(string ident)
    {
        return folder.appendingPathComponent((ident + ".svg"));
    }

    private static List<Substring> segments(string page)
    {
        return page.split(separator: "/");
    }

    private static string ident(Uri icon)
    {
        return ident(icon.absoluteString);
    }

    private static string ident(string text)
    {
        return SHA256.hash(data: new Data(text.utf8)).prefix(16).map((__swiftArg4_0) => new String(format: "%02x", __swiftArg4_0)).joined();
    }

    public void flush()
    {
        write(now: true);
    }

    public NSImage? cached(string site)
    {
        return lookup(site.lowercased(), page: null, shy: false);
    }

    public long fetchesForTiles = 0;

    private enum Scheme
    {
        any,
        light,
        dark,
    }

    private static string busyKey(string site, string page, Tab? live)
    {
        return ((site + page) + ((live.map((__swiftArg18_0) => (" " + __swiftArg18_0.id.uuidString)) ?? "")));
    }

    private static readonly HashSet<string> kinds = new[] { "public.png", "com.microsoft.ico", "public.jpeg", "com.compuserve.gif", "org.webmproject.webp", "com.microsoft.bmp" };

    private static readonly string probe = "(function () {\n  var out = [];\n  var links = document.querySelectorAll('link[rel]');\n  for (var i = 0; i < links.length; i++) {\n    var l = links[i];\n    var rel = (l.getAttribute('rel') || '').toLowerCase();\n    if (rel.indexOf('icon') < 0) continue;\n    out.push({\n      href: l.href,\n      rel: rel,\n      sizes: (l.getAttribute('sizes') || '').toLowerCase(),\n      type: (l.getAttribute('type') || '').toLowerCase(),\n      media: (l.getAttribute('media') || '').toLowerCase()\n    });\n  }\n  return { url: document.URL, icons: out };\n})();";
}

internal record struct Mark(NSImage? icon, string letter, double size = 16, bool dim = false, bool contrast = false, bool backdrop = false) : View
{
    public NSImage? icon { get; init; } = icon;
    public string letter { get; init; } = letter;
}

internal record struct SleepMoon(bool visible, double size = 11) : ViewModifier
{
    public bool visible { get; init; } = visible;
}

internal sealed class IconRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeIcon";

    public static readonly string script = "(function () {\n  if (window.top !== window || !document.head) return;\n  var timer = null, last = 0;\n  var icon = function (n) {\n    return n && n.nodeType === 1 && n.tagName === 'LINK' && /icon/i.test(n.getAttribute('rel') || '');\n  };\n  var touched = function (r) {\n    if (icon(r.target)) return true;\n    for (var i = 0; i < r.addedNodes.length; i++) if (icon(r.addedNodes[i])) return true;\n    for (var j = 0; j < r.removedNodes.length; j++) if (icon(r.removedNodes[j])) return true;\n    return false;\n  };\n  new MutationObserver(function (records) {\n    if (!records.some(touched)) return;\n    clearTimeout(timer);\n    timer = setTimeout(function () {\n      last = Date.now();\n      try { webkit.messageHandlers.officeIcon.postMessage(1); } catch (e) {}\n    }, Math.max(500, 2000 - (Date.now() - last)));\n  }).observe(document.head, { childList: true, subtree: true, attributes: true, attributeFilter: ['href', 'rel', 'media'] });\n})();";
}

internal sealed class SVGIcons : NSObject, WKNavigationDelegate
{
    private readonly bool dark;

    private SVGIcons(bool dark)
    {
        this.dark = dark;
    }

    private static readonly long side = 128;

    private static readonly TimeInterval patience = 4;

    private WKWebView? web;

    private bool loaded = false;

    private List<CheckedContinuation<void, Never>> waiting = new List<CheckedContinuation<void, Never>> {  };

    private DispatchWorkItem? idle;

    private long running = 0;

    private static readonly string draw = "while (matchMedia('(prefers-color-scheme: dark)').matches !== dark) await new Promise(wait => setTimeout(wait, 20));\nconst img = new Image();\ndocument.body.append(img);\nimg.offsetWidth;\nimg.src = src;\nawait img.decode();\nconst w = img.naturalWidth || side, h = img.naturalHeight || side;\nconst scale = Math.min(side / w, side / h);\nconst canvas = document.createElement('canvas');\ncanvas.width = side; canvas.height = side;\ncanvas.getContext('2d').drawImage(img, (side - w * scale) / 2, (side - h * scale) / 2, w * scale, h * scale);\nreturn canvas.toDataURL('image/png');";

    private void ready(bool ok)
    {
        loaded = ok;
        var all = waiting;
        waiting.removeAll();
        all.forEach((__swiftArg25_0) => __swiftArg25_0.resume());
    }

    private void letGo()
    {
        idle?.cancel();
        idle = null;
        web?.navigationDelegate = null;
        web?.stopLoading();
        web = null;
        ready(false);
    }
}
