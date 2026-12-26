// Generated from Tests/SearchTests/RedirectGroupsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class RedirectGroupsTests
{
    [global::Xunit.Fact]
    public void testChoicesKeepTheirBrackets()
    {
        var @out = (expand("^https?://example\\.(com|org)/(.*)") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual1 = @out.patterns; var __swiftExpected1 = new[] { "^https?://example\\.(com)/(.*)", "^https?://example\\.(org)/(.*)" }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.False((@out.renumbered), "\\2 still names the path");
    }

    [global::Xunit.Fact]
    public void testAnOptionalUncountedGroupIsNumbered()
    {
        var @out = (expand("^https?://(?:www\\.)?example\\.(com|org)/(.*)") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual2 = @out.patterns.first; var __swiftExpected2 = "^https?://(www\\.)?example\\.(com)/(.*)"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        global::Xunit.Assert.False(@out.renumbered);
        ((Action)(() => { var __swiftActual3 = numbered("^https?://(?:www\\.)?example\\.(com|org)/(.*)", "https://\\1.example/\\2"); var __swiftExpected3 = "https://\\2.example/\\3"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testClickbaitRemoversRuleIsMovedPastTheOptionalPart()
    {
        string pattern = "^https://i[19]?\\.ytimg\\.com/(vi|vi_webp)/([^/]+)/(?:default|hqdefault|mqdefault|sddefault|hq720)(?:_custom_[0-9]+)?\\.(jpg|webp)(.*)";
        ((Action)(() => { var __swiftActual4 = numbered(pattern, "https://i.ytimg.com/\\1/\\2/hq1.\\3\\4"); var __swiftExpected4 = "https://i.ytimg.com/\\1/\\2/hq1.\\4\\5"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testAGroupAddedAroundAnotherComesBeforeIt()
    {
        var @out = (expand("^x(?:(a)b)?/(c|d)") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual5 = @out.patterns.first; var __swiftExpected5 = "^x((a)b)?/(c)"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = numbered("^x(?:(a)b)?/(c|d)", "\\1-\\2"); var __swiftExpected6 = "\\2-\\3"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public void testAnOptionalPartInsideAChoiceLeavesTheRuleWhole()
    {
        var @out = (expand("^(?:p(?:q)?|r)/(z)") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.True(@out.renumbered);
    }

    [global::Xunit.Fact]
    public void testPastNineIsLeftWholeAndAWrittenBackslashIsText()
    {
        global::Xunit.Assert.Null(numbered("^(?:a)?(b)(c)(d)(e)(f)(g)(h)(i)(j)(k|l)", "\\9"));
        ((Action)(() => { var __swiftActual7 = numbered("^(?:a)?(b|c)", "\\\\1\\1"); var __swiftExpected7 = "\\\\1\\2"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }
}
