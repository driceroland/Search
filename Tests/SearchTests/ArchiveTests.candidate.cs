// Generated from Tests/SearchTests/ArchiveTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ArchiveTests
{
    private List<string> files = new List<string> {  };

    private Archive fresh()
    {
        string name = $"archive-test-{(Guid.NewGuid().uuidString)}.json";
        files.append(name);
        return new Archive(@file: name);
    }

    [global::Xunit.Fact]
    public void testSurvivesARelaunch()
    {
        var archive = fresh();
        var closed = new Date(timeIntervalSince1970: ((DateTimeOffset.UtcNow.timeIntervalSince1970 - 600)).rounded());
        archive.add(site(1), title: "One", at: closed.addingTimeInterval((-1)));
        archive.add(site(2), title: "Two", at: closed);
        Disk.drain();
        var again = new Archive(@file: archive.@file.lastPathComponent);
        ((Action)(() => { var __swiftActual1 = again.tabs; var __swiftExpected1 = archive.tabs; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = again.tabs.first?.closed; var __swiftExpected2 = closed; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        again.clear();
        Disk.drain();
        global::Xunit.Assert.True(new Archive(@file: archive.@file.lastPathComponent).tabs.isEmpty);
    }
}
