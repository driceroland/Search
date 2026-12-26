// Generated from Tests/SearchTests/AgentQuestionPlaceTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class AgentQuestionPlaceTests
{
    [global::Xunit.Fact]
    public void testNamedPlace()
    {
        var text = AgentQuestion.detail(program: "Terminal", askedFor: "Work");
        global::Xunit.Assert.True(text.contains("It asked to work in Work."));
        global::Xunit.Assert.False(text.contains("didn't say"));
    }

    [global::Xunit.Fact]
    public void testNoPlaceIsSaidPlainly()
    {
        var text = AgentQuestion.detail(program: "", askedFor: null);
        global::Xunit.Assert.True(text.hasPrefix("It didn't say where to work, so it works in this window's space and profile."));
    }
}
