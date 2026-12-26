using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class AutoplayChoiceTests
{
    [Fact]
    public void DefaultIsStopMediaWithSound()
    {
        var prefs = new Preferences();
        Assert.Equal(AutoplayChoice.Muted, prefs.Autoplay);
        Assert.True(prefs.VideoKeys);
    }

    [Theory]
    [InlineData("""{"media.click":true}""", AutoplayChoice.Never)]
    [InlineData("""{"media.click":true,"media.sound":true}""", AutoplayChoice.Never)]
    [InlineData("""{"media.click":false,"media.sound":true}""", AutoplayChoice.All)]
    [InlineData("{}", AutoplayChoice.Muted)]
    public void LegacySwitchesKeepTheirMeaning(string json, AutoplayChoice expected) =>
        Assert.Equal(expected, JsonSerializer.Deserialize<Preferences>(json)!.Autoplay);

    [Theory]
    [InlineData(AutoplayChoice.Never, true, false)]
    [InlineData(AutoplayChoice.All, false, true)]
    [InlineData(AutoplayChoice.Muted, false, false)]
    public void EachChoiceIsKeptAndSaysWhatWaits(AutoplayChoice choice, bool waits, bool sound)
    {
        var prefs = new Preferences { Autoplay = choice, VideoKeys = false };
        var restored = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.Equal(choice, restored.Autoplay);
        Assert.Equal(waits, restored.WaitsForPlay);
        Assert.Equal(sound, restored.PlaysSound);
        Assert.False(restored.VideoKeys);
    }

    [Fact]
    public void PerSiteSoundOnlyOverridesTheRegularWebDefault()
    {
        var page = new Uri("https://example.test/music");
        Assert.Equal(AutoplayChoice.All, Autoplay.ForPage(AutoplayChoice.Muted, page, false, true));
        Assert.Equal(AutoplayChoice.Muted, Autoplay.ForPage(AutoplayChoice.Muted, page, false, false));
        Assert.Equal(AutoplayChoice.Muted, Autoplay.ForPage(AutoplayChoice.Muted, page, true, true));
        Assert.Equal(AutoplayChoice.Never, Autoplay.ForPage(AutoplayChoice.Never, page, false, true));
        Assert.Equal(AutoplayChoice.All, Autoplay.ForPage(AutoplayChoice.All, page, true, false));
        Assert.False(Autoplay.SiteSwitch(AutoplayChoice.Muted, new Uri("file:///sample.html"), false));
    }
}
