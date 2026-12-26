// Generated from Tests/SearchTests/DevToolsStageFocusTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

private sealed class StandInPackage : NSObject, SearchDevToolsPlugin
{
    public static long apiVersion
    {
        get
        {
            return SearchDevToolsAPI.version;
        }
    }

    public NSView? dock;

    public void start(SearchDevToolsHost host)
    {
    }

    public void shutdown()
    {
    }

    public void open(string item, WKWebView webView)
    {
    }

    public void close(WKWebView webView)
    {
    }

    public bool isOpen(WKWebView webView)
    {
        return (dock != null);
    }

    public bool keyDown(NSEvent @event, WKWebView webView)
    {
        return false;
    }

    public bool inspect(NSPoint at, WKWebView webView)
    {
        return false;
    }

    public NSView? dockView(WKWebView webView)
    {
        return dock;
    }

    public void setDockSize(double size, WKWebView webView)
    {
    }

    public NSView? barView(WKWebView webView)
    {
        return null;
    }

    public NSValue? viewportSize(WKWebView webView)
    {
        return null;
    }

    public void didReceiveResponse(URLResponse response, WKWebView webView)
    {
    }

    public void tabWillUnload(WKWebView webView)
    {
    }
}
