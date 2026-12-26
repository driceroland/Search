// Generated from Tests/SearchTests/SiteStylesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SiteStylesTests
{
    [global::Xunit.Fact]
    public void testASiteIsItsHostWithoutWww()
    {
        ((Action)(() => { var __swiftActual1 = SiteStyles.host(of: new URL(@string: "https://www.Example.com/a?b")); var __swiftExpected1 = "example.com"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = SiteStyles.host(of: new URL(@string: "http://news.example.com/")); var __swiftExpected2 = "news.example.com"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = SiteStyles.host(of: new URL(@string: "https://www2.example.com/")); var __swiftExpected3 = "www2.example.com"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        global::Xunit.Assert.True((SiteStyles.host(of: new URL(@string: "about:blank"))) is null, "not a website");
        global::Xunit.Assert.Null(SiteStyles.host(of: new URL(@string: "file:///Users/someone/page.html")));
        global::Xunit.Assert.Null(SiteStyles.host(of: null));
    }

    private JSContext page()
    {
        var context = (new JSContext() ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        context.evaluateScript("var root = { kids: [], appendChild: function (el) {\n  this.kids = this.kids.filter(function (k) { return k !== el; }); this.kids.push(el); } };\nvar document = {\n  readyState: 'complete', documentElement: root,\n  getElementById: function (id) { return root.kids.filter(function (k) { return k.id === id; })[0] || null; },\n  createElement: function (tag) { return { tag: tag, id: '', textContent: '' }; },\n  addEventListener: function () {}\n};\nvar window = this;");
        return context;
    }
}
