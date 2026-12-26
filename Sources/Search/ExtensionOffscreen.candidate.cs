// Generated from Sources/Search/ExtensionOffscreen.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class ExtensionOffscreen : NSObject, WKNavigationDelegate, WKUIDelegate, WKWebExtensionTab
{
    private static Dictionary<string, ExtensionOffscreen> documents = new Dictionary<string, ExtensionOffscreen> {  };

    public static void close(string @for)
    {
        documents[@for]?.close(error: new ExtensionShims.Unsupported(what: "The offscreen document was closed."));
    }

    public static bool hasDocument(string @for)
    {
        return (documents[@for] != null);
    }

    private bool records
    {
        get
        {
            return (!reasons.isDisjoint)(with: new[] { "USER_MEDIA", "DISPLAY_MEDIA" });
        }
    }

    public static Uri? url(string @for)
    {
        return documents[@for].flatMap((__swiftArg2_0) => (__swiftArg2_0.ready ? __swiftArg2_0.web.url : null));
    }

    private readonly string extensionID;

    private readonly WKWebExtensionContext extensionContext;

    private readonly Uri url;

    private readonly WKWebView web;

    private CheckedContinuation<void, Error>? loading;

    private Task<void, Never>? deadline;

    private bool closed = false;

    private bool ready = false;

    private List<CheckedContinuation<void, Error>> readiness = new List<CheckedContinuation<void, Error>> {  };

    private long? tabID;

    private record struct Delivery(Result<Any, Error>? reply, List<CheckedContinuation<Any, Error>> waiters);

    private Dictionary<string, Delivery> deliveries = new Dictionary<string, Delivery> {  };

    private List<string> deliveryOrder = new List<string> {  };

    private readonly HashSet<string> reasons;

    private Task<void, Never>? awake;

    private static readonly string ping = "const runtime = globalThis.chrome && chrome.runtime;\nif (!runtime) return false;\nconst asked = Object.getPrototypeOf(runtime).sendMessage.call(runtime, { __searchPing: true });\nconst late = new Promise((done) => setTimeout(() => done(\"late\"), 10000));\nreturn await Promise.race([asked.catch(() => \"failed\"), late]) === \"pong\";";

    public void webView(WKWebView webView, WKNavigation didFail, Error withError)
    {
        if ((!ready))
        {
            close(error: withError);
        }
    }

    public void webView(WKWebView webView, WKNavigation didFailProvisionalNavigation, Error withError)
    {
        if ((!ready))
        {
            close(error: withError);
        }
    }

    public void displayCapture(WKWebView web, WKSecurityOrigin origin, WKFrameInfo frame, bool systemAudio, Action<long> decisionHandler)
    {
        decisionHandler(ExtensionCapture.shared.displayDecision(@for: web));
    }

    public void webViewWebContentProcessDidTerminate(WKWebView webView)
    {
        close(error: new ExtensionShims.Unsupported(what: "The offscreen document's web process exited."));
    }

    public void? window(WKWebExtensionContext @for)
    {
        return null;
    }

    public long indexInWindow(WKWebExtensionContext @for)
    {
        return NSNotFound;
    }

    public WKWebView? webView(WKWebExtensionContext @for)
    {
        return web;
    }

    public string? title(WKWebExtensionContext @for)
    {
        return web.title;
    }

    public Uri? url(WKWebExtensionContext @for)
    {
        return web.url;
    }

    public bool isLoadingComplete(WKWebExtensionContext @for)
    {
        return (!web.isLoading);
    }

    public bool isSelected(WKWebExtensionContext @for)
    {
        return false;
    }

    public async Task close(WKWebExtensionContext @for)
    {
        Self.close(@for: extensionID);
    }
}
