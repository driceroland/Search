// Generated from Sources/DevToolsFull/DeveloperInspectorLink.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperInspectorLink
{
    private readonly NSObject inspector;

    public static bool available(WKWebView web)
    {
        return (new DeveloperInspectorLink(web) != null);
    }

    public void connect()
    {
        if (visible)
        {
            send("close");
        }
        send("connect");
    }

    public void hide()
    {
        send("hide");
    }

    public void close()
    {
        send("close");
    }

    public static bool isInspectorPage(Uri? url)
    {
        if (!((url is { } __swiftOptional2) && (__swiftOptional2.lastPathComponent == "Main.html")))
        {
            return false;
        }
        if ((__swiftOptional2.scheme == "inspector-resource"))
        {
            return ((__swiftOptional2.host()?.isEmpty != false) && (__swiftOptional2.path == "/Main.html"));
        }
        return ((__swiftOptional2.isFileURL && __swiftOptional2.path.hasPrefix("/System/")) && __swiftOptional2.path.contains("/WebInspectorUI.framework/"));
    }

    private void send(string name)
    {
        var selector = new NSSelectorFromString(name);
        if (!(inspector.responds(to: selector)))
        {
            return;
        }
        inspector.perform(selector);
    }
}
