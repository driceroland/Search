using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class DownloadFlightTests
{
    private static readonly (double X, double Y) Click = (600, 300);
    private static readonly (double X, double Y) Foot = (80, 760);
    private static readonly (double X, double Y) Strip = (1180, 26);

    [Fact]
    public void TheFlightStartsAtTheClickAndEndsAtTheButton()
    {
        Assert.Equal(Click, DownloadFlight.Point(Click, Foot, 0));
        Assert.Equal(Foot, DownloadFlight.Point(Click, Foot, 1));
    }

    [Fact]
    public void ItBowsUpAboveTheHigherEndButNoFurtherThanTheLift()
    {
        var highest = Enumerable.Range(0, 1001).Min(step => DownloadFlight.Point(Click, Foot, step / 1000d).Y);
        Assert.True(highest < Click.Y - 10);
        Assert.True(highest >= Click.Y - DownloadFlight.Lift);
    }

    [Fact]
    public void ItGlidesSlowOffAndSlowIn()
    {
        Assert.True(DownloadFlight.Glide(.1) < .1);
        Assert.Equal(.5, DownloadFlight.Glide(.5), 3);
        Assert.True(DownloadFlight.Glide(.9) > .9);
    }

    [Fact]
    public void ToTheStripItNeverLeavesTheWindowsTop()
    {
        var highest = Enumerable.Range(0, 1001).Min(step => DownloadFlight.Point(Click, Strip, step / 1000d).Y);
        Assert.True(highest >= DownloadFlight.Roof - .5);
    }

    [Fact]
    public void ItSwellsMidFlightAndLandsAtHalfItsSize()
    {
        Assert.Equal(1, DownloadFlight.Scale(0), 3);
        Assert.True(DownloadFlight.Scale(.4) > 1.2);
        Assert.Equal(DownloadFlight.Landing, DownloadFlight.Scale(1), 3);
    }

    [Fact]
    public void ItFadesInAsItLiftsOffAndOutAsItLands()
    {
        Assert.Equal(0, DownloadFlight.Opacity(0), 3);
        Assert.Equal(1, DownloadFlight.Opacity(DownloadFlight.FadeIn), 3);
        Assert.Equal(1, DownloadFlight.Opacity(.5), 3);
        Assert.Equal(0, DownloadFlight.Opacity(1), 3);
    }

    [Fact]
    public void ItsOffUnlessTurnedOn()
    {
        Assert.False(new Preferences().AnimatesDownloads);
        Assert.False(Preferences.FreshInstall().AnimatesDownloads);
    }

    [Fact]
    public void APressIsLocalRecentAndSubjectToMotionPreferences()
    {
        Assert.True(DownloadFlight.CanLaunch(true, false, false, true, 1.999));
        Assert.False(DownloadFlight.CanLaunch(true, false, false, true, 2));
        Assert.False(DownloadFlight.CanLaunch(true, true, false, true, 0));
        Assert.False(DownloadFlight.CanLaunch(false, false, false, true, 0));
        Assert.False(DownloadFlight.CanLaunch(true, false, true, true, 0));
        Assert.False(DownloadFlight.CanLaunch(true, false, false, false, 0));
    }

    [Fact]
    public void LowPowerAndFoldedWindowsFollowTheReleaseTimingsAndInsets()
    {
        Assert.Equal(.6, DownloadFlight.Duration(false));
        Assert.Equal(.4, DownloadFlight.Duration(true));
        Assert.Equal(1.06, DownloadFlight.Check, 3);
        Assert.Equal(.16, DownloadFlight.CheckFade);
        Assert.Equal((24d, 776d), DownloadFlight.EdgeCenter(1200, 800, false));
        Assert.Equal((1176d, 776d), DownloadFlight.EdgeCenter(1200, 800, true));
        Assert.Equal(34, DownloadFlight.EdgeRoom);
    }
}
