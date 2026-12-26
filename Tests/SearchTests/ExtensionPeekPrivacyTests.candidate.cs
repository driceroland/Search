// Generated from Tests/SearchTests/ExtensionPeekPrivacyTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionPeekPrivacyTests
{
    [global::Xunit.Fact]
    public void testAPrivatePeekIsNoNewsToAnExtensionKeptOutOfPrivateTabs()
    {
        global::Xunit.Assert.False((Extensions.hearsPeek(now: true, was: null, mayGoPrivate: false)), "opened");
        global::Xunit.Assert.False((Extensions.hearsPeek(now: null, was: true, mayGoPrivate: false)), "closed or hidden");
        global::Xunit.Assert.True((Extensions.hearsPeek(now: true, was: null, mayGoPrivate: true)), "one let in hears it");
    }

    [global::Xunit.Fact]
    public void testAnOrdinaryPeekIsNewsToEvery()
    {
        global::Xunit.Assert.True(Extensions.hearsPeek(now: false, was: null, mayGoPrivate: false));
        global::Xunit.Assert.True(Extensions.hearsPeek(now: null, was: false, mayGoPrivate: false));
        global::Xunit.Assert.True(Extensions.hearsPeek(now: false, was: true, mayGoPrivate: false));
        global::Xunit.Assert.False(Extensions.hearsPeek(now: null, was: null, mayGoPrivate: true));
    }
}
