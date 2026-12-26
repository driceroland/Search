// Generated from Sources/Search/ExtensionFetch.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ExtensionFetch
{
    public static readonly string key = "extensions.credentialedFetch";

    public static List<Dictionary<string, Any>> trace = new List<Dictionary<string, Any>> {  };

    public static void note(Dictionary<string, Any> entry)
    {
        if (!(Store.testing))
        {
            return;
        }
        trace.append(entry);
        if ((trace.count > 200))
        {
            trace.removeFirst((trace.count - 200));
        }
    }

    private static Dictionary<ObjectIdentifier, Exchange> open = new Dictionary<ObjectIdentifier, Exchange> {  };

    public static void connect(WKWebExtension.MessagePort port, WKWebExtensionContext from)
    {
        var exchange = new Exchange(port: port, context: from);
        var key = new ObjectIdentifier(exchange);
        open[key] = exchange;
        exchange.onEnd = () => { open[key] = null; };
    }

    public record struct SetCookie(HTTPCookie cookie, bool namedDomain)
    {
        public HTTPCookie cookie { get; init; } = cookie;
        public bool namedDomain { get; init; } = namedDomain;
    }

    public static async Task<List<HTTPCookie>> cookies(Uri @for, WKWebsiteDataStore @in)
    {
        var now = DateTimeOffset.UtcNow;
        return await @in.httpCookieStore.allCookies().filter((__swiftArg4_0) => sends(__swiftArg4_0, to: @for, at: now));
    }

    public record struct HeaderChange(string name, string operation, string? value)
    {
        public string name { get; init; } = name;
        public string operation { get; init; } = operation;
        public string? value { get; init; } = value;
    }
}
