using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class TabShortcutHintTests
{
    [Fact]
    public void NumberHintsAreOffUntilRequestedAndStored()
    {
        var prefs = new Preferences();
        Assert.False(prefs.ShowsTabShortcuts);
        prefs.ShowsTabShortcuts = true;
        var encoded = System.Text.Json.JsonSerializer.Serialize(prefs);
        Assert.Contains("\"tabs.shortcuts\":true", encoded);
        Assert.True(System.Text.Json.JsonSerializer.Deserialize<Preferences>(encoded)!.ShowsTabShortcuts);
    }

    [Fact]
    public void NineAlwaysSelectsLastAndTheFirstEightSelectByPosition()
    {
        Assert.Equal(12, Browser.NumberIndex(9, 13));
        Assert.Equal(3, Browser.NumberIndex(9, 4));
        Assert.Equal(-1, Browser.NumberIndex(9, 0));
        Assert.Equal(-1, Browser.NumberIndex(7, 5));
        for (int n = 1; n <= 8; n++) Assert.Equal(n - 1, Browser.NumberIndex(n, 12));
    }

    [Fact]
    public void NumbersCountFoldedGroupsAndSplitsOnceAndSkipSleepingGroupMembers()
    {
        var group = new TabGroup { Collapsed = true };
        var tabs = Enumerable.Range(1, 6).Select(n => new Tab { Url = "https://example.test/" + n, Waiting = false }).ToList();
        tabs[0].Pinned = true;
        tabs[1].GroupId = tabs[2].GroupId = group.Id;
        tabs[1].PutDown = true;
        tabs[2].Waiting = true;
        var space = new Workspace { Tabs = tabs, Groups = [group], ActiveId = tabs[5].Id,
            Splits = [[tabs[3].Id, tabs[4].Id]] };
        var prefs = new Preferences();
        var browser = new Browser(new WindowSession { SpaceId = space.Id, Spaces = [space] }, prefs);
        Guid[] Order() => browser.NumberedTabs().Select(entry => entry.Id).ToArray();
        Assert.Equal(new[] { tabs[0].Id, tabs[3].Id, tabs[5].Id }, Order());
        tabs[2].Waiting = false;
        tabs[2].LastUsed = DateTimeOffset.UtcNow.AddSeconds(1);
        Assert.Equal(new[] { tabs[0].Id, group.Id, tabs[3].Id, tabs[5].Id }, Order());
        Assert.Same(tabs[2], browser.NumberedTabs()[1].Page);
        browser.Select(tabs[2], keepFolded: true);
        Assert.Equal(group.Id, browser.NumberedTabs()[1].Id);
        group.Collapsed = false;
        prefs.TabKeyPins = TabKeyPins.None;
        Assert.Equal(new[] { tabs[2].Id, tabs[3].Id, tabs[5].Id }, Order());
        browser.Select(tabs[5]);
        Assert.DoesNotContain(browser.NumberedTabs(tab => tab == tabs[2]), item => item.Id == tabs[2].Id);
    }
}
