using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class FloatResizeTests
{
    private static readonly FloatFrame Video = new(100, 200, 400, 225);

    [Theory]
    [InlineData(FloatEdge.Right, 80, 0, 100, 177.5)]
    [InlineData(FloatEdge.Left, -80, 0, 20, 177.5)]
    [InlineData(FloatEdge.Top, 0, -45, 60, 155)]
    [InlineData(FloatEdge.Bottom, 0, 45, 60, 200)]
    [InlineData(FloatEdge.TopLeft, -80, -45, 20, 155)]
    [InlineData(FloatEdge.TopRight, 80, -45, 100, 155)]
    [InlineData(FloatEdge.BottomLeft, -80, 45, 20, 200)]
    [InlineData(FloatEdge.BottomRight, 80, 45, 100, 200)]
    public void EdgesStayAnchoredAndMaintainTheMovieAspectRatio(FloatEdge edge, double dx, double dy, double x, double y) =>
        Assert.Equal(new FloatFrame(x, y, 480, 270), Video.Resize(edge, dx, dy, 1000));

    [Fact]
    public void DiagonalsFollowTheGreatestChangeAndOppositeForcesCancel()
    {
        Assert.Equal(500, Video.Resize(FloatEdge.BottomRight, 100, 11, 900).Width);
        Assert.Equal(500, Video.Resize(FloatEdge.BottomRight, 1, 56.25, 900).Width);
        Assert.Equal(Video, Video.Resize(FloatEdge.BottomRight, 80, -45, 900));
        Assert.Equal(260, Video.Resize(FloatEdge.TopLeft, 300, 225, 900).Width);
        Assert.Equal(900, Video.Resize(FloatEdge.BottomLeft, -650, 400, 900).Width);
    }

    [Fact]
    public void RestoreOnlyOnAScreenShowingMostOfTheWindow()
    {
        var left = new FloatFrame(-1920, 0, 1920, 1080);
        Assert.False(Video.Fits(left));
        Assert.True((Video with { X = -1650 }).Fits(left));
        Assert.True((Video with { X = -200 }).Fits(left));
        Assert.False((Video with { X = -198 }).Fits(left));
        Assert.False((Video with { Width = double.NaN }).Fits(left));
        Assert.False((Video with { Width = 4000 }).Fits(left));
        Assert.Equal(new FloatFrame(-400, 200, 400, 225), Video.Kept(left));
    }

    [Fact]
    public void CompactAndCornerMovesRespectTheWorkingArea()
    {
        var area = new FloatFrame(0, 30, 1440, 900);
        Assert.Equal(new FloatFrame(280, 301.25, 220, 123.75), Video.Tuck(area));
        Assert.Equal(new FloatFrame(1028, 42, 400, 225), Video.Corner(area, 20, 1));
        Assert.Equal(new FloatFrame(12, 693, 400, 225), Video.Corner(area, 1, 20));
        Assert.Equal(new FloatFrame(1028, 693, 400, 225), Video.Corner(area, 20, 9));
        Assert.Equal(new FloatFrame(12, 42, 400, 225), Video.Corner(area, -20, -9));
    }

    [Fact]
    public void SettingsAndFrameSurviveRestart()
    {
        var prefs = new Preferences();
        Assert.True(prefs.FloatsOnLeave && prefs.FloatFlicks && prefs.FloatMinimizes && prefs.MeetPiP);
        Assert.False(prefs.FloatsAway || prefs.FloatYouTubeSkipAd);
        Assert.Equal(FloatStyle.Search, prefs.FloatStyle);
        prefs.FloatsOnLeave = false;
        prefs.FloatsAway = true;
        prefs.FloatStyle = FloatStyle.System;
        prefs.FloatYouTubeSkipAd = true;
        prefs.FloatFrame = Video;
        var copy = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.False(copy.FloatsOnLeave);
        Assert.True(copy.FloatsAway && copy.FloatYouTubeSkipAd);
        Assert.Equal(FloatStyle.System, copy.FloatStyle);
        Assert.Equal(Video, copy.FloatFrame);
    }
}
