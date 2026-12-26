// Generated from Tests/SearchTests/TypedPasswordTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class TypedPasswordTests
{
    private NSWindow? window;

    private sealed class Typed : ObservableObject
    {
        public string password = "";
    }

    private record struct Host(bool shown) : View
    {
        public Typed typed;

        private long? focus;
    }

    private List<ClearPassword.Field> clear(NSView @in)
    {
        return all(ClearPassword.Field.self, @in: @in);
    }

    [global::Xunit.Fact]
    public async Task testThePasswordIsHiddenUntilTheEyeIsPressed()
    {
        var typed = new Typed();
        typed.password = "hunter22";
        var host = await render(typed, shown: false);
        ((Action)(() => { var __swiftActual1 = all(NSSecureTextField.self, @in: host).count; var __swiftExpected1 = 1; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        global::Xunit.Assert.True(clear(@in: host).isEmpty);
    }

    [global::Xunit.Fact]
    public async Task testNothingRewritesAPasswordTypedInClear()
    {
        var typed = new Typed();
        var host = await render(typed, shown: true);
        var field = (clear(@in: host).first ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var editor = (field.cell?.fieldEditor(@for: field) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        global::Xunit.Assert.False(editor.isAutomaticTextReplacementEnabled);
        global::Xunit.Assert.False(editor.isAutomaticTextCompletionEnabled);
        global::Xunit.Assert.False(editor.isAutomaticSpellingCorrectionEnabled);
        global::Xunit.Assert.False(editor.isAutomaticQuoteSubstitutionEnabled);
        global::Xunit.Assert.False(editor.isAutomaticDashSubstitutionEnabled);
        global::Xunit.Assert.False(editor.isContinuousSpellCheckingEnabled);
    }
}
