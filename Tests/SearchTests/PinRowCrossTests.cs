using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PinRowCrossTests
{
    [Fact]
    public void ClosingAndRestoringAPinnedSplitKeepsThePairAndResetsBothHomes()
    {
        var browser = new Browser(new WindowSession(), new());
        browser.Restore();
        var loose = browser.Active!;
        loose.Url = "https://example.org/";
        var left = browser.Open("https://example.org/left");
        var right = browser.Open("https://example.org/right");
        Assert.True(browser.Split(left, right));
        Assert.True(browser.DropTab(right, DropZone.Listed, 0));
        right.Waiting = false;
        browser.Select(loose);
        Assert.True(browser.CanClose(left));
        Assert.True(browser.CanClose(right));
        Assert.False(browser.CanClose(right, member => member == right));
        left.Url += "/story";
        right.Url += "/post";
        Assert.True(browser.CanClose(right, _ => true));
        browser.Select(right);
        browser.PutDownPin(left);
        Assert.False(browser.CanClose(left));
        Assert.False(browser.CanClose(right));
        Assert.Same(loose, browser.Active);
        Assert.True(left.PutDown && right.PutDown);
        Assert.Equal("https://example.org/left", left.Url);
        Assert.Equal("https://example.org/right", right.Url);
        var json = System.Text.Json.JsonSerializer.Serialize(browser.Session.Snapshot());
        var restored = new Browser(System.Text.Json.JsonSerializer.Deserialize<WindowSession>(json)!, new());
        restored.Restore();
        Assert.Equal(loose.Id, restored.Active!.Id);
        var row = restored.Space.Tabs.Single(tab => tab.Id == left.Id);
        Assert.Equal([left.Id, right.Id], restored.PinUnit(row).Select(member => member.Id));
        restored.Select(row);
        Assert.Equal([left.Id, right.Id], restored.Space.Panes);
        restored.DeletePin(row);
        Assert.Equal(loose.Id, Assert.Single(restored.Space.Tabs).Id);
        Assert.Empty(restored.Space.Splits);
    }

    [Fact]
    public void MinusIsHiddenOnAClosedPinAndDeleteRemainsAvailable()
    {
        Assert.False(new Preferences().PinCrossDeletes);
        Assert.True(PinIconHome.ShowsClose(false, true, false));
        Assert.True(PinIconHome.ShowsClose(true, false, false));
        Assert.False(PinIconHome.ShowsClose(true, true, false));
        Assert.True(PinIconHome.ShowsClose(true, true, true));
    }

    [Fact]
    public void CloseResetsThePinAndDeleteReopensOnlyItsPage()
    {
        var browser = new Browser(new WindowSession(), new());
        browser.Restore();
        var kept = browser.Active!;
        var pin = browser.Open("https://example.org/");
        pin.SetPin(true, true);
        Assert.True(browser.CanClose(pin));
        Assert.True(browser.CanClose(kept));
        pin.Url += "article";
        browser.PutDownPin(pin);
        Assert.True(pin.PutDown);
        Assert.False(browser.CanClose(pin));
        pin.Url += "another";
        Assert.True(browser.CanClose(pin));
        browser.PutDownPin(pin);
        Assert.False(browser.CanClose(pin));
        Assert.Equal("https://example.org/", pin.Url);
        Assert.Same(kept, browser.Active);
        Assert.Null(browser.Reopen());
        browser.Select(pin);
        Assert.False(pin.PutDown);
        browser.DeletePin(pin);
        Assert.Same(kept, Assert.Single(browser.Space.Tabs));
        Assert.False(browser.Reopen()!.IsPin);
    }
}
