// Generated from Tests/DuskHarness.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Tests;

private sealed class DuskHarness : NSObject, NSApplicationDelegate, WKScriptMessageHandler
{
    private record struct Fixture(string name, string html, bool dark, bool shown, Dictionary<string, bool> sites, Dictionary<string, bool> seen, List<string> kept, List<string> turned, string mode, string? finish, List<string> looks, Dictionary<string, bool> frames, double settle, bool served)
    {
        public string name { get; init; } = name;
        public string html { get; init; } = html;
        public bool dark { get; init; } = dark;
        public bool shown { get; init; } = shown;
    }

    private long failures = 0;

    private List<Dictionary<string, Any>> told = new List<Dictionary<string, Any>> {  };

    private List<WKFrameInfo> frameInfos = new List<WKFrameInfo> {  };

    private bool pageOn = false;

    private readonly Uri? shots = CommandLine.arguments.dropFirst().first.map((__swiftArg1_0) => new URL(fileURLWithPath: __swiftArg1_0));

    private static readonly string card = "<h2>A light page</h2>\n<div style=\"background:#f3f6fb;border:1px solid #d8dee9;padding:12px;border-radius:8px\">Text with a <a href=#>link</a></div>\n<p><img width=80 height=40 src=\"data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='80' height='40'%3E%3Crect width='40' height='40' fill='%23e53935'/%3E%3Crect x='40' width='40' height='40' fill='%23fdd835'/%3E%3C/svg%3E\"> a picture, which keeps its colours</p>";

    private static string script()
    {
        var page = constant("static let script", @in: "Dusk.swift");
        return page.replacingOccurrences(of: "/*COLOURS*/", with: constant("static let engine", @in: "DuskColours.swift"));
    }
}

private sealed class OtherOrigin : NSObject, WKURLSchemeHandler
{
    public static readonly string css = ".cdn{background:#fff;color:#111;border:2px solid #ddd}.cdn-card{background:#f4f4f4}.cdn-page{background:#fff;color:#1d1e1c}.cdn-same{color:#1d1e1c}.cdn-pills>a{color:#000 !important;background:#fff !important}html.cdn-root{background:#fff;color:#222}";

    public static string page = "";

    public void webView(WKWebView webView, WKURLSchemeTask stop)
    {
    }
}
