// Generated from Tests/SearchTests/PageSaveTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PageSaveTests
{
    private List<Browser> browsers = new List<Browser> {  };

    private List<Uri> pages = new List<Uri> {  };

    private async Task<Uri> save(Search.Tab tab, Browser @in)
    {
        var @file = FileManager.@default.temporaryDirectory.appendingPathComponent($"Search-Page-{(Guid.NewGuid().uuidString)}.webarchive");
        var worked = await withCheckedContinuation((continuation) => @in.savePage(tab, to: @file, (__swiftArg1_0) => continuation.resume(returning: __swiftArg1_0)));
        global::Xunit.Assert.True(worked);
        return @file;
    }
}
