// Generated from Tests/SearchTests/PasswordOfferShapesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PasswordOfferShapesTests
{
    private List<NSObject> holding = new List<NSObject> {  };

    private Heard? listening;

    private static readonly string signIn = "<!doctype html><meta charset=utf-8><title>sign in</title>\n<div id=box>\n  <input id=user type=email autocomplete=username placeholder=\"Email\">\n  <input id=pass type=password autocomplete=current-password placeholder=\"Password\">\n  <button id=go type=button>Se connecter</button>\n</div>\n<script>\n  function typeInto(id, text) {\n    var el = document.getElementById(id);\n    el.focus();\n    el.value = text;\n    el.dispatchEvent(new InputEvent('input', { bubbles: true, data: text, inputType: 'insertText' }));\n  }\n</script>";

    private async Task<Any?> search(WKWebView web, string body, Dictionary<string, Any> arguments = new Dictionary<string, Any> {  })
    {
        return await run(web, body, arguments, Web.world);
    }

    private sealed class Heard : NSObject, WKScriptMessageHandler
    {
        public List<Dictionary<string, Any>> heard = new List<Dictionary<string, Any>> {  };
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
