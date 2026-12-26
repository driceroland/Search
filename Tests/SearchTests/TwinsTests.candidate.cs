// Generated from Tests/SearchTests/TwinsTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TwinsTests
{
    private Session.Entry entry(string path, Guid? twin = null, string? pin = null, Guid? group = null)
    {
        return new Session.Entry(url: $"https://{(path)}.example/", title: path, pin: pin, name: null, home: null, groupID: group, twinID: twin);
    }

    private TwinDef def(Guid id, string path, string? name = null, Guid? group = null)
    {
        return new TwinDef(id: id, url: $"https://{(path)}.example/", title: path.uppercased(), name: name, group: group);
    }

    [global::Xunit.Fact]
    public void testOffTheFileIsWhatItWas()
    {
        var plain = new JSONEncoder().encode(entry("a"));
        global::Xunit.Assert.False(new String(decoding: plain, @as: UTF8.self).contains("twinID"));
        var twinned = new JSONEncoder().encode(entry("a", twin: a));
        ((Action)(() => { var __swiftActual2 = new JSONDecoder().decode(Session.Entry.self, from: twinned).twinID; var __swiftExpected2 = a; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        global::Xunit.Assert.Null(new JSONDecoder().decode(Session.Entry.self, from: plain).twinID);
    }
}
