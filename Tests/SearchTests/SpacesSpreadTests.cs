using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SpacesSpreadTests
{
    [Fact]
    public void SpreadPreferencesAreOptInAndRoundTripIndependently()
    {
        var defaults = JsonSerializer.Deserialize<Preferences>("{}")!;
        Assert.False(defaults.SpacesSpread);
        Assert.False(defaults.SpacesSpreadPages);
        var prefs = new Preferences { SpacesSpread = true, SpacesSpreadPages = true };
        Assert.False(prefs.ShowsSpacesSpread);
        prefs.UsesSpaces = true;
        using var stored = JsonDocument.Parse(JsonSerializer.Serialize(prefs));
        Assert.True(stored.RootElement.GetProperty("spaces.spread").GetBoolean());
        Assert.True(stored.RootElement.GetProperty("spaces.spreadPages").GetBoolean());
        Assert.False(stored.RootElement.TryGetProperty(nameof(Preferences.ShowsSpacesSpread), out _));
        var restored = JsonSerializer.Deserialize<Preferences>(stored.RootElement)!;
        Assert.True(restored.ShowsSpacesSpread);
        Assert.True(restored.SpacesSpreadPages);
    }

    [Theory]
    [InlineData(2, 220, 1180, SpreadPlace.Spaces, 504)]
    [InlineData(6, 220, 1180, SpreadPlace.Spaces, 394)]
    [InlineData(6, 220, 1680, SpreadPlace.Spaces, 814)]
    [InlineData(6, 220, 1180, SpreadPlace.Bookmarks, 590)]
    [InlineData(1, 220, 1440, SpreadPlace.Downloads, 514)]
    [InlineData(1, 220, 1440, SpreadPlace.Settings, 694)]
    [InlineData(5, 270, 520, SpreadPlace.Spaces, 270)]
    public void SpreadWidthKeepsRoomForThePage(int count, double least, double across, SpreadPlace place, double expected)
    {
        Assert.Equal(expected, SpreadLayout.Width(count, least, across, place));
    }

    [Fact]
    public void SharedPinPreviewPredictsTheLivePinWithoutMutatingEitherSpace()
    {
        const string url = "https://example.com/pin";
        var live = new Tab { SharedPinUrl = url, Url = url + "/live", Waiting = false };
        var parked = new Tab { SharedPinUrl = url, Url = url };
        var current = new Workspace { Tabs = [live], ActiveId = live.Id };
        var next = new Workspace { Tabs = [parked], ActiveId = parked.Id };
        var separate = new Workspace { Profile = "Work" };
        var browser = MakeBrowser(current, [next, separate], new Preferences { UsesSpaces = true, PinsSameTab = true });

        Assert.Same(live, browser.SharedTabInSpread(next, url));
        Assert.Null(browser.SharedTabInSpread(separate, url));
        Assert.Same(parked, next.Active);
        Assert.Same(live, current.Active);
        browser.SwitchSpace(next);
        Assert.Same(live, next.Active);
        Assert.Same(parked, current.Active);
    }

    [Fact]
    public void ParkedCloseKeepsTheCurrentSpaceAndCanBeReopened()
    {
        var going = Page("going");
        var other = Page("other");
        var sibling = Page("sibling");
        var current = new Workspace { Tabs = [Page("current")] };
        var parked = new Workspace { Tabs = [going, other, sibling], ActiveId = going.Id, Splits = [[going.Id, sibling.Id]] };
        var browser = MakeBrowser(current, [parked]);

        Assert.True(browser.CloseInSpread(parked, going));
        Assert.Same(current, browser.Space);
        Assert.Same(sibling, parked.Active);
        Assert.Empty(parked.Splits);
        Assert.Single(browser.RecentlyClosed);
        Assert.Same(going, browser.Reopen());
        Assert.Same(parked, browser.Space);
        Assert.Equal(new[] { going.Id, sibling.Id }, Assert.Single(parked.Splits));
    }

    [Fact]
    public void DropIntoAGroupUnfoldsItAndRetainsTheSplitDuringLocalReorder()
    {
        var first = Page("first");
        var second = Page("second");
        var existing = Page("existing");
        var target = new TabGroup { Name = "Target", Collapsed = true };
        var leaving = new TabGroup { Name = "Leaving" };
        first.GroupId = second.GroupId = leaving.Id;
        existing.GroupId = target.Id;
        var workspace = new Workspace { Tabs = [first, second, existing], Groups = [leaving, target], Splits = [[first.Id, second.Id]] };
        var browser = MakeBrowser(workspace, []);

        Assert.True(browser.MoveTabInSpread(workspace, first, workspace, target, existing));
        Assert.False(target.Collapsed);
        Assert.Same(target, Assert.Single(workspace.Groups));
        Assert.Equal(new[] { first, second, existing }, workspace.Tabs);
        Assert.All(workspace.Tabs, tab => Assert.Equal(target.Id, tab.GroupId));
        Assert.Equal(new[] { first.Id, second.Id }, Assert.Single(workspace.Splits));
    }

    [Fact]
    public void SpreadMovesWholeGroupsAndRejectsMovesThatWouldMixPrivateOrPinnedTabs()
    {
        var first = Page("first");
        var second = Page("second");
        var secret = Page("secret");
        secret.Private = true;
        var pinned = Page("pinned");
        pinned.SetPin(true);
        var group = new TabGroup { Name = "Research", FolderColour = 2, Collapsed = true };
        first.GroupId = second.GroupId = group.Id;
        var source = new Workspace { Tabs = [pinned, first, second, secret], Groups = [group], ActiveId = first.Id };
        var target = new Workspace { Profile = "Work" };
        var sameProfile = new Workspace();
        var browser = MakeBrowser(source, [target, sameProfile]);

        Assert.False(browser.MoveTabInSpread(source, pinned, target));
        Assert.False(browser.MoveTabInSpread(source, secret, target));
        Assert.False(browser.MoveSpaceInSpread(source, target));
        Assert.True(browser.MoveSpaceInSpread(source, sameProfile));
        Assert.Equal(new[] { target, sameProfile, source }, browser.Session.Spaces);
        Assert.True(browser.MoveGroupInSpread(source, group, target, null));
        Assert.Empty(source.Groups);
        Assert.Equal(new[] { pinned, secret }, source.Tabs);
        Assert.Equal(new[] { first, second }, target.Tabs);
        Assert.Same(group, Assert.Single(target.Groups));
        Assert.True(group.Collapsed);
        Assert.Same(first, target.Active);
        Assert.Same(source, browser.Space);
    }

    private static Tab Page(string title) => new() { Title = title, Url = "https://example.com/" + title };

    private static Browser MakeBrowser(Workspace current, Workspace[] others, Preferences? prefs = null)
    {
        var browser = new Browser(new WindowSession { SpaceId = current.Id, Spaces = [current, .. others] }, prefs ?? new Preferences());
        browser.Restore(resetPins: false);
        return browser;
    }
}
