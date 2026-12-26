// Generated from Sources/DevToolsLite/Plugin.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsLite;

public sealed class LitePlugin : NSObject, SearchDevToolsPlugin, DevToolsOwner
{
    public static long apiVersion
    {
        get
        {
            return SearchDevToolsAPI.version;
        }
    }

    public static LitePlugin? current;

    public SearchDevToolsHost? host;

    private Dictionary<ObjectIdentifier, DevToolsSession> sessions = new Dictionary<ObjectIdentifier, DevToolsSession> {  };

    private Dictionary<ObjectIdentifier, NSView> docks = new Dictionary<ObjectIdentifier, NSView> {  };

    private Dictionary<ObjectIdentifier, NSView> bars = new Dictionary<ObjectIdentifier, NSView> {  };

    public void start(SearchDevToolsHost host)
    {
        this.host = host;
        Self.current = this;
    }

    public DevToolsSession? session(WKWebView web)
    {
        return sessions[new ObjectIdentifier(web)];
    }

    public void toolsIdle(WKWebView webView)
    {
        close(webView: webView);
    }

    public bool isOpen(WKWebView webView)
    {
        return (sessions[new ObjectIdentifier(webView)] != null);
    }

    public bool keyDown(NSEvent @event, WKWebView webView)
    {
        return false;
    }

    public bool inspect(NSPoint at, WKWebView webView)
    {
        return false;
    }

    public Dictionary<string, Any>? dockPlacement(WKWebView webView)
    {
        return null;
    }

    public void setDockSize(double size, WKWebView webView)
    {
    }

    public void perform(string command, Dictionary<string, Any> arguments, WKWebView? webView, Action completion)
    {
        Automation.perform(command, arguments, webView, plugin: this, completion: completion);
    }
}
