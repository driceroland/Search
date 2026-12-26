// Generated from Tests/SearchTests/FormFieldCorpusTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FormFieldCorpusTests
{
    private record struct Fixture(string @file, Uri url, string expect, bool? name, bool code, string html)
    {
        public string @file { get; init; } = @file;
        public Uri url { get; init; } = url;
        public string expect { get; init; } = expect;
        public bool? name { get; init; } = name;
        public bool code { get; init; } = code;
        public string html { get; init; } = html;
    }

    private List<NSObject> holding = new List<NSObject> {  };

    private Quiet? listening;

    [global::Xunit.Fact]
    public void testOnlyARealSignInReachesTheSitesOtherHosts()
    {
        string console = "console.cloud.google.com";
        global::Xunit.Assert.True(Vault.belongs("accounts.google.com", to: console, wide: true));
        global::Xunit.Assert.False(Vault.belongs("accounts.google.com", to: console, wide: false));
        global::Xunit.Assert.True(Vault.belongs(console, to: console, wide: false));
        global::Xunit.Assert.False((Vault.belongs("google.co.uk", to: console, wide: true)), "another site is never offered");
        global::Xunit.Assert.True(ApplePasswords.belongs(new[] { "https://accounts.google.com" }, to: console, wide: true));
        global::Xunit.Assert.False(ApplePasswords.belongs(new[] { "https://accounts.google.com" }, to: console, wide: false));
        global::Xunit.Assert.True(ApplePasswords.belongs(new[] { "https://www.console.cloud.google.com/" }, to: console, wide: false));
    }

    private sealed class InlineTestWindow : NSWindow
    {
        public bool testKey = true;
    }

    private async Task<WKWebView> load(string @file)
    {
        var fixture = (Self.corpus().first((__swiftArg3_0) => (__swiftArg3_0.@file == @file)) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        return await load(fixture);
    }

    private sealed class Quiet : NSObject, WKScriptMessageHandler
    {
        public List<Dictionary<string, Any>> heard = new List<Dictionary<string, Any>> {  };

        public WKFrameInfo? focusFrame;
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
