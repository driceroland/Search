// Generated from Tests/SearchTests/UnreadTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class UnreadTests
{
    [global::Xunit.Fact]
    public void testCountsAtTheFront()
    {
        ((Action)(() => { var __swiftActual1 = Unread.count(@in: "(3) WhatsApp"); var __swiftExpected1 = "3"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = Unread.count(@in: "(12) Messenger"); var __swiftExpected2 = "12"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = Unread.count(@in: "(12+) Telegram"); var __swiftExpected3 = "12+"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = Unread.count(@in: "( 4 ) Discord"); var __swiftExpected4 = "4"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = Unread.count(@in: "  (7) X"); var __swiftExpected5 = "7"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }

    [global::Xunit.Fact]
    public void testCappedAtNinetyNine()
    {
        ((Action)(() => { var __swiftActual6 = Unread.count(@in: "(150) Facebook"); var __swiftExpected6 = "99+"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public void testNothingElseIsACount()
    {
        foreach (var title in new[] { "WhatsApp", "(0) WhatsApp", "Dune (2021) - IMDb", "(beta) Notes", "()", "(3", "(123456) x", "(١٢) Arabic digits", "Inbox (3) - Gmail", "" })
        {
            global::Xunit.Assert.True((Unread.count(@in: title)) is null, title);
        }
    }
}
