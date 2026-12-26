// Generated from Tests/SearchTests/KeptPictureTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class KeptPictureTests
{
    [global::Xunit.Fact]
    public void testItIsReadBackFromItsFile()
    {
        var kept = new KeptPicture(jpeg, inMemory: false);
        global::Xunit.Assert.True(kept.isOnDisk);
        ((Action)(() => { var __swiftActual1 = kept.bytes; var __swiftExpected1 = jpeg; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.True(FileManager.@default.fileExists(atPath: (kept.path ?? throw new global::Xunit.Sdk.XunitException("Expected a value."))));
    }

    [global::Xunit.Fact]
    public void testTheFileGoesWithThePicture()
    {
        KeptPicture? kept = new KeptPicture(jpeg, inMemory: false);
        var path = (kept?.path ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        kept = null;
        global::Xunit.Assert.False(FileManager.@default.fileExists(atPath: path));
    }

    [global::Xunit.Fact]
    public void testAPrivatePictureIsNeverWritten()
    {
        var kept = new KeptPicture(jpeg, inMemory: true);
        global::Xunit.Assert.False(kept.isOnDisk);
        global::Xunit.Assert.Null(kept.path);
        ((Action)(() => { var __swiftActual2 = kept.bytes; var __swiftExpected2 = jpeg; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }
}
