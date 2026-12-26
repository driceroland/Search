using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class MeetPiPTests
{
    [Theory]
    [InlineData("https://meet.google.com/abc-defg-hij", true)]
    [InlineData("https://MEET.GOOGLE.COM:443/", true)]
    [InlineData("https://meet.google.com:444/abc", false)]
    [InlineData("http://meet.google.com/abc", false)]
    [InlineData("https://sub.meet.google.com/", false)]
    [InlineData("https://meet.google.com.example.org/", false)]
    [InlineData("https://name@meet.google.com/", false)]
    [InlineData("https://meet.google.com@example.org/", false)]
    public void OnlyTheSecureMeetOriginCanOfferAnInteractiveCall(string url, bool applies) =>
        Assert.Equal(applies, MeetPiP.Applies(new Uri(url)));

    [Fact]
    public void MeetHasItsOwnSwitchEvenWhenVideoFloatingIsOff()
    {
        var meet = new Uri("https://meet.google.com/call");
        var prefs = new Preferences { FloatsOnLeave = false, FloatsAway = false };
        Assert.True(FloatPolicy.OffersChoice(prefs, meet, false));
        Assert.True(FloatPolicy.MayLift(prefs, meet, FloatReason.LeaveTab, false, false));
        Assert.False(FloatPolicy.MayLift(prefs, meet, FloatReason.LeaveTab, false, true));
        Assert.False(FloatPolicy.MayLift(prefs, meet, FloatReason.LeaveTab, true, false));
        Assert.False(FloatPolicy.MayLift(prefs, meet, FloatReason.LeaveWindow, false, false));
        prefs.MeetPiP = false;
        prefs.FloatsOnLeave = true;
        Assert.False(FloatPolicy.MayLift(prefs, meet, FloatReason.LeaveTab, false, false));
    }

    [Fact]
    public void GroundedAndPrivateTabsOnlyFloatOnRequest()
    {
        var url = new Uri("https://example.test/video");
        var prefs = new Preferences { FloatsAway = true };
        Assert.False(FloatPolicy.OffersChoice(prefs, url, true));
        Assert.True(FloatPolicy.OffersChoice(prefs, url, false));
        foreach (var reason in new[] { FloatReason.LeaveTab, FloatReason.LeaveWindow })
        {
            Assert.True(FloatPolicy.MayLift(prefs, url, reason, false, false));
            Assert.False(FloatPolicy.MayLift(prefs, url, reason, true, false));
            Assert.False(FloatPolicy.MayLift(prefs, url, reason, false, true));
            Assert.False(FloatPolicy.MayLift(prefs, new Uri("about:blank"), reason, false, false));
        }
        Assert.True(FloatPolicy.MayLift(prefs, url, FloatReason.Command, true, true));
    }
}
