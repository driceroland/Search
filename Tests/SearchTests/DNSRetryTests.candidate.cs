// Generated from Tests/SearchTests/DNSRetryTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DNSRetryTests
{
    [global::Xunit.Fact]
    public void testBacksOffOneThreeEightThenStops()
    {
        ((Action)(() => { var __swiftActual1 = DNSRetryPolicy.delays; var __swiftExpected1 = new[] { 1, 3, 8 }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = DNSRetryPolicy.delay(after: 0); var __swiftExpected2 = 1; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = DNSRetryPolicy.delay(after: 1); var __swiftExpected3 = 3; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = DNSRetryPolicy.delay(after: 2); var __swiftExpected4 = 8; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        global::Xunit.Assert.Null(DNSRetryPolicy.delay(after: 3));
        global::Xunit.Assert.Null(DNSRetryPolicy.delay(after: 10));
    }

    [global::Xunit.Fact]
    public void testOnlyLookupFailuresCount()
    {
        global::Xunit.Assert.True(DNSRetryPolicy.isLookupFailure(NSURLErrorCannotFindHost));
        global::Xunit.Assert.True(DNSRetryPolicy.isLookupFailure(NSURLErrorDNSLookupFailed));
        global::Xunit.Assert.False(DNSRetryPolicy.isLookupFailure(NSURLErrorTimedOut));
        global::Xunit.Assert.False(DNSRetryPolicy.isLookupFailure(NSURLErrorCannotConnectToHost));
        global::Xunit.Assert.False(DNSRetryPolicy.isLookupFailure(NSURLErrorCancelled));
    }

    [global::Xunit.Fact]
    public void testPostAndFormsAreNeverRetried()
    {
        global::Xunit.Assert.False(DNSRetryPolicy.mayRetry(site, method: "POST", form: false, guessed: false, known: true));
        global::Xunit.Assert.False(DNSRetryPolicy.mayRetry(site, method: "PUT", form: false, guessed: false, known: true));
        global::Xunit.Assert.False(DNSRetryPolicy.mayRetry(site, method: "GET", form: true, guessed: false, known: true));
    }

    [global::Xunit.Fact]
    public void testWordingNoLongerSaysTheSiteDoesNotExist()
    {
        ((Action)(() => { var __swiftActual5 = DNSRetryPolicy.trying; var __swiftExpected5 = "Couldn't find this site. Trying again…"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        global::Xunit.Assert.True(DNSRetryPolicy.gaveUp.hasPrefix("Couldn't find this site.\n"));
        global::Xunit.Assert.True(DNSRetryPolicy.gaveUp.contains("Check the address or your connection."));
        global::Xunit.Assert.False(DNSRetryPolicy.gaveUp.contains("No site"));
    }

    public sealed class Counter
    {
        public long loads = 0;

        public bool inSight = true;
    }
}
