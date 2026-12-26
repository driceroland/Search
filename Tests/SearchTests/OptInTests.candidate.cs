// Generated from Tests/SearchTests/OptInTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class OptInTests
{
    private UserDefaults store;

    private readonly string suite = $"com.officecommun.search.optin-tests-{(getpid())}";

    [global::Xunit.Fact]
    public void testOfferedUntilAnEmailIsGiven()
    {
        global::Xunit.Assert.True((OptIn.offered(store)), "nothing given: offered");
        global::Xunit.Assert.False(OptIn.joined(store));
        global::Xunit.Assert.False(OptIn.askedBeta(store));
    }

    [global::Xunit.Fact]
    public void testCardOffersTheIPhoneBlockOncePerPersonNotPerVersion()
    {
        global::Xunit.Assert.True(OptIn.cardOffers(store));
        OptIn.markShown(store);
        global::Xunit.Assert.False((OptIn.cardOffers(store)), "not again after an update");
        global::Xunit.Assert.True((OptIn.offered(store)), "the old reading is unchanged");
        global::Xunit.Assert.False(OptIn.joined(store));
    }

    [global::Xunit.Fact]
    public void testEmailIsCheckedBeforeSending()
    {
        ((Action)(() => { var __swiftActual1 = OptIn.cleaned("  Test+E@Example.COM "); var __swiftExpected1 = "test+e@example.com"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.Null(OptIn.cleaned("not an email"));
        global::Xunit.Assert.Null(OptIn.cleaned("a@b"));
        global::Xunit.Assert.Null(OptIn.cleaned(""));
    }
}

private sealed class Site : URLProtocol
{
    public record struct Seen(string url, Dictionary<string, Any> body, Dictionary<string, string> headers)
    {
        public string url { get; init; } = url;
        public Dictionary<string, Any> body { get; init; } = body;
        public Dictionary<string, string> headers { get; init; } = headers;
    }
}
