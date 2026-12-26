// Generated from Tests/SearchTests/ZenImportTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ZenImportTests
{
    private Uri scratch;

    public static Data mozlz4(Data plain)
    {
        var @out = new Data(MozLz4.magic);
        var n = plain.count;
        @out.append(contentsOf: new[] { checked((byte)((n & 255))), checked((byte)(((n >> 8) & 255))), checked((byte)(((n >> 16) & 255))), checked((byte)(((n >> 24) & 255))) });
        if ((n < 15))
        {
            @out.append(checked((byte)((n << 4))));
        }
        else
        {
            @out.append(0xF0);
            var rest = (n - 15);
            while ((rest >= 255))
            {
                @out.append(255);
                rest -= 255;
            }
            @out.append(checked((byte)(rest)));
        }
        @out.append(plain);
        return @out;
    }

    public static Data mozlz4(Any json)
    {
        return mozlz4(JSONSerialization.data(withJSONObject: json));
    }

    [global::Xunit.Fact]
    public void testMozLz4UnpacksLiteralsAndMatches()
    {
        var text = new Data(new String(repeating: "zen spaces ", count: 100).utf8);
        ((Action)(() => { var __swiftActual1 = MozLz4.decode(Self.mozlz4(text)); var __swiftExpected1 = text; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        var packed = (new Data(MozLz4.magic) + Data)(new[] { 17, 0, 0, 0 });
        packed += ((new Data(new[] { 0x44 }) + Data)("abcd".utf8) + Data)(new[] { 4, 0 });
        packed += (new Data(new[] { 0x50 }) + Data)("XYZWV".utf8);
        ((Action)(() => { var __swiftActual3 = MozLz4.decode(packed).map((__swiftArg2_0) => new String(decoding: __swiftArg2_0, @as: UTF8.self)); var __swiftExpected3 = "abcdabcdabcdXYZWV"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testZenProfileReadsTheFileThenItsBackups()
    {
        var profile = scratch.appendingPathComponent("abc.Default (release)", isDirectory: true);
        FileManager.@default.createDirectory(at: profile.appendingPathComponent("zen-sessions-backup"), withIntermediateDirectories: true);
        new Data("mozLz40\u0000garbage".utf8).write(to: profile.appendingPathComponent("zen-sessions.jsonlz4"));
        Self.mozlz4(json: Self.sidebarFixture()).write(to: profile.appendingPathComponent("zen-sessions-backup/clean.jsonlz4"));
        var sidebar = (Zen.sidebar(inProfile: profile) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        ((Action)(() => { var __swiftActual4 = sidebar.spaces.count; var __swiftExpected4 = 3; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = sidebar.favorites.count; var __swiftExpected5 = 2; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testZenProfileRefusesALinkOutOfIt()
    {
        var profile = scratch.appendingPathComponent("linked", isDirectory: true);
        FileManager.@default.createDirectory(at: profile, withIntermediateDirectories: true);
        var outside = scratch.appendingPathComponent("elsewhere.jsonlz4");
        Self.mozlz4(json: Self.sidebarFixture()).write(to: outside);
        FileManager.@default.createSymbolicLink(at: profile.appendingPathComponent("zen-sessions.jsonlz4"), withDestinationURL: outside);
        global::Xunit.Assert.True((Zen.sidebar(inProfile: profile)) is null, "a session file that is a link is never followed");
    }
}
