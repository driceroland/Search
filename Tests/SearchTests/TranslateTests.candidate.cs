// Generated from Tests/SearchTests/TranslateTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TranslateTests
{
    [global::Xunit.Fact]
    public void testJoinedMarksEachPartButTheFirst()
    {
        ((Action)(() => { var __swiftActual1 = PageTranslator.joined(new[] { "Visit", "the museum", "today." }, gaps: new[] { false, true, true }); var __swiftExpected1 = "Visit [1]the museum [2]today."; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = PageTranslator.joined(new[] { "un", "deux" }, gaps: new[] { false, false }); var __swiftExpected2 = "un[1]deux"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = PageTranslator.joined(new[] { "seul" }, gaps: new[] { false }); var __swiftExpected3 = "seul"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testJoinedRefusesTextThatLooksLikeAMark()
    {
        global::Xunit.Assert.Null(PageTranslator.joined(new[] { "See note", "[3]", "below" }, gaps: new[] { false, true, true }));
        global::Xunit.Assert.Null(PageTranslator.joined(new[] { "Paris[12] is", "big" }, gaps: new[] { false, true }));
        global::Xunit.Assert.NotNull(PageTranslator.joined(new[] { "Paris [a] is", "big" }, gaps: new[] { false, true }));
    }

    [global::Xunit.Fact]
    public void testSplitBackIntoPieces()
    {
        ((Action)(() => { var __swiftActual4 = PageTranslator.split("Visitez [1]le musée [2]aujourd'hui.", count: 3); var __swiftExpected4 = new[] { "Visitez", "le musée", "aujourd'hui." }; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = PageTranslator.split("a[1][2]c", count: 3); var __swiftExpected5 = new[] { "a", "", "c" }; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = PageTranslator.split("seul", count: 1); var __swiftExpected6 = new[] { "seul" }; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public void testSplitRefusesLostMovedOrExtraMarks()
    {
        global::Xunit.Assert.True((PageTranslator.split("Visitez le musée [2]aujourd'hui.", count: 3)) is null, "a mark lost");
        global::Xunit.Assert.True((PageTranslator.split("Visitez [2]le musée [1]aujourd'hui.", count: 3)) is null, "out of order");
        global::Xunit.Assert.True((PageTranslator.split("Visitez [1]le [1]musée [2]aujourd'hui.", count: 3)) is null, "one twice");
        global::Xunit.Assert.True((PageTranslator.split("[1]a[2]b[3]c", count: 3)) is null, "one more");
    }

    [global::Xunit.Fact]
    public void testBlocksKeepTheirOwnLanguageOnlyWhenClear()
    {
        string english = "The quick brown fox jumps over the lazy dog while the band plays on the square.";
        string german = "Der schnelle braune Fuchs springt über den faulen Hund, während die Kapelle auf dem Platz spielt.";
        string @short = "OK merci";
        ((Action)(() => { var __swiftActual8 = PageTranslator.languages(of: new[] { english, german, @short }, page: "fr"); var __swiftExpected8 = new[] { "en", "de", "fr" }; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
    }

    [global::Xunit.Fact]
    public void testPageLanguageFallsBackToTheLangAttribute()
    {
        ((Action)(() => { var __swiftActual9 = PageTranslator.detect("", hint: "fr-FR").map(PageTranslator.code); var __swiftExpected9 = "fr"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        ((Action)(() => { var __swiftActual10 = PageTranslator.detect("Bonjour à tous, voici la page d'accueil du musée du Louvre à Paris.", hint: "en").map(PageTranslator.code); var __swiftExpected10 = "fr"; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
        global::Xunit.Assert.Null(PageTranslator.detect("", hint: null));
    }

    [global::Xunit.Fact]
    public void testCodesAndNames()
    {
        ((Action)(() => { var __swiftActual11 = PageTranslator.code(new Locale.Language(identifier: "fr-FR")); var __swiftExpected11 = "fr"; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        ((Action)(() => { var __swiftActual12 = PageTranslator.code(new Locale.Language(identifier: "zh-Hant")); var __swiftExpected12 = "zh-Hant"; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
        ((Action)(() => { var __swiftActual13 = PageTranslator.name("fr"); var __swiftExpected13 = "French"; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        global::Xunit.Assert.True(PageTranslator.same(new Locale.Language(identifier: "en-US"), new Locale.Language(identifier: "en")));
        global::Xunit.Assert.False(PageTranslator.same(new Locale.Language(identifier: "zh-Hans"), new Locale.Language(identifier: "zh-Hant")));
    }
}

public sealed class TranslateRunTests
{
    private static readonly string french = "<html><body><p>Bonjour à tous, voici la page d'accueil du musée du Louvre à Paris.</p>\n<p>Le musée est ouvert tous les jours sauf le mardi, de neuf heures à dix-huit heures.</p>\n<script>window.fixtureReady = true</script></body></html>";
}
