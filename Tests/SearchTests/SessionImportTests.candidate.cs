// Generated from Tests/SearchTests/SessionImportTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SessionImportTests
{
    private void w16(ushort v, Data into)
    {
        into.append(checked((byte)((v & 0xFF))));
        into.append(checked((byte)((v >> 8))));
    }

    private Uri fixtureRoot()
    {
        var root = FileManager.@default.temporaryDirectory.appendingPathComponent(Guid.NewGuid().uuidString);
        var profile = root.appendingPathComponent("Default/Sessions");
        FileManager.@default.createDirectory(at: profile, withIntermediateDirectories: true);
        new Data("{}".utf8).write(to: root.appendingPathComponent("Default/Bookmarks"));
        return root;
    }
}

private struct SplitMix
{
    public ulong state;

    public SplitMix(ulong seed)
    {
        state = seed;
    }
}
