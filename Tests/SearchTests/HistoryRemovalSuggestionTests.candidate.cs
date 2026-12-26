// Generated from Tests/SearchTests/HistoryRemovalSuggestionTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class HistoryRemovalSuggestionTests
{
    [global::Xunit.Fact]
    public void testRemovingLastPageAlsoRemovesTheHiddenHomeFromTheFieldAndDisk()
    {
        string @file = $"remove-home-{(Guid.NewGuid())}.json";
        var history = new History(@file: @file);
        try
        {
            history.settleLoad();
            var page = (new URL(@string: "https://glacier-notes.example/walk?day=1#map") ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
            history.@record(page, title: "Walking notes");
            string typed = "glacier-not";
            var matches = history.suggestions(@for: typed);
            global::Xunit.Assert.NotNull(history.completion(@for: typed, among: matches));
            ((Action)(() => { var __swiftActual1 = history.everything().count; var __swiftExpected1 = 1; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
            history.forget((history.everything().first ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).key);
            global::Xunit.Assert.True(history.everything().isEmpty);
            global::Xunit.Assert.True(history.suggestions(@for: typed).isEmpty);
            global::Xunit.Assert.Null(history.completion(@for: typed, among: history.suggestions(@for: typed)));
            history.flush();
            var restored = new History(@file: @file);
            try
            {
                restored.settleLoad();
                global::Xunit.Assert.True(restored.suggestions(@for: typed).isEmpty);
            }
            finally
            {
                restored.retire();
            }
        }
        finally
        {
            history.retire();
        }
    }
}
