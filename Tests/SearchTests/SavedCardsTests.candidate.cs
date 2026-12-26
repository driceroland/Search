// Generated from Tests/SearchTests/SavedCardsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SavedCardsTests
{
    private List<NSObject> holding = new List<NSObject> {  };

    [global::Xunit.Fact]
    public void testCleaningWhatWasTyped()
    {
        ((Action)(() => { var __swiftActual1 = CardNumber.clean("4242 4242 4242 4242"); var __swiftExpected1 = "4242424242424242"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = CardNumber.clean("4242-4242-4242-4242"); var __swiftExpected2 = "4242424242424242"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        global::Xunit.Assert.True((CardNumber.clean("4242 4242 4242 424a")) is null, "a letter is no card");
        global::Xunit.Assert.True((CardNumber.clean("4242")) is null, "too few digits");
        global::Xunit.Assert.Null(CardNumber.clean(""));
        ((Action)(() => { var __swiftActual3 = CardNumber.masked("4242"); var __swiftExpected3 = "•••• 4242"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testSavedAddressesMakeRowsLikeTheContactsCard()
    {
        var place = new SavedAddress(name: "Ada Lovelace", street: "12 St James's Square\nFlat 3", city: "London", postalCode: "SW1Y 4JH", country: "GB", email: "ada@example.test");
        ((Action)(() => { var __swiftActual4 = place.fields["address-line1"]; var __swiftExpected4 = "12 St James's Square"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = place.fields["address-line2"]; var __swiftExpected5 = "Flat 3"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = place.fields["given-name"]; var __swiftExpected6 = "Ada"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        global::Xunit.Assert.False((place.fields["country-name"]?.isEmpty ?? true));
        var rows = SavedAddress.offers(new[] { place }, @for: "postal-code");
        ((Action)(() => { var __swiftActual7 = rows.first?.title; var __swiftExpected7 = "SW1Y 4JH"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        global::Xunit.Assert.True((rows.first?.id.hasPrefix("saved-") == true));
        global::Xunit.Assert.True((SavedAddress.offers(new[] { place }, @for: "tel").isEmpty), "no phone, no row under a phone box");
        global::Xunit.Assert.True(new SavedAddress().isEmpty);
    }

    [global::Xunit.Fact]
    public void testWhereCardsAreOffered()
    {
        global::Xunit.Assert.True(offers("https://shop.example.com/checkout"));
        global::Xunit.Assert.False((offers("https://shop.example.com/checkout", privateTab: true)), "never in a private tab");
        global::Xunit.Assert.False((offers("https://shop.example.com/checkout", agent: true)), "never in an agent's tab");
        global::Xunit.Assert.False((offers("http://shop.example.com/checkout")), "never over plain http");
        global::Xunit.Assert.True((offers("http://127.0.0.1:8840/checkout")), "a test run's loopback shop");
        global::Xunit.Assert.False((CardGate.secure(scheme: "http", host: "127.0.0.1", testing: false)), "never in a release");
        global::Xunit.Assert.False(CardGate.secure(scheme: "http", host: "shop.localhost", testing: false));
        global::Xunit.Assert.True(CardGate.secure(scheme: "https", host: "shop.example.com", testing: false));
        global::Xunit.Assert.True(offers("http://shop.localhost:8840/"));
        global::Xunit.Assert.False(offers("file:///Users/me/checkout.html"));
        global::Xunit.Assert.False(offers("webkit-extension://abc/popup.html"));
    }

    [global::Xunit.Fact]
    public void testWhichFramesMayTakeACard()
    {
        string shop = "https://shop.example.com/checkout";
        global::Xunit.Assert.True((offers(shop, frame: "https://shop.example.com/pay")), "the page's own origin");
        global::Xunit.Assert.True((offers(shop, frame: "https://pay.example.com/")), "a frame of the same site");
        global::Xunit.Assert.True((offers(shop, frame: "https://js.stripe.com/v3/elements-inner-card.html")), "Stripe's frame");
        global::Xunit.Assert.True((offers(shop, frame: "https://assets.braintreegateway.com/web/hosted-fields")), "Braintree's");
        global::Xunit.Assert.False((offers(shop, frame: "https://ads.example.net/")), "any other site's frame: never");
        global::Xunit.Assert.False((offers(shop, frame: "https://js.stripe.com.evil.test/")), "a look-alike host");
        global::Xunit.Assert.False((offers(shop, frame: "https://notstripe.com/")), "a look-alike name");
        global::Xunit.Assert.True((offers(shop, frame: "https://checkoutshopper-live.adyen.com/checkoutshopper/securedfields/")), "Adyen's");
        global::Xunit.Assert.True((offers(shop, frame: "https://checkoutshopper-live-us.adyen.com/")), "Adyen's regional host");
        foreach (var host in new[] { "https://paypal.com/", "https://checkout.com/", "https://chargebee.com/", "https://recurly.com/", "https://braintreegateway.com/", "https://evil.adyen.com/", "https://checkoutshopper-live.adyen.com.evil.test/", "https://stripe.com/", "https://www.paypal.com.evil.test/" })
        {
            global::Xunit.Assert.False((offers(shop, frame: host)), $"not a payment frame's own host: {(host)}");
        }
        global::Xunit.Assert.False((offers(shop, frame: "http://js.stripe.com/")), "a plain http frame in an https page");
        global::Xunit.Assert.False((offers(shop, privateTab: true, frame: "https://js.stripe.com/")), "a private tab's frame neither");
        global::Xunit.Assert.False((offers("http://127.0.0.1:8840/", frame: "http://localhost:8841/")), "another loopback origin isn't a payment service");
        global::Xunit.Assert.True((offers("http://127.0.0.1:8840/", frame: "http://localhost:8841/", extra: new[] { "http://localhost:8841" })), "unless a test run names it one");
    }

    private static readonly string checkout = "<form id=\"pay\">\n  <input id=\"number\" autocomplete=\"cc-number\" inputmode=\"numeric\">\n  <input id=\"exp\" autocomplete=\"cc-exp\" placeholder=\"MM / YY\" maxlength=\"7\">\n  <input id=\"csc\" autocomplete=\"cc-csc\">\n  <input id=\"holder\" autocomplete=\"cc-name\">\n  <input id=\"trap\" autocomplete=\"cc-number\" style=\"opacity:0\">\n  <button>Pay</button>\n</form>\n<form id=\"ship\">\n  <input id=\"street\" autocomplete=\"shipping address-line1\">\n</form>";

    private sealed class Quiet : NSObject, WKScriptMessageHandler
    {
        public void userContentController(WKUserContentController controller, WKScriptMessage didReceive)
        {
        }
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
            await withCheckedThrowingContinuation((__swiftArg8_0) => { this.continuation = __swiftArg8_0; });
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
