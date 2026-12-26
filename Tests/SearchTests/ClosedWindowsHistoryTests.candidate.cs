// Generated from Tests/SearchTests/ClosedWindowsHistoryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ClosedWindowsHistoryTests
{
    private Session.Shape row(List<string> urls, List<string> pinned = new List<string> {  })
    {
        var tabs = urls.map((url) => new Session.Entry(url: url, title: url, pin: (pinned.contains(url) ? "p" : null)));
        return new Session.Shape(tabs: tabs, active: 0);
    }

    private WindowRecord @record(Guid space = Space.firstID, Session.Shape shape)
    {
        var @record = new WindowRecord(space: space);
        @record.rows[space.uuidString] = shape;
        return @record;
    }

    [global::Xunit.Fact]
    public void testClearingATimeRangeLeavesOlderClosedWindows()
    {
        var profile = Guid.NewGuid();
        var old = @record(row(new[] { "https://old.example" }));
        old.id = Guid.NewGuid();
        ClosedWindows.remember(old, profileID: profile);
        Thread.sleep(forTimeInterval: 0.02);
        var cutoff = DateTimeOffset.UtcNow;
        Thread.sleep(forTimeInterval: 0.02);
        var recent = @record(row(new[] { "https://recent.example" }));
        recent.id = Guid.NewGuid();
        ClosedWindows.remember(recent, profileID: profile);
        ClosedWindows.forgetClosed(spaces: new[] { Space.firstID }, since: cutoff);
        var left = ClosedWindows.all(profileID: profile);
        ((Action)(() => { var __swiftActual3 = left.count; var __swiftExpected3 = 1; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = left.first?.@record.rows[Space.firstID.uuidString]?.tabs.first?.url; var __swiftExpected4 = "https://old.example"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }
}
