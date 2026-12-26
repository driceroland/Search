// Generated from Tests/SearchTests/CleanLinkTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CleanLinkTests
{
    [global::Xunit.Fact]
    public void testTrackingGoesTheRestStaysInOrder()
    {
        ((Action)(() => { var __swiftActual1 = clean("https://example.com/article?id=42&utm_source=newsletter#details"); var __swiftExpected1 = "https://example.com/article?id=42#details"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = clean("https://example.com/?b=2&utm_medium=x&a=1&fbclid=abc&gclid=1&z=%20y"); var __swiftExpected2 = "https://example.com/?b=2&a=1&z=%20y"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = clean("https://example.com/p?UTM_Campaign=Fall&mc_eid=9&igshid=q&msclkid=m"); var __swiftExpected3 = "https://example.com/p"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = clean("https://example.com/p?utm_source=a"); var __swiftExpected4 = "https://example.com/p"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testNothingToTakeOutLeavesItAlone()
    {
        foreach (var text in new[] { "https://example.com/", "https://example.com/?q=a+b&x=%2F#top", "https://example.com/?si=keep", "file:///Users/me/a.html?utm_source=x", "mailto:a@example.com?subject=utm_source" })
        {
            ((Action)(() => { var __swiftActual5 = clean(text); var __swiftExpected5 = text; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        }
    }

    [global::Xunit.Fact]
    public void testShareIdOnlyWhereItTracks()
    {
        ((Action)(() => { var __swiftActual6 = clean("https://youtu.be/abc?si=XyZ&t=30"); var __swiftExpected6 = "https://youtu.be/abc?t=30"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        ((Action)(() => { var __swiftActual7 = clean("https://www.youtube.com/watch?v=abc&si=XyZ"); var __swiftExpected7 = "https://www.youtube.com/watch?v=abc"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        ((Action)(() => { var __swiftActual8 = clean("https://open.spotify.com/track/1?si=abc"); var __swiftExpected8 = "https://open.spotify.com/track/1"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = clean("https://notyoutube.com/watch?si=1"); var __swiftExpected9 = "https://notyoutube.com/watch?si=1"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
    }

    [global::Xunit.Fact]
    public void testSignedAddressesAreCopiedAsTheyAre()
    {
        string signed = "https://bucket.s3.amazonaws.com/f.pdf?utm_source=x&X-Amz-Signature=abc";
        ((Action)(() => { var __swiftActual10 = clean(signed); var __swiftExpected10 = signed; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        string goog = "https://storage.googleapis.com/b/o?X-Goog-Signature=1&utm_medium=y";
        ((Action)(() => { var __swiftActual11 = clean(goog); var __swiftExpected11 = goog; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
    }
}
