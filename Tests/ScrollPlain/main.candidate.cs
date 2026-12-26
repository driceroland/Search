// Generated from Tests/ScrollPlain/main.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.ScrollPlain;

internal sealed class Loaded : NSObject, WKNavigationDelegate
{
    public Action? done;

    public void webView(WKWebView webView, WKNavigation didFinish)
    {
        done();
        done = null;
    }
}

internal static class mainFile
{
    public static CGPoint over()
    {
        var middle = web.convert(new NSPoint(x: web.bounds.midX, y: web.bounds.midY), to: null);
        return new CGPoint(x: middle.x, y: (((NSScreen.screens.first?.frame.maxY ?? 0)) - middle.y));
    }
}
