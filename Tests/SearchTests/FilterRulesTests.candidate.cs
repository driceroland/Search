// Generated from Tests/SearchTests/FilterRulesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FilterRulesTests
{
    [global::Xunit.Fact]
    public void testCosmeticExceptionsRunBeforeNetworkRules()
    {
        var result = convertSingleChunk("@@||site.test^$elemhide\n@@||site.test^$generichide\nsite.test##.site\n##.generic\nads.js");
        ((Action)(() => { var __swiftActual16 = result.skipped; var __swiftExpected16 = 0; global::Xunit.Assert.Equal(__swiftExpected16, __swiftActual16); }))();
        ((Action)(() => { var __swiftActual17 = result.rules.map(action); var __swiftExpected17 = new[] { "css-display-none", "ignore-previous-rules", "css-display-none", "ignore-previous-rules", "block" }; global::Xunit.Assert.Equal(__swiftExpected17, __swiftActual17); }))();
        global::Xunit.Assert.NotNull(trigger(result.rules[1])["if-top-url"]);
        global::Xunit.Assert.NotNull(trigger(result.rules[3])["if-top-url"]);
    }

    [global::Xunit.Fact]
    public void testCommentsAndUnsupportedLines()
    {
        var result = convertSingleChunk("[Adblock Plus 2.0]\n! A comment\n\nsupported\na.com##+js(something)\na.com#?#.procedural\na.com##p:has-text(Example)\na.com##^script\na.com#@#.slot\nthing$redirect=noop\nthing$csp=none\nthing$removeparam=x\nthing$header=x\nthing$domain=a.com|~b.com\n/x|y/\n/x{4}/\n/\\d+/\n/\\btrack/\ncafé");
        ((Action)(() => { var __swiftActual20 = result.rules.count; var __swiftExpected20 = 1; global::Xunit.Assert.Equal(__swiftExpected20, __swiftActual20); }))();
        ((Action)(() => { var __swiftActual21 = result.skipped; var __swiftExpected21 = 15; global::Xunit.Assert.Equal(__swiftExpected21, __swiftActual21); }))();
    }
}
