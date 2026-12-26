using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SharedPinsTests
{
    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void PinsKeepTheirSiteGovernsRestorationAndClosing(bool keepSite)
    {
        var prefs = new Preferences { PinsPeek = keepSite, PinsGoHome = keepSite };
        var session = new WindowSession();
        var browser = new Browser(session, prefs);
        browser.Restore();
        const string home = "https://example.test/home";
        const string article = "https://example.test/article";
        var pin = browser.Open(home);
        pin.SetPin(true);
        pin.Url = article;
        browser.Restore();
        Assert.Equal(keepSite ? home : article, pin.Url);
        pin.Url = article;
        pin.ScrollY = 54;
        browser.PutDownPin(pin);
        Assert.True(pin.PutDown);
        Assert.False(browser.CanClose(pin));
        Assert.Equal(keepSite ? home : article, pin.Url);
        Assert.Equal(keepSite ? 0 : 54, pin.ScrollY);
        Assert.Equal(home, pin.PinHome);
    }

    [Fact]
    public void SameTabFollowsTheProfileOnlyWhenEnabled()
    {
        var prefs = new Preferences { UsesSpaces = true };
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var original = browser.Space;
        var shared = browser.Open("https://example.test/playing");
        shared.SharedPinUrl = "https://example.test/";
        shared.Waiting = false;
        var reading = browser.NewSpace("Reading", false);
        Assert.DoesNotContain(shared, reading.Tabs);
        Assert.Same(shared, original.Active);
        prefs.PinsSameTab = true;
        browser.SwitchSpace(original);
        browser.SwitchSpace(reading);
        Assert.Contains(shared, reading.Tabs);
        Assert.DoesNotContain(shared, original.Tabs);
        Assert.Equal(Address.Blank, browser.Active!.Url);
        var other = browser.NewSpace("Club", true);
        Assert.DoesNotContain(shared, other.Tabs);
        Assert.Contains(shared, reading.Tabs);
        browser.SwitchSpace(original);
        Assert.Same(shared, browser.Active);
        Assert.Equal("https://example.test/playing", browser.Active!.Url);
    }

    [Fact]
    public void ExchangingLivePagesPreservesSelectionAndSplitSlots()
    {
        var prefs = new Preferences { UsesSpaces = true };
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var first = browser.Space;
        var a = browser.Active!;
        var one = browser.Open("https://example.test/1");
        one.SharedPinUrl = "https://example.test/";
        one.Waiting = false;
        browser.Split(a, one);
        first.SetSplitWidths(first.Panes, [.7, .3]);
        var second = browser.NewSpace("Second", false);
        var b = browser.Active!;
        var two = browser.Open("https://example.test/2");
        two.SharedPinUrl = one.SharedPinUrl;
        two.Waiting = false;
        browser.Split(b, two);
        second.SetSplitWidths(second.Panes, [.4, .6]);
        var slept = new List<Tab>();
        browser.SharedPinDisplaced += slept.Add;
        prefs.PinsSameTab = true;
        browser.SwitchSpace(first);
        Assert.Same(two, browser.Active);
        Assert.Equal([a.Id, two.Id], first.Panes);
        Assert.Equal([b.Id, one.Id], second.Panes);
        Assert.Equal(.3, first.PaneShare(two.Id), 8);
        Assert.Equal(.6, second.PaneShare(one.Id), 8);
        Assert.Contains(two.Id, first.SplitFocus);
        Assert.Contains(one.Id, second.SplitFocus);
        Assert.Equal(one, Assert.Single(slept));
        Assert.True(one.Waiting);
        Assert.Equal("https://example.test/1", one.Url);
        Assert.Same(one, second.Active);
        browser.SwitchSpace(second);
        Assert.Same(two, browser.Active);
        Assert.Equal([b.Id, two.Id], second.Panes);
        Assert.Single(slept);
    }

    [Fact]
    public void ParkedOwnerKeepsItsPageThroughSeparateSignInsAndAnotherProfile()
    {
        const string home = "https://example.test/";
        var prefs = new Preferences { UsesSpaces = true, PinsSameTab = true };
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var first = browser.Space;
        var live = browser.Open(home + "playing");
        live.SharedPinUrl = home;
        live.Waiting = false;

        var isolated = browser.NewSpace("Separate", separateProfile: false, separateSignIns: true);
        var separatePage = browser.Open(home + "separate");
        separatePage.SharedPinUrl = home;
        separatePage.Waiting = false;
        var anotherProfile = browser.NewSpace("Work", separateProfile: true);
        var workPage = browser.Open(home + "work");
        workPage.SharedPinUrl = home;
        workPage.Waiting = false;
        Assert.Same(live, first.Active);
        Assert.Same(separatePage, isolated.Active);
        var target = new Workspace();
        browser.Session.Spaces.Add(target);

        Assert.Same(live, browser.SharedTabInSpread(target, home));
        Assert.Same(live, first.Active);
        browser.SwitchSpace(target);
        Assert.Contains(live, target.Tabs);
        Assert.Equal(Address.Blank, target.Active!.Url);
        Assert.Same(separatePage, isolated.Active);
        Assert.Same(workPage, anotherProfile.Active);

        browser.SwitchSpace(isolated);
        browser.HandOffSharedPinsBeforeRemoving(target);
        browser.Session.Spaces.Remove(target);
        browser.SwitchSpace(first);
        Assert.Same(live, first.Active);
    }

    [Fact]
    public void BuiltParkedPageTakesOverFromASleepingOwner()
    {
        const string home = "https://example.test/";
        var browser = new Browser(new WindowSession(), new Preferences { UsesSpaces = true, PinsSameTab = true });
        browser.Restore();
        var owner = browser.Space;
        var sleeping = browser.Open(home);
        sleeping.SharedPinUrl = home;
        var running = new Tab { SharedPinUrl = home, Url = home + "running", LastUsed = DateTimeOffset.MinValue };
        var parked = new Workspace { Tabs = [running], ActiveId = running.Id };
        browser.Session.Spaces.Add(parked);
        browser.RefreshSharedPinReuse();

        // The parked page can start after ownership was last claimed.
        Assert.Same(sleeping, owner.Active);
        running.Waiting = false;
        Assert.Same(running, browser.SharedTabInSpread(parked, home));
        browser.SwitchSpace(parked);
        Assert.Same(running, parked.Active);
        browser.SwitchSpace(owner);
        Assert.Same(running, owner.Active);
    }

    [Fact]
    public void ReopeningInASeparateStoreRemembersTheParkedPinOwner()
    {
        const string home = "https://example.test/";
        var prefs = new Preferences { UsesSpaces = true, PinsSameTab = true };
        var owner = new Workspace();
        var live = new Tab { SharedPinUrl = home, Url = home + "playing", Waiting = false, ScrollY = 164 };
        owner.Tabs.Add(live);
        owner.ActiveId = live.Id;
        var placeholder = new Tab { SharedPinUrl = home, Url = home };
        var target = new Workspace { Tabs = [placeholder], ActiveId = placeholder.Id };
        var browser = new Browser(new WindowSession { SpaceId = owner.Id, Spaces = [owner, target] }, prefs);
        browser.Restore(resetPins: false);
        browser.NewSpace("Separate", separateProfile: false, separateSignIns: true);

        var snapshot = JsonSerializer.Deserialize<WindowSession>(JsonSerializer.Serialize(browser.Session.Snapshot()))!;
        var restored = new Browser(snapshot, prefs);
        restored.Restore(resetPins: false);
        var destination = snapshot.Spaces.Single(space => space.Id == target.Id);
        restored.SwitchSpace(destination);
        Assert.Equal(live.Id, restored.Active!.Id);
        Assert.Equal(home + "playing", restored.Active.Url);
        Assert.Equal(164, restored.Active.ScrollY);
    }

    [Fact]
    public void APrivatePageIsNeverExchanged()
    {
        var prefs = new Preferences { UsesSpaces = true, PinsSameTab = true };
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var page = browser.Open("https://private.test/", isPrivate: true);
        page.SharedPinUrl = page.Url;
        var second = browser.NewSpace("Second", false);
        Assert.DoesNotContain(page, second.Tabs);
        Assert.DoesNotContain(browser.Session.Snapshot().Spaces.SelectMany(space => space.Tabs), t => t.Id == page.Id);
    }
}
