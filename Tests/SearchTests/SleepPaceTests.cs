using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SleepPaceTests
{
    [Theory]
    [InlineData(SleepPace.Later, 120)]
    [InlineData(SleepPace.Normal, 30)]
    [InlineData(SleepPace.Sooner, 10)]
    public void TheReleasePacesAndEnergySaverCap(SleepPace pace, int minutes)
    {
        var settings = new Preferences { SleepAfterMinutes = (int)pace, SavePower = true };
        Assert.Equal(TimeSpan.FromMinutes(minutes), Sleep.Wait(settings, false));
        Assert.Equal(TimeSpan.FromMinutes(10), Sleep.Wait(settings, true));
        settings.SavePower = false;
        Assert.Equal(TimeSpan.FromMinutes(minutes), Sleep.Wait(settings, true));
        Assert.Equal(TimeSpan.FromMinutes(5), Sleep.Wait(settings, false, MemoryPressure.Warning));
        Assert.Equal(TimeSpan.Zero, Sleep.Wait(settings, false, MemoryPressure.Critical));
    }

    [Fact]
    public void EnergySaverDoesNotShortenThePausedTrackGracePeriod()
    {
        var now = DateTimeOffset.UtcNow;
        var heard = now.AddHours(-1);
        var left = now.AddHours(-4);
        var wait = Sleep.Wait(new Preferences(), true);
        Assert.False(Player.LeftLongEnough(left, heard, now, wait));
        Assert.True(Player.LeftLongEnough(left, heard, now.AddHours(1), wait));
        Assert.True(Player.LeftLongEnough(left, heard, now, wait, memoryPressure: true));
    }

    [Theory]
    [InlineData("https://docs.google.com/document/d/abc/edit", true)]
    [InlineData("https://docs.google.com/spreadsheets/d/abc/edit#gid=0", true)]
    [InlineData("https://docs.google.com/presentation/d/abc/edit", true)]
    [InlineData("https://docs.google.com/a/example.com/u/2/document/d/abc/edit", true)]
    [InlineData("https://docs.google.com/document/u/1/d/abc/edit", true)]
    [InlineData("https://DOCS.google.com/document/d/abc", true)]
    [InlineData("https://docs.google.com/forms/d/abc/viewform", false)]
    [InlineData("https://docs.google.com/", false)]
    [InlineData("http://docs.google.com/document/d/a", false)]
    [InlineData("https://docs.google.com.attacker.test/document/d", false)]
    [InlineData("https://test.invalid/a/docs.google.com/document/d", false)]
    [InlineData("https://docs.google.com/documentation", false)]
    public void OnlyTheThreeExplicitEditorsCanOptIn(string url, bool saves)
    {
        var settings = new Preferences();
        var tab = new Tab { Url = url };
        Assert.Equal(saves, Sleep.SavesByItself(url));
        Assert.False(settings.AllowsTypedSleep(tab));
        settings.SleepsSelfSaving = true;
        Assert.Equal(saves, settings.AllowsTypedSleep(tab));
        tab.Private = true;
        Assert.False(settings.AllowsTypedSleep(tab));
    }
}
