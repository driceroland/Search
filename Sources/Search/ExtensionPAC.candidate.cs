// Generated from Sources/Search/ExtensionPAC.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class PACPage : NSObject, WKUIDelegate, WKNavigationDelegate
{
    private WKWebView? web;

    private bool loaded = false;

    private CheckedContinuation<bool, Never>? opened;

    private bool busy = false;

    private List<CheckedContinuation<void, Never>> waiting = new List<CheckedContinuation<void, Never>> {  };

    private readonly Func<string, string?> lookUp;

    private DispatchWorkItem? idle;

    public static readonly double rest = 120.0;

    public static readonly string html = "<!doctype html><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-eval'\">";

    public static readonly string sealedCheck = "(function () {\n  var f = document.createElement(\"iframe\"); document.documentElement.appendChild(f);\n  var w = f.contentWindow, names = [\"RTCPeerConnection\", \"webkitRTCPeerConnection\"];\n  var open = names.some(function (n) { return typeof window[n] !== \"undefined\" || (w && typeof w[n] !== \"undefined\"); });\n  f.remove();\n  return open ? \"open\" : \"sealed\";\n})()";

    public PACPage(Func<string, string?> lookUp)
    {
        this.lookUp = lookUp;
    }

    private void open(bool fine)
    {
        opened?.resume(returning: fine);
        opened = null;
    }

    public void stop()
    {
        idle?.cancel();
        if (!((web is { } __swiftOptional3)))
        {
            return;
        }
        var pid = process;
        this.web = null;
        loaded = false;
        __swiftOptional3.uiDelegate = null;
        __swiftOptional3.navigationDelegate = null;
        if ((pid is { } __swiftOptional4) && (__swiftOptional4 != getpid()) && Self.isWebContent(__swiftOptional4))
        {
            Darwin.kill(__swiftOptional4, SIGKILL);
        }
        var ask = new NSSelectorFromString("_killWebContentProcess");
        if (__swiftOptional3.responds(to: ask))
        {
            __swiftOptional3.perform(ask);
        }
    }

    public void webView(WKWebView webView, WKNavigation didFinish)
    {
        open(true);
    }

    public void webView(WKWebView webView, WKNavigation didFail, Error withError)
    {
        open(false);
    }

    public void webView(WKWebView webView, WKNavigation didFailProvisionalNavigation, Error withError)
    {
        open(false);
    }

    public WKWebView? webView(WKWebView webView, WKWebViewConfiguration createWebViewWith, WKNavigationAction @for, WKWindowFeatures windowFeatures)
    {
        return null;
    }

    public void webView(WKWebView webView, string runJavaScriptAlertPanelWithMessage, WKFrameInfo initiatedByFrame, Action completionHandler)
    {
        completionHandler();
    }

    public void webView(WKWebView webView, string runJavaScriptConfirmPanelWithMessage, WKFrameInfo initiatedByFrame, Action<bool> completionHandler)
    {
        completionHandler(false);
    }
}
