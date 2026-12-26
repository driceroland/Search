// Generated from Tests/SearchTests/PanelFrameFallbackTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PanelFrameFallbackTests
{
    private string? script(string text)
    {
        return PanelFrameFallback.script(@for: new URL(@string: text), hosts: PanelFrameFallback.claudeHosts);
    }

    [global::Xunit.Fact]
    public void testClaudesPanelFrameGetsTheFallback()
    {
        foreach (var text in new[] { "https://claude.ai/cic/new?surface=cic_sidepanel", "https://claude.ai/cic", "https://CLAUDE.ai/cic/new", "https://preview.claude.ai/cic/new?surface=cic_sidepanel" })
        {
            var found = script(text);
            global::Xunit.Assert.True((found) is not null, text);
            global::Xunit.Assert.True(((found?.contains("cic_sidepanel_cowork_unavailable") == true)), text);
            global::Xunit.Assert.True(((found?.contains("origin: \"https://claude.ai\"") == true)), text);
        }
    }

    [global::Xunit.Fact]
    public void testEveryOtherFrameIsLeftAlone()
    {
        foreach (var text in new[] { "https://claude.ai/new", "https://claude.ai/login?returnTo=%2Fcic%2Fnew", "https://claude.ai/cicada", "http://claude.ai/cic/new", "https://evil.example/cic/new", "https://claude.ai.evil.example/cic/new", "https://chatgpt.com/cic/new", "https://a.claude.ai/cic/new", "chrome-extension://fcoeoabgfenejglbffodgkkbkcdhcgfn/cic/x" })
        {
            global::Xunit.Assert.True((script(text)) is null, text);
        }
        global::Xunit.Assert.Null(PanelFrameFallback.script(@for: null));
    }

    [global::Xunit.Fact]
    public void testAStandInIsOnlyWhatTheTestNames()
    {
        global::Xunit.Assert.Null(script("http://localhost:8080/cic/new"));
        global::Xunit.Assert.NotNull(PanelFrameFallback.script(@for: new URL(@string: "http://localhost:8080/cic/new"), hosts: (PanelFrameFallback.claudeHosts + new[] { "localhost" })));
    }
}
