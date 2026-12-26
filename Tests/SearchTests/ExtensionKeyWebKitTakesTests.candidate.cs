// Generated from Tests/SearchTests/ExtensionKeyWebKitTakesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionKeyWebKitTakesTests
{
    [global::Xunit.Fact]
    public void testLettersDigitsCommaAndFullStopSuit()
    {
        foreach (var key in new[] { "a", "z", "0", "9", ",", "." })
        {
            global::Xunit.Assert.True((new KeyCombo(key).suitsExtensions), key);
        }
    }

    [global::Xunit.Fact]
    public void testNamedKeysAreHandedOverAsWebKitsCharacters()
    {
        ((Action)(() => { var __swiftActual1 = new KeyCombo("left").webKitKey; var __swiftExpected1 = ""; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = new KeyCombo("up").webKitKey; var __swiftExpected2 = ""; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = new KeyCombo("space").webKitKey; var __swiftExpected3 = " "; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = new KeyCombo("f1").webKitKey; var __swiftExpected4 = ""; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = new KeyCombo("f12").webKitKey; var __swiftExpected5 = ""; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        foreach (var key in new[] { "return", "tab", "escape", "delete", "f13", "f0" })
        {
            global::Xunit.Assert.True((new KeyCombo(key).webKitKey) is null, key);
            global::Xunit.Assert.False((new KeyCombo(key).suitsExtensions), key);
        }
        foreach (var key in new[] { "a", "7", ",", "." })
        {
            ((Action)(() => { var __swiftActual6 = new KeyCombo(key).webKitKey; var __swiftExpected6 = key; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        }
    }

    [global::Xunit.Fact]
    public void testOtherCharactersDoNot()
    {
        foreach (var key in new[] { ";", "'", "[", "]", "/", "\\", "-", "`", "+", "é" })
        {
            global::Xunit.Assert.False((new KeyCombo(key, command: true, shift: false).suitsExtensions), key);
        }
    }
}
