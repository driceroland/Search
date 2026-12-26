using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ModernKeysTests
{
    [Fact]
    public void NewMouseAndKeyHabitsAreOptInAndPersist()
    {
        var prefs = new Preferences();
        Assert.False(prefs.SingleKeyNavigation);
        Assert.False(prefs.TabHighlightsLinks);
        Assert.False(prefs.BackspaceGoesBack);
        Assert.False(prefs.WheelGlides);
        Assert.False(prefs.AutoScroll);
        prefs.SingleKeyNavigation = prefs.TabHighlightsLinks = prefs.WheelGlides =
            prefs.BackspaceGoesBack = prefs.AutoScroll = true;
        var restored = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.True(restored.SingleKeyNavigation);
        Assert.True(restored.TabHighlightsLinks);
        Assert.True(restored.BackspaceGoesBack);
        Assert.True(restored.WheelGlides);
        Assert.True(restored.AutoScroll);
    }

    [Fact]
    public void BackspaceReadsBothPreferenceKeysAndWritesTheReleaseKey()
    {
        Assert.False(JsonSerializer.Deserialize<Preferences>("{}")!.BackspaceGoesBack);
        var old = JsonSerializer.Deserialize<Preferences>("""{"BackspaceGoesBack":true}""")!;
        Assert.True(old.BackspaceGoesBack);
        using var saved = JsonDocument.Parse(JsonSerializer.Serialize(old));
        Assert.True(saved.RootElement.GetProperty("keys.backspaceBack").GetBoolean());
        Assert.False(saved.RootElement.TryGetProperty("BackspaceGoesBack", out _));
        var both = JsonSerializer.Deserialize<Preferences>("""{"keys.backspaceBack":false,"BackspaceGoesBack":true}""")!;
        Assert.False(both.BackspaceGoesBack);
    }

    [Fact]
    public void ShortcutListFollowsTheSwitchAndMatchesActionsAndAliases()
    {
        static string[] Names(bool enabled = true, bool split = true, string? words = null) =>
            ModernKeys.Bindings(enabled, split, words).Select(binding => string.Join("/", binding.Keys)).ToArray();
        Assert.Empty(Names(enabled: false));
        Assert.Equal(["J", "K", "D", "V", "//Space"], Names());
        Assert.Equal(["V"], Names(words: " split "));
        Assert.Equal(["//Space"], Names(words: "new tab"));
        Assert.Equal(["//Space"], Names(words: "space"));
        Assert.Empty(Names(words: "unassigned command"));
        Assert.Equal(["J", "K", "D", "//Space"], Names(split: false));
        Assert.Empty(Names(enabled: false, words: "split"));
    }

    [Theory]
    [InlineData("j", "nextTabBracket")]
    [InlineData("k", "previousTabBracket")]
    [InlineData("d", "closeTab")]
    [InlineData("v", "split")]
    [InlineData("/", "newTab")]
    [InlineData(" ", "newTab")]
    [InlineData("space", "newTab")]
    public void OnlyPlainSingleKeysTriggerCommands(string key, string command)
    {
        Assert.Equal(command, ModernKeys.ForKey(key, true)?.Command);
        Assert.Null(ModernKeys.ForKey(key, false));
        Assert.Null(ModernKeys.ForKey(key, true, modified: true));
        Assert.Null(ModernKeys.ForKey(key, true, repeat: true));
    }

    [Fact]
    public void PlainVRequiresSplitView()
    {
        Assert.Null(ModernKeys.ForKey("V", true));
        Assert.Null(ModernKeys.ForKey("v", true, split: false));
        Assert.NotNull(ModernKeys.ForKey("j", true, split: false));
        Assert.Null(ModernKeys.ForKey("closeTab", true));
    }
}
