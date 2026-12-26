// Generated from Tests/SearchTests/ContactFillTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ContactFillTests
{
    private List<NSObject> holding = new List<NSObject> {  };

    private static readonly Dictionary<string, string> card = new Dictionary<string, string> { ["name"] = "Ada Lovelace", ["given-name"] = "Ada", ["family-name"] = "Lovelace", ["organization"] = "Engines Ltd", ["email"] = "ada@example.test", ["tel"] = "+44 20 7946 0000", ["street-address"] = "12 St James's Square\nFlat 3", ["address-line1"] = "12 St James's Square", ["address-line2"] = "Flat 3", ["address-level2"] = "London", ["address-level1"] = "Greater London", ["postal-code"] = "SW1Y 4JH", ["country"] = "GB", ["country-name"] = "United Kingdom" };

    private static readonly string checkout = "<form id=\"ship\">\n  <input id=\"full\" autocomplete=\"shipping name\">\n  <input id=\"mail\" type=\"email\" autocomplete=\"email\">\n  <input id=\"phone\" autocomplete=\"shipping tel\">\n  <input id=\"line1\" autocomplete=\"shipping address-line1\">\n  <input id=\"line2\" autocomplete=\"shipping address-line2\">\n  <input id=\"city\" autocomplete=\"shipping address-level2\">\n  <input id=\"zip\" autocomplete=\"shipping postal-code\">\n  <select id=\"country\" autocomplete=\"shipping country\">\n    <option value=\"\">Choose…</option><option value=\"FR\">France</option><option value=\"GB\">United Kingdom</option>\n  </select>\n  <input id=\"hidden\" name=\"email_confirm\" autocomplete=\"email\" style=\"opacity:0\">\n  <input id=\"gone\" autocomplete=\"tel\" style=\"position:absolute;left:-9999px\">\n</form>";

    [global::Xunit.Fact]
    public async Task testBoxesThatAreNotYoursAreLeftAlone()
    {
        var web = await page("<form><label for=\"p\">Project name</label><input id=\"p\" name=\"name\"><textarea name=\"description\"></textarea></form>\n<form><label for=\"n\">Name</label><input id=\"n\" name=\"name\"><label for=\"o\">Organization</label><input id=\"o\" name=\"org\"></form>\n<form><input id=\"u\" name=\"username\" placeholder=\"Username\"><input type=\"password\"></form>\n<form role=\"search\"><input id=\"s\" name=\"q\" placeholder=\"Search\"></form>\n<form><input id=\"cc\" autocomplete=\"cc-name\" placeholder=\"Name on card\"><input autocomplete=\"cc-number\"></form>\n<form><label for=\"t\">Title</label><input id=\"t\" name=\"title\"><label for=\"m\">Message</label><textarea id=\"m\" name=\"message\"></textarea></form>");
        foreach (var id in new[] { "p", "n", "u", "s", "cc", "t", "m" })
        {
            var got = await call(web, $"return window.__officeForms.contactVerdict(document.getElementById('{(id)}'));");
            global::Xunit.Assert.True((got) is null, $"#{(id)} is not offered your card");
        }
    }

    private sealed class Quiet : NSObject, WKScriptMessageHandler
    {
        public void userContentController(WKUserContentController controller, WKScriptMessage didReceive)
        {
        }
    }

    private sealed class Heard : NSObject, WKScriptMessageHandler
    {
        public List<Dictionary<string, Any>> focus = new List<Dictionary<string, Any>> {  };
    }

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
            await withCheckedThrowingContinuation((__swiftArg6_0) => { this.continuation = __swiftArg6_0; });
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
