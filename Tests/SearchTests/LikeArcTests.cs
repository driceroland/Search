using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class LikeArcTests
{
    private static Preferences UnlikeArc() => new()
    {
        Layout = TabLayout.AcrossTop, SidebarOnRight = true, Sidebar = SidebarState.Icons, Narrowed = true,
        UsesSpaces = false, ListPins = false, PinsGoHome = false, PinsPeek = true, FloatingNewTab = false,
        CloseAfterHours = 0, FloatsOnLeave = false, FloatsAway = false, SwipeBackCloses = false,
        PeekModifier = LinkPeekKey.Alt, PeekLinks = false, RoomyTabs = false, SiteIcons = false
    };

    [Fact]
    public void SetUpNamesEveryChangeAndUndoPutsItBack()
    {
        var p = UnlikeArc();
        var original = System.Text.Json.JsonSerializer.Serialize(p);
        Assert.False(p.LooksLikeArc());
        Assert.Equal(new[] { "tabs on the left", "Spaces", "pinned rows", "pins keep their site", "the floating new tab",
            "tabs close after 12 hours", "the video floats on its own", "swipe back closes a link's tab",
            "Shift-click peeks at a link" }, p.SetUpLikeArc());
        Assert.True(p.LooksLikeArc() && p.CanUndoArc());
        Assert.True(p.UsesSpaces && p.ListPins && p.FloatingNewTab && p.PinsGoHome && p.PinsPeek);
        Assert.True(p.SwipeBackCloses && p.PeekLinks && p.FloatsOnLeave);
        Assert.False(p.FloatsAway || p.Narrowed || p.SidebarOnRight || p.RoomyTabs || p.SiteIcons);
        Assert.Equal(TabLayout.Sidebar, p.Layout);
        Assert.Equal(SidebarState.Full, p.Sidebar);
        Assert.Equal(12, p.CloseAfterHours);
        Assert.Equal(LinkPeekKey.Shift, p.PeekModifier);
        Assert.Empty(p.SetUpLikeArc());
        Assert.True(p.UndoArc());
        Assert.False(p.CanUndoArc() || p.UndoArc());
        Assert.Equal(original, System.Text.Json.JsonSerializer.Serialize(p));
    }

    [Fact]
    public void ChoicesAlreadyMadeAreLeftAlone()
    {
        var p = UnlikeArc();
        p.FloatsAway = p.PeekLinks = true;
        p.CloseAfterHours = 168;
        var changes = p.SetUpLikeArc();
        Assert.Equal(6, changes.Count);
        Assert.True(p.FloatsAway && p.LooksLikeArc());
        Assert.False(p.FloatsOnLeave);
        Assert.Equal(168, p.CloseAfterHours);
        Assert.Equal(LinkPeekKey.Alt, p.PeekModifier);
        p.FloatingNewTab = false;
        Assert.False(p.CanUndoArc() || p.UndoArc());
        Assert.True(p.UsesSpaces);
    }
}
