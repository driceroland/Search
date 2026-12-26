// Generated from Sources/Search/ExtensionCapture.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class ExtensionCapture : NSObject, WKScriptMessageHandlerWithReply, ObservableObject
{
    public static readonly string channel = "searchCapture";

    public static string key(string id)
    {
        return $"extensions.capture.{(id)}";
    }

    public static bool allowed(string id, Extensions @in)
    {
        return @in.defaults.@bool(forKey: key(id));
    }

    public static void forget(string id, Extensions @in)
    {
        @in.defaults.removeObject(forKey: key(id));
        shared.refused.remove(@in.scoped(id));
        shared.objectWillChange.send();
    }

    private record struct Grant(string extensionID, DateTimeOffset made)
    {
        public string extensionID { get; init; } = extensionID;
        public DateTimeOffset made { get; init; } = made;
    }

    private Dictionary<string, Grant> grants = new Dictionary<string, Grant> {  };

    public Dictionary<string, string> last = new Dictionary<string, string> {  };

    private Dictionary<ObjectIdentifier, long> inFlight = new Dictionary<ObjectIdentifier, long> {  };

    public long displayDecision(WKWebView @for)
    {
        return (inFlight[new ObjectIdentifier(@for)] ?? 0);
    }

    private long lendings = 0;

    private void giveBack(WKWebView web)
    {
        if (!((lent.remove(new ObjectIdentifier(web)) != null)))
        {
            return;
        }
        RecordingIndicator.shared.release(web);
    }

    private sealed class Watched
    {
        public string? extensionID;

        public bool capturing = false;

        public Watched(WKWebView web, string? id)
        {
            this.web = web;
            this.extensionID = id;
        }

        public string id
        {
            get
            {
                return (extensionID ?? ("site:" + ((web?.url?.host() ?? ""))));
            }
        }

        public bool live
        {
            get
            {
                if (!((web is { } __swiftOptional3)))
                {
                    return false;
                }
                return ((extensionID == null) ? ExtensionCapture.screen(__swiftOptional3) : ExtensionCapture.capturing(__swiftOptional3));
            }
        }
    }

    private Dictionary<ObjectIdentifier, Watched> watched = new Dictionary<ObjectIdentifier, Watched> {  };

    public void watchCapture(WKWebView web, WKFrameInfo frame)
    {
        var asker = frame.securityOrigin;
        var id = (Browser.extensionScheme(asker.protocol) ? asker.host : web.url.flatMap(Browser.extensionHost));
        if (!((id is { } __swiftOptional4) && (!__swiftOptional4.isEmpty)))
        {
            return;
        }
        watch(web, id: __swiftOptional4);
    }

    public void watchScreen(WKWebView web)
    {
        if (!(web.responds(to: new NSSelectorFromString("_displayCaptureState"))))
        {
            return;
        }
        register(web, id: null);
    }

    public void watch(WKWebView web, string id)
    {
        register(web, id: (Extensions.owner(of: web)?.scoped(id) ?? id));
    }

    public record struct Recording(string id, string name, bool site, bool screen, bool camera, bool microphone)
    {
        public string id { get; init; } = id;
        public string name { get; init; } = name;
        public bool site { get; init; } = site;
        public bool screen { get; init; } = screen;
        public bool camera { get; init; } = camera;
        public bool microphone { get; init; } = microphone;
        public string what
        {
            get
            {
                if (site)
                {
                    return "is sharing your screen";
                }
                if (screen)
                {
                    return "is recording your screen";
                }
                if ((camera && microphone))
                {
                    return "is using your camera and microphone";
                }
                return (camera ? "is using your camera" : "is using your microphone");
            }
        }
    }

    public List<Recording> recordings = new List<Recording> {  };

    public void purge(string id)
    {
        stop(id);
        grants = grants.filter((__swiftArg8_0) => (__swiftArg8_0.value.extensionID != id));
    }
}

internal sealed class ExtensionPageDelegate : NSObject, WKUIDelegate
{
    public void displayCapture(WKWebView web, WKSecurityOrigin origin, WKFrameInfo frame, bool systemAudio, Action<long> decisionHandler)
    {
        MainActor.assumeIsolated(() => decisionHandler(ExtensionCapture.shared.displayDecision(@for: web)));
    }
}
