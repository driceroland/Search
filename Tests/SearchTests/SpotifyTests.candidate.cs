// Generated from Tests/SearchTests/SpotifyTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SpotifyTests
{
    private sealed class FakeSpotify
    {
        public pid_t? pid = 42;

        public SpotifyPermissionReply permissionReply = SpotifyPermissionReply.allowed;

        public SpotifyReply reply = SpotifyReply.stopped;

        public List<bool> asked = new List<bool> {  };

        public long queries = 0;

        public List<SpotifyCommand> sent = new List<SpotifyCommand> {  };

        public long activated = 0;

        public bool holdNextQuery = false;

        public CheckedContinuation<SpotifyReply, Never>? heldQuery;
    }

    [global::Xunit.Fact]
    public void testLabelKeepsJustASongWithNoArtist()
    {
        ((Action)(() => { var __swiftActual2 = new SpotifyTrack(title: "Interlude", artist: "").label; var __swiftExpected2 = "Interlude"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testArtworkAddressesAreReadFromSpotifyAndKeptOnTheTrack()
    {
        ((Action)(() => { var __swiftActual3 = SpotifyArtwork.url(from: "spotify:image:abc123")?.absoluteString; var __swiftExpected3 = "https://i.scdn.co/image/abc123"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = SpotifyArtwork.url(from: "https://i.scdn.co/image/def456")?.absoluteString; var __swiftExpected4 = "https://i.scdn.co/image/def456"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        global::Xunit.Assert.Null(SpotifyArtwork.url(from: null));
        global::Xunit.Assert.Null(SpotifyArtwork.url(from: "   "));
        global::Xunit.Assert.Null(SpotifyArtwork.url(from: "file:///etc/passwd"));
        global::Xunit.Assert.Null(SpotifyArtwork.url(from: "http://i.scdn.co/image/abc123"));
        global::Xunit.Assert.Null(SpotifyArtwork.url(from: "spotify:image:"));
        global::Xunit.Assert.True(SpotifyBridge.queryScript.contains("artwork url"));
    }
}
