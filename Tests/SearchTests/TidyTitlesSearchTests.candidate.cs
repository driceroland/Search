// Generated from Tests/SearchTests/TidyTitlesSearchTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TidyTitlesSearchTests
{
    private readonly string raw = "Screen sharing pill: add a ✕ to hide it by harshith-ashok · Pull Request #1592 · driceroland/Search";

    private void until(string what, Func<bool> done)
    {
        var end = DateTimeOffset.UtcNow.addingTimeInterval(3);
        while ((!done)() && (DateTimeOffset.UtcNow < end))
        {
            RunLoop.main.run(until: DateTimeOffset.UtcNow.addingTimeInterval(0.02));
        }
        global::Xunit.Assert.True((done()), what);
    }
}
