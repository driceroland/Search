// Generated from Tests/SearchTests/ExtensionPopupSizingTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionPopupSizingTests
{
    [global::Xunit.Fact]
    public async Task testScrollbarDoesNotBecomeThePopupsExplicitWidth()
    {
        await eitherScrollBars(() => await this.scrollbarDoesNotBecomeThePopupsExplicitWidth());
    }

    [global::Xunit.Fact]
    public async Task testExplicitWidthCanShrinkAndGrowWithScrollbars()
    {
        await eitherScrollBars(() => await this.explicitWidthCanShrinkAndGrowWithScrollbars());
    }

    [global::Xunit.Fact]
    public async Task testFlexibleDelayedAndOversizedContent()
    {
        await eitherScrollBars(() => await this.flexibleDelayedAndOversizedContent());
    }
}

private static class ScrollerStyleOverride
{
    private static IMP? original;
}
