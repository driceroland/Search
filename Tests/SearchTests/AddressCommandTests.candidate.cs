// Generated from Tests/SearchTests/AddressCommandTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FuzzyTests
{
    private bool nearly(string typed, string text)
    {
        return Fuzzy.nearly(new Array(typed.utf8), @in: text.lowercased());
    }

    [global::Xunit.Fact]
    public void testTypoLimitsAndSwapsCountLettersAcrossScripts()
    {
        global::Xunit.Assert.False(nearly("서울", "서운"));
        global::Xunit.Assert.False(nearly("한글날", "한글달"));
        global::Xunit.Assert.True(nearly("대한민국", "대한국민"));
        global::Xunit.Assert.True(nearly("기차시간", "예매・기차간시"));
        global::Xunit.Assert.True(nearly("안녕하세요", "녕안하세요"));
        global::Xunit.Assert.True(nearly("カタカナ", "カカタナ"));
        global::Xunit.Assert.True(nearly("café", "cafe"));
        global::Xunit.Assert.True(nearly("café".decomposedStringWithCanonicalMapping, "cafe"));
        global::Xunit.Assert.False(nearly("대한민국", "대한사회"));
    }

    [global::Xunit.Fact]
    public void testTypoAcrossTitleAndAddressKeepsWordBoundaries()
    {
        string address = "https://example.org/notes/1234";
        global::Xunit.Assert.True(nearly("대한국민", ("대한민국 기사 " + address)));
        global::Xunit.Assert.True(nearly("대한국민", ((address + " ") + "한대국민".decomposedStringWithCanonicalMapping)));
        global::Xunit.Assert.False(nearly("대한국민", (address + " x대한민국")));
        global::Xunit.Assert.True(nearly("école", ("archive écloe " + address)));
        global::Xunit.Assert.True(nearly("a한글날", (address + " a한날글")));
        global::Xunit.Assert.True(nearly("여행ab", ("여행ba " + address)));
        var query = new[] { "대한국민", "notes" }.map((__swiftArg1_0) => new Fuzzy.Word(new Array(__swiftArg1_0.utf8)));
        ((Action)(() => { var __swiftActual2 = Fuzzy.match(query, @in: ("대한국민 " + address)); var __swiftExpected2 = 1; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = Fuzzy.match(query, @in: ("대한민국 " + address)); var __swiftExpected3 = 0; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        global::Xunit.Assert.Null(Fuzzy.match(query, @in: "대한민국 기사"));
    }

    [global::Xunit.Fact]
    public void testTypoMatchingIgnoresHowAccentsAreSpelled()
    {
        string address = "https://example.org/notes/1234";
        global::Xunit.Assert.True(nearly("école", ("archive écloe " + address)));
        global::Xunit.Assert.True(nearly("école", (address + " écolr")));
        global::Xunit.Assert.True(nearly("ñandú", ("ñadnú " + address)));
        global::Xunit.Assert.True(nearly("bäcker", (address + " bäckr")));
        global::Xunit.Assert.False(nearly("école", (address + " ècolx")));
        global::Xunit.Assert.True(nearly("日本語です", ("日語本です " + address)));
        global::Xunit.Assert.True(nearly("かがやく", (address + " がかやく".precomposedStringWithCanonicalMapping)));
        global::Xunit.Assert.True(nearly("かがやく", (address + " かがやく")));
        global::Xunit.Assert.False(nearly("日本語です", (address + " 中本語です")));
        global::Xunit.Assert.False(nearly("école", (address + " xécloe")));
    }

    [global::Xunit.Fact]
    public void testASlipFindsTheWordItMeant()
    {
        global::Xunit.Assert.True((nearly("githb", "GitHub")), "a letter left out");
        global::Xunit.Assert.True((nearly("gihtub", "github.com")), "two letters swapped");
        global::Xunit.Assert.True(nearly("youtbe", "YouTube"));
        global::Xunit.Assert.True(nearly("wikipeida", "wikipedia.org"));
        global::Xunit.Assert.True((nearly("igthub", "github")), "the first two swapped");
        global::Xunit.Assert.True((nearly("documantation", "Swift Documentation")), "two slips in a long word");
    }

    [global::Xunit.Fact]
    public void testTooFarOrTooShortFindsNothing()
    {
        global::Xunit.Assert.False((nearly("gti", "git")), "under four letters, no slips");
        global::Xunit.Assert.False((nearly("xithub", "github")), "the first letter has to be right");
        global::Xunit.Assert.False(nearly("gthbb", "github"));
        global::Xunit.Assert.False(nearly("hello", "world wide web"));
    }

    [global::Xunit.Fact]
    public void testSlipsAtTheEdgesOfTheDistanceBand()
    {
        global::Xunit.Assert.True((nearly("abcdefgh", "abefgh")), "two letters left out");
        global::Xunit.Assert.True((nearly("abcdefgh", "a12bcdefgh")), "two extra letters");
        global::Xunit.Assert.True((nearly("abcdefgh", "axxxx a1bcedfgh")), "extra letter and a swap");
        global::Xunit.Assert.False((nearly("abcdefgh", "abcxxx abcxxxzzz abcdxxxx")), "no old row may match");
        var prefix = new String(repeating: "x", count: 1024);
        global::Xunit.Assert.True(nearly((prefix + "ab"), (prefix + "ba")));
        global::Xunit.Assert.False(nearly((prefix + "abc"), (prefix + "xyz")));
    }

    [global::Xunit.Fact]
    public void testLettersInOrderAbbreviate()
    {
        global::Xunit.Assert.True(Fuzzy.abbreviates("dwn", "downloads"));
        global::Xunit.Assert.False(Fuzzy.abbreviates("wnd", "downloads"));
        global::Xunit.Assert.False(Fuzzy.abbreviates("dnw", "downloads"));
    }
}
