// Generated from Sources/Search/LocalServers.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class LocalServers : NSObject, WKURLSchemeHandler
{
    public static bool possible
    {
        get
        {
            return Web.pool.responds(to: new NSSelectorFromString("_registerURLSchemeAsSecure:"));
        }
    }

    public static string? script(Uri? @for, bool shy)
    {
        if (!(DevMode.shared.reachesLocal(@for, shy: shy) && opened))
        {
            return null;
        }
        return page;
    }

    private sealed class Exchange
    {
        public readonly WKURLSchemeTask task;

        public readonly URLRequest request;

        public bool asking = false;

        public URLSessionDataTask? data;

        public Exchange(WKURLSchemeTask task, URLRequest request)
        {
            this.task = task;
            this.request = request;
        }
    }

    private Dictionary<ObjectIdentifier, Exchange> open = new Dictionary<ObjectIdentifier, Exchange> {  };

    public void webView(WKWebView webView, WKURLSchemeTask stop)
    {
        open.removeValue(forKey: new ObjectIdentifier(stop))?.data?.cancel();
    }

    private void send(URLRequest request, Exchange @for)
    {
        var data = session.dataTask(with: request);
        @for.data = data;
        data.resume();
    }

    private void fail(Exchange exchange, Error error)
    {
        if (!((open.removeValue(forKey: new ObjectIdentifier(exchange.task)) != null)))
        {
            return;
        }
        exchange.data?.cancel();
        exchange.task.didFailWithError(error);
    }
}
