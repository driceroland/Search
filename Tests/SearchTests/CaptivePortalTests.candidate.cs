// Generated from Tests/SearchTests/CaptivePortalTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CaptivePortalTests
{
    [global::Xunit.Fact]
    public void testGatewayFailures()
    {
        global::Xunit.Assert.True(CaptivePortal.looksLikeGateway(NSURLErrorTimedOut));
        global::Xunit.Assert.True(CaptivePortal.looksLikeGateway(NSURLErrorServerCertificateUntrusted));
        global::Xunit.Assert.True(CaptivePortal.looksLikeGateway(NSURLErrorSecureConnectionFailed));
        global::Xunit.Assert.False(CaptivePortal.looksLikeGateway(NSURLErrorBadServerResponse));
        global::Xunit.Assert.False(CaptivePortal.looksLikeGateway(NSURLErrorUnsupportedURL));
    }

    [global::Xunit.Fact]
    public void testOnlyPublicNamesAreAskedAbout()
    {
        var portal = CaptivePortal.shared;
        global::Xunit.Assert.True(portal.mayBeIntercepted("google.com"));
        global::Xunit.Assert.True(portal.mayBeIntercepted("Gemini.com"));
        global::Xunit.Assert.False(portal.mayBeIntercepted("router"));
        global::Xunit.Assert.False(portal.mayBeIntercepted("printer.local"));
        global::Xunit.Assert.False(portal.mayBeIntercepted("192.168.1.1"));
        global::Xunit.Assert.False(portal.mayBeIntercepted("localhost"));
    }

    [global::Xunit.Fact]
    public void testTheFallbackPagesOwnNameStillGetsTheQuestion()
    {
        var portal = CaptivePortal.shared;
        global::Xunit.Assert.True(portal.isPortalHost("captive.apple.com"));
        global::Xunit.Assert.False(portal.mayBeIntercepted("captive.apple.com"));
    }
}
