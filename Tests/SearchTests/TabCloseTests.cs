using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class TabCloseTests
{
    private static Tab Page(string id, DateTimeOffset seen) => new() { Url = "https://example.test/" + id, LastUsed = seen };

    [Fact]
    public void NeverIsTheDefaultAndTheTimeCountsFromLeavingThePage()
    {
        var settings = new Preferences();
        var now = DateTimeOffset.UtcNow;
        var tab = Page("old", now.AddDays(-50));
        Assert.False(Closing.Due(tab, settings, now));
        settings.CloseAfterHours = (int)TabLife.HalfDay;
        tab.LeftScreen = now.AddHours(-11);
        Assert.False(Closing.Due(tab, settings, now));
        Assert.True(Closing.Due(tab, settings, now.AddHours(1)));
    }

    [Fact]
    public void PrivatePinnedGroupedNamedBusyBlankAndKeptAwakeTabsAreNeverArchived()
    {
        var settings = new Preferences { CloseAfterHours = 12 };
        var now = DateTimeOffset.UtcNow;
        foreach (Action<Tab> protect in new Action<Tab>[]
        {
            tab => tab.Private = true, tab => tab.Pinned = true, tab => tab.SharedPinUrl = tab.Url,
            tab => tab.GroupId = Guid.NewGuid(), tab => tab.Name = "Keep",
            tab => tab.PlayingAudio = true, tab => tab.Draft = "not sent",
            tab => tab.Url = Address.Blank, tab => tab.Url = Address.Settings,
            tab => settings.KeepAwake(tab, true)
        })
        {
            var tab = Page("old", now.AddDays(-2));
            Assert.True(Closing.Due(tab, settings, now));
            protect(tab);
            Assert.False(Closing.Due(tab, settings, now));
        }
    }

    [Fact]
    public void LettingGoStartsTheClockAgainWithoutChangingTabOrder()
    {
        var settings = new Preferences { CloseAfterHours = 12 };
        var old = DateTimeOffset.UtcNow.AddDays(-4);
        foreach (Action<Tab> release in new Action<Tab>[]
        {
            tab => { tab.Pinned = true; tab.Pinned = false; },
            tab => { tab.Name = "named"; tab.Name = null; },
            tab => { tab.GroupId = Guid.NewGuid(); tab.GroupId = null; },
            tab => { tab.SharedPinUrl = tab.Url; tab.SharedPinUrl = null; }
        })
        {
            var tab = Page("once-kept", old);
            release(tab);
            var restored = JsonSerializer.Deserialize<Tab>(JsonSerializer.Serialize(tab))!;
            Assert.Equal(old, restored.LastUsed);
            Assert.NotNull(restored.LetGo);
            Assert.False(Closing.Due(restored, settings, DateTimeOffset.UtcNow));
            Assert.True(Closing.Due(restored, settings, restored.LeftSince.AddHours(12)));
        }
    }

    [Fact]
    public void BothSplitMembersMustBeDueAndStillTogetherAfterDraftChecks()
    {
        var settings = new Preferences { CloseAfterHours = 12 };
        var now = DateTimeOffset.UtcNow;
        var first = Page("one", now.AddDays(-2));
        var second = Page("two", now);
        var space = new Workspace { Tabs = [first, second], Splits = [[first.Id, second.Id]] };
        Assert.Empty(Closing.Candidates(space, settings, now, _ => true));
        second.LastUsed = first.LastUsed;
        Assert.Empty(Closing.Candidates(space, settings, now, tab => tab == first));
        var together = Assert.Single(Closing.Candidates(space, settings, now, _ => true));
        Assert.True(Closing.StillTogether(space, together));
        space.Splits.Clear();
        Assert.False(Closing.StillTogether(space, together));
    }

    [Fact]
    public void ParkedClosuresDoNotEnterTheVisibleSpacesReopenStack()
    {
        var settings = new Preferences();
        var now = DateTimeOffset.UtcNow;
        var here = Page("front", now);
        var parked = Page("parked", now.AddDays(-1));
        var next = Page("next", now);
        var foreground = new Workspace { Tabs = [here], ActiveId = here.Id };
        var background = new Workspace { Tabs = [parked, next], ActiveId = parked.Id };
        var browser = new Browser(new WindowSession { Spaces = [foreground, background], SpaceId = foreground.Id }, settings);
        browser.Restore();
        browser.Retire(background, [parked]);
        Assert.Same(here, browser.Active);
        Assert.Same(next, background.Active);
        Assert.Empty(browser.RecentlyClosed);
    }
}
