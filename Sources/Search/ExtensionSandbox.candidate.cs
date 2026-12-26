// Generated from Sources/Search/ExtensionSandbox.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class ExtensionSandbox : NSObject, WKURLSchemeHandler
{
    public readonly string id;

    public readonly Uri folder;

    public readonly HashSet<string> pages;

    public ExtensionSandbox(string id, Uri folder, HashSet<string> pages)
    {
        this.id = id;
        this.folder = folder;
        this.pages = pages;
    }

    public void webView(WKWebView webView, WKURLSchemeTask stop)
    {
    }
}
