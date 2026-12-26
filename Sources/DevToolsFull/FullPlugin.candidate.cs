// Generated from Sources/DevToolsFull/FullPlugin.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

public sealed class FullPlugin : NSObject, SearchDevToolsPlugin, DevToolsOwner
{
    public static long apiVersion
    {
        get
        {
            return SearchDevToolsAPI.version;
        }
    }

    public SearchDevToolsHost? host;

    private Dictionary<ObjectIdentifier, DevToolsSession> shared = new Dictionary<ObjectIdentifier, DevToolsSession> {  };

    private Dictionary<ObjectIdentifier, NSView> bars = new Dictionary<ObjectIdentifier, NSView> {  };

    private (ObjectIdentifier session, DeveloperToolsHostView view)? dock;

    public void start(SearchDevToolsHost host)
    {
        this.host = host;
        Self.current = this;
        DevHost.host = host;
        DevDefaults.store = host.defaults;
        DeveloperResponseMedia.clear();
    }

    public bool isOpen(WKWebView webView)
    {
        return (DeveloperTools.shared.isOpen(on: webView) || (shared[new ObjectIdentifier(webView)] != null));
    }

    public void setDockSize(double size, WKWebView webView)
    {
        DeveloperTools.shared.setDockSize(size, vertical: DeveloperTools.shared.dockPosition.vertical);
    }

    public void perform(string command, Dictionary<string, Any> arguments, WKWebView? webView, Action completion)
    {
        FullAutomation.perform(command, arguments, webView, plugin: this, completion: completion);
    }
}

internal struct DeveloperToolsRoot : View
{
    public DeveloperToolsSession session;

    public DeveloperTools tools;
}
