// Generated from Tests/SearchTests/ReaderTwinTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ReaderTwinTests
{
    private LocalPageServer server;

    private static readonly string markdown = "text/markdown; charset=utf-8";

    private static readonly string html = "text/html; charset=utf-8";

    private static readonly string theirStyles = "<link rel=\"stylesheet\" href=\"/page.css\">\n<style>ol { list-style: none } body { font-family: Papyrus }\n.sr-only { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0) }\n.mobile { display: none }</style>\n<style id=\"office-veil\">.cookie-bar { display: none !important }</style>";

    [global::Xunit.Fact]
    public async Task testAnAnswerThatIsNotMarkdownIsNoTwin()
    {
        var spa = await find("/spa");
        global::Xunit.Assert.Null(spa);
        var text = await find("/text");
        global::Xunit.Assert.Null(text);
    }

    [global::Xunit.Fact]
    public async Task testNotFoundIsNoTwin()
    {
        var twin = await find("/nothing");
        global::Xunit.Assert.Null(twin);
        global::Xunit.Assert.True(server.requests.contains("/nothing.md"));
    }

    private static readonly string inspect = "var reader = document.getElementById('office-reader');\nvar item = reader.querySelector('li');\nvar sheets = [];\ndocument.querySelectorAll('style, link[rel~=\"stylesheet\"]').forEach(function (s) { sheets.push(s.id || s.tagName); });\nreturn {\n  sheets: sheets,\n  listStyle: getComputedStyle(item).listStyleType,\n  listColour: getComputedStyle(item).color,\n  font: getComputedStyle(document.body).fontFamily,\n  text: reader.textContent,\n  inline: reader.querySelectorAll('[style]').length,\n  sources: reader.querySelectorAll('picture source').length\n};";

    private List<Loaded> holding = new List<Loaded> {  };

    private sealed class Loaded : NSObject, WKNavigationDelegate
    {
        private CheckedContinuation<void, Error>? continuation;

        private bool done = false;

        public async Task wait()
        {
            if (done)
            {
                return;
            }
            await withCheckedThrowingContinuation((__swiftArg1_0) => { this.continuation = __swiftArg1_0; });
        }

        public void webView(WKWebView webView, WKNavigation didFinish)
        {
            done = true;
            continuation?.resume();
            continuation = null;
        }

        public void webView(WKWebView webView, WKNavigation didFail, Error withError)
        {
            done = true;
            continuation?.resume(throwing: withError);
            continuation = null;
        }

        public void webView(WKWebView webView, WKNavigation didFailProvisionalNavigation, Error withError)
        {
            done = true;
            continuation?.resume(throwing: withError);
            continuation = null;
        }
    }
}
