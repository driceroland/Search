using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FullScreenEscapeTests
{
    [Fact]
    public void AllOptionalFullScreenSettingsStartOff()
    {
        var prefs = new Preferences();
        Assert.False(prefs.FullScreenInWindow);
        Assert.False(prefs.KeepsWindow);
        Assert.False(prefs.EscapeTwice);
        Assert.False(prefs.CardsInFullScreen);
        Assert.False(prefs.LightsInFullScreen);
    }

    [Fact]
    public void EitherVideoWindowChoiceClearsTheOtherAndCanBeSaved()
    {
        var prefs = new Preferences { KeepsWindow = true, FullScreenInWindow = true, EscapeTwice = true,
            CardsInFullScreen = true, LightsInFullScreen = true };
        Assert.False(prefs.KeepsWindow);
        var restored = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.True(restored.FullScreenInWindow);
        Assert.True(restored.EscapeTwice);
        Assert.True(restored.CardsInFullScreen);
        Assert.True(restored.LightsInFullScreen);
        restored.KeepsWindow = true;
        Assert.False(restored.FullScreenInWindow);
        Assert.True(JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(restored))!.KeepsWindow);
        restored.KeepsWindow = false;
        Assert.False(restored.FullScreenInWindow);
    }

    [Fact]
    public void TheFirstEscapeLeavesByDefaultAndOnlyItsOwnKeyUpIsKept()
    {
        var escape = new FullScreenEscape();
        Assert.True(escape.ShouldLeave(this, 0, twice: false));
        Assert.False(escape.Waiting(this, 1));
        Assert.True(escape.ConsumeKeyUp());
        Assert.False(escape.ConsumeKeyUp());
    }

    [Fact]
    public void ANewPageOrWindowDoesNotInheritTheFirstPress()
    {
        var escape = new FullScreenEscape();
        var page = new object();
        var other = new object();
        Assert.False(escape.ShouldLeave(this, 0, true));
        Assert.False(escape.ShouldLeave(page, 100, true));
        Assert.False(escape.ShouldLeave(other, 200, true));
        Assert.False(escape.ShouldLeave(page, 300, true));
        Assert.True(escape.ShouldLeave(page, 400, true));
        Assert.False(escape.ShouldLeave(this, 500, true));
        escape.Reset();
        Assert.False(escape.ShouldLeave(this, 600, true));
    }

    [Fact]
    public void AutoRepeatNeverCountsAndDoesNotExtendTheDeadline()
    {
        var escape = new FullScreenEscape();
        Assert.False(escape.ShouldLeave(this, 100, true));
        Assert.False(escape.ShouldLeave(this, 1900, true, repeat: true));
        Assert.True(escape.Waiting(this, 2099));
        Assert.False(escape.Waiting(this, 2100));
        Assert.False(escape.ShouldLeave(this, 2100, true));
        Assert.True(escape.ShouldLeave(this, 4099, true));
        Assert.False(escape.ShouldLeave(this, 4100, true, repeat: true));
        Assert.False(escape.Waiting(this, 4100));
        Assert.True(escape.ConsumeKeyUp());
    }

    [Fact]
    public void WindowAndFullScreenCardsRespectTheColumnAndEdgeToEdgeSettings()
    {
        var prefs = new Preferences { PageCard = true };
        Assert.True(prefs.DrawPageCard(false, false, false));
        Assert.False(prefs.DrawPageCard(false, false, true));
        prefs.CardsInFullScreen = true;
        Assert.True(prefs.DrawPageCard(false, false, true));
        Assert.False(prefs.DrawPageCard(true, false, true));
        Assert.False(prefs.DrawPageCard(false, true, true));
        prefs.PageCard = false;
        Assert.False(prefs.DrawPageCard(false, false, true));
    }
}
