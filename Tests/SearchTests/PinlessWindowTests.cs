using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinlessWindowTests
{
    [Fact]
    public void OffAsItComesAndNoMenuItemUntilTurnedOn()
    {
        var prefs = Preferences.FreshInstall();
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        Assert.False(prefs.TabsOutPinless);
        Assert.False(browser.OffersPinless);
        Assert.False(browser.NewWindowRecord(browser.Active!, true).Pinless);
        prefs.TabsOutPinless = true;
        Assert.True(browser.OffersPinless);
        Assert.Equal("Hide Pins in This Window", browser.PinlessTitle);
        Assert.True(browser.NewWindowRecord(browser.Active!, true).Pinless);
        Assert.False(browser.NewWindowRecord(browser.Active!, false).Pinless);
        browser.Session.PrivateWindow = true;
        Assert.False(browser.OffersPinless);
        Assert.False(browser.NewWindowRecord(browser.Active!, true).Pinless);
        browser.TogglePinless();
        Assert.False(browser.HidesPins);
    }

    [Fact]
    public void HiddenPinsLeaveTheDrawnRowAndTheNumberKeys()
    {
        var (browser, prefs, pin, loose) = Row();
        var original = browser.Space.Tabs.ToArray();
        Assert.Contains(pin, browser.DrawnTabs);
        browser.TogglePinless();
        prefs.TabsOutPinless = false;
        Assert.True(browser.OffersPinless);
        Assert.Equal("Show Pins in This Window", browser.PinlessTitle);
        Assert.Equal(original, browser.Space.Tabs);
        Assert.Same(loose, Assert.Single(browser.DrawnTabs));
        Assert.Same(loose, Assert.Single(browser.NumberedTabs()).Page);
        Assert.Null(browser.StepTab(1));
        Assert.DoesNotContain(browser.SwitcherTabs(), tab => tab.IsPin);
        browser.TogglePinless();
        Assert.Equal(original, browser.DrawnTabs);
        Assert.False(browser.OffersPinless);
    }

    [Fact]
    public void APinInFrontGivesWayWhenPinsGo()
    {
        var (browser, _, pin, loose) = Row();
        browser.Open("https://example.test/other");
        browser.Select(loose);
        browser.Select(pin);
        browser.TogglePinless();
        Assert.Same(loose, browser.Active);
        Assert.False(pin.PutDown);
        Assert.Equal("https://example.test/one", pin.PinHome);
        var alternate = new Workspace { Tabs = [new Tab { Url = "https://example.test/three", Pinned = true }] };
        alternate.ActiveId = alternate.Tabs[0].Id;
        browser.Session.Spaces.Add(alternate);
        browser.SwitchSpace(alternate);
        Assert.Equal(Address.Blank, browser.Active!.Url);
        Assert.True(alternate.Tabs.Exists(tab => tab.IsPin));
        browser.SwitchSpace(browser.Session.Spaces[0]);
        Assert.Same(loose, browser.Active);
    }

    [Fact]
    public void TheWindowRecordKeepsTheChoice()
    {
        var (browser, prefs, _, loose) = Row();
        browser.TogglePinless();
        var json = System.Text.Json.JsonSerializer.Serialize(browser.Session.Snapshot());
        var record = System.Text.Json.JsonSerializer.Deserialize<WindowSession>(json)!;
        Assert.True(record.Pinless);
        Assert.False(System.Text.Json.JsonSerializer.Deserialize<WindowSession>("{}")!.Pinless);
        Assert.DoesNotContain("\"pinless\"", System.Text.Json.JsonSerializer.Serialize(new WindowSession()));
        var reopened = new Browser(record, prefs);
        reopened.Restore();
        Assert.Equal(loose.Id, reopened.Active!.Id);
        Assert.Single(reopened.DrawnTabs);
        Assert.Equal(3, reopened.Space.Tabs.Count(tab => tab.IsPin));
    }

    private static (Browser, Preferences, Tab, Tab) Row()
    {
        var prefs = new Preferences { TabsOutPinless = true };
        var browser = new Browser(new WindowSession(), prefs);
        browser.Restore();
        var first = browser.Active!;
        first.Url = "https://example.test/one";
        first.SetPin(true);
        browser.Open("https://example.test/two").SetPin(true, row: true);
        browser.Open("https://example.test/shared").SharedPinUrl = "https://example.test/shared";
        var loose = browser.Open("https://example.test/loose");
        return (browser, prefs, first, loose);
    }
}
