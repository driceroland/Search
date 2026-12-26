// Generated from Sources/Search/MeetPiP.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class MeetPiP
{
    public static bool on = false;

    public static readonly HashSet<string> hosts = new[] { "meet.google.com" };

    public static readonly string testHostKey = "meetPiP.testHost";

    public static bool grants(Uri? page, string asker)
    {
        return (applies(page) && applies(new URL(@string: asker)));
    }

    public static readonly string enter = "window.dispatchEvent(new CustomEvent('__searchDocPiP:enter')); 1";
}

internal sealed class MeetPiPRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeMeetPiP";
}

internal sealed class MeetPiPWindow : NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate
{
    public static List<MeetPiPWindow> all = new List<MeetPiPWindow> {  };

    public readonly Guid openerID;

    public readonly MeetPiPWebView web;

    public readonly MeetPiPContainerView container;

    public readonly NSPanel panel;

    public MeetPiPBackButton backButton
    {
        get
        {
            return container.backButton;
        }
    }

    public readonly bool auto;

    public readonly string host;

    private bool closing = false;

    public static bool shows
    {
        get
        {
            return (!Store.testing);
        }
    }

    private static NSSize smallestFrame
    {
        get
        {
            return MeetPiP.smallest;
        }
    }

    public void back()
    {
        if (!(((ProcessInfo.processInfo.systemUptime - web.clicked) < 1)))
        {
            return;
        }
        returnToTab();
    }

    public void returnToTab()
    {
        if (!((browser is { } __swiftOptional5)))
        {
            return;
        }
        var id = openerID;
        close();
        __swiftOptional5.showCall(id);
    }

    public static NSSize fit(NSSize size, NSRect @in)
    {
        var most = new NSSize(width: Math.Min(MeetPiP.largest.width, (@in.width / 2)), height: Math.Min(MeetPiP.largest.height, (@in.height * 0.7)));
        return new NSSize(width: Math.Min(Math.Max(size.width, MeetPiP.smallest.width), most.width), height: Math.Min(Math.Max(size.height, MeetPiP.smallest.height), most.height));
    }

    public void windowWillClose(Notification notification)
    {
        close();
    }

    public void webViewDidClose(WKWebView webView)
    {
        close();
    }

    public WKWebView? webView(WKWebView webView, WKWebViewConfiguration createWebViewWith, WKNavigationAction @for, WKWindowFeatures windowFeatures)
    {
        return null;
    }

    public void webView(WKWebView webView, Action<CGRect> getWindowFrameWithCompletionHandler)
    {
        getWindowFrameWithCompletionHandler(panel.frame);
    }

    public void webView(WKWebView webView, CGRect setWindowFrame)
    {
        var screen = (panel.screen?.visibleFrame ?? (NSScreen.main?.visibleFrame ?? panel.frame));
        var size = Self.fit(setWindowFrame.size, @in: screen);
        var old = panel.frame;
        panel.setFrame(new NSRect(x: (old.maxX - size.width), y: old.minY, width: size.width, height: size.height), display: Self.shows);
    }
}

internal sealed class MeetPiPWebView : WKWebView
{
    public TimeInterval clicked = (-TimeInterval.infinity);

    private (NSPoint mouse, NSPoint origin)? grab;

    private bool moving = false;
}

internal sealed class MeetPiPContainerView : NSView
{
    public readonly MeetPiPWebView web;

    public bool controlsVisible = false;

    private static readonly double buttonSize = 28;

    private static readonly double buttonInset = 8;

    public void setControlsVisible(bool visible)
    {
        controlsVisible = visible;
        double alpha = (visible ? 1 : 0);
        if (Store.testing)
        {
            backButton.alphaValue = alpha;
            return;
        }
        NSAnimationContext.runAnimationGroup((context) => { context.duration = Motion.seconds(0.16); backButton.animator().alphaValue = alpha; });
    }
}
