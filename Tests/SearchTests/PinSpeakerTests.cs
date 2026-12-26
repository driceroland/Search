using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinSpeakerTests
{
    [Fact]
    public void TheSpeakerStaysWhenAMutedTabGoesQuiet()
    {
        var tab = new Tab();
        var changes = 0;
        tab.SoundChanged += () => changes++;
        Assert.False(tab.ShowsSpeaker);
        tab.PlayingAudio = true;
        Assert.True(tab.ShowsSpeaker);
        tab.Muted = true;
        tab.PlayingAudio = false;
        Assert.True(tab.ShowsSpeaker);
        tab.Muted = false;
        Assert.False(tab.ShowsSpeaker);
        Assert.Equal(4, changes);
    }
}
