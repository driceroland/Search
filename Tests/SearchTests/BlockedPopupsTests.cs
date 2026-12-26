using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class BlockedPopupsTests
{
    [Fact]
    public void OneMiddlePressCanBeSpentOnceAndTheClickDoesNotRearmIt()
    {
        var gesture = new PopupGesture();
        const string page = "https://a.com:443";
        Assert.False(gesture.Spent(1));
        gesture.Record(page, "middle", 1);
        Assert.True(gesture.Middle);
        Assert.False(gesture.Spent(1.1));
        Assert.True(gesture.Take(page, 1.2, true));
        Assert.False(gesture.Take(page, 1.3, true));
        Assert.True(gesture.Spent(3));
        Assert.False(gesture.Spent(7));
        gesture.Record(page, "input", 8);
        Assert.False(gesture.Middle);
        gesture.Record(page, "middle", 9);
        gesture.Record(page, "click", 9.1);
        Assert.True(gesture.Middle);
        Assert.Null(gesture.Claim(9.2));
        Assert.True(gesture.Spent(10));
    }

    [Fact]
    public void ChoicesRequireAWebPageAndTheAskingFrameMustBeOnItsSite()
    {
        var list = new BlockedPopups();
        var prefs = new Preferences { PopupSites = ["hark.com"] };
        var top = new Uri("https://app.hark.com/chat");
        Assert.Equal("hark.com", BlockedPopups.Site(top));
        Assert.Equal("bbc.co.uk", BlockedPopups.Site(new("https://www.bbc.co.uk/")));
        Assert.Equal("127.0.0.1", BlockedPopups.Site(new("http://127.0.0.1:8080/x")));
        Assert.Equal("hark.com/chat?b=1", BlockedPopups.Label(new("https://www.hark.com/chat?b=1#heading")));
        Assert.True(list.Allows(prefs, top, top));
        Assert.True(list.Allows(prefs, top, new("https://cdn.hark.com")));
        Assert.False(list.Allows(prefs, top, new("https://ads.example.net")));
        Assert.False(list.Allows(prefs, top, new("https://hark.com.evil.net")));
        Assert.False(list.Allows(prefs, top, null));
        Assert.False(list.Allows(prefs, new("https://example.com"), top));
        Assert.False(list.Allows(new(), top, top));
        Assert.Null(BlockedPopups.Openable(null));
        foreach (var address in new[] { "javascript:alert(1)", "data:text/html,hi", "blob:https://hark.com/1234",
            "file:///etc/hosts", "about:blank", "about:srcdoc", "ftp://example.com/", "https://a:b@example.org/" })
        {
            var url = new Uri(address);
            Assert.Null(BlockedPopups.Openable(url));
            Assert.Null(BlockedPopups.Site(url));
            Assert.True(list.Note(url));
            Assert.Null(list.Take(url));
            Assert.Empty(list.Requests);
        }
    }

    [Fact]
    public void KeepFiveDistinctAddressesAndForgetThemOnCommit()
    {
        var list = new BlockedPopups();
        Assert.True(list.Note(null));
        Assert.False(list.Note(null));
        for (var n = 0; n < 8; n++)
        {
            var address = $"https://example.test/x#{n}";
            Assert.True(list.Note(new(address)));
            Assert.False(list.Note(new(address)));
        }
        Assert.Equal(5, list.Requests.Count);
        Assert.Equal("#3", list.Requests[0]!.Fragment);
        var last = list.Requests[^1];
        Assert.Same(last, list.Take(last));
        Assert.Null(list.Take(last));
        list.Committed();
        Assert.Empty(list.Requests);
    }

    [Fact]
    public void OnlyNormalExceptionsAreSavedAndPrivateChoicesDieWithTheTab()
    {
        var dir = Directory.CreateTempSubdirectory("popup-sites-");
        try
        {
            var store = new Store(dir.FullName);
            var prefs = new Preferences();
            var tab = new Tab { Private = true };
            var top = new Uri("https://app.hark.com/chat");
            tab.Popups.Note(new("https://hark.com/answer/1"));
            tab.Popups.AllowSite(prefs, top, true);
            Assert.Empty(tab.Popups.Requests);
            Assert.True(tab.Popups.Allows(prefs, top, top));
            Assert.False(new Tab().Popups.Allows(prefs, top, top));
            Assert.Empty(prefs.PopupSites);
            Assert.DoesNotContain("hark.com", System.Text.Json.JsonSerializer.Serialize(tab));
            tab.Popups.Close();
            Assert.False(tab.Popups.Allows(prefs, top, top));
            tab.Popups.AllowSite(prefs, top, false);
            store.Write("prefs", prefs);
            var loaded = store.Read("prefs", () => new Preferences());
            Assert.Equal(["hark.com"], loaded.PopupSites);
            Assert.True(new Tab { Private = true }.Popups.Allows(loaded, top, top));
            loaded.PopupSites.Clear();
            store.Write("prefs", loaded);
            Assert.Empty(store.Read("prefs", () => new Preferences()).PopupSites);
        }
        finally { dir.Delete(recursive: true); }
    }
}
