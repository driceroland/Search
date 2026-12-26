using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SidePanelTests
{
    [Fact]
    public void ToolbarSwitchesDefaultOffAndUseReleaseKeys()
    {
        var defaults = JsonSerializer.Deserialize<Preferences>("{}")!;
        Assert.False(defaults.PanelBeside);
        Assert.False(defaults.PanelToolbar);
        var prefs = JsonSerializer.Deserialize<Preferences>("""{"address.panelBeside":true,"address.panelToolbar":false}""")!;
        Assert.True(prefs.PanelBeside);
        Assert.False(prefs.PanelToolbar);
        prefs.PanelToolbar = true;
        using var saved = JsonDocument.Parse(JsonSerializer.Serialize(prefs));
        Assert.True(saved.RootElement.GetProperty("address.panelBeside").GetBoolean());
        Assert.True(saved.RootElement.GetProperty("address.panelToolbar").GetBoolean());
    }

    [Theory]
    [InlineData("example.com", "https://example.com/")]
    [InlineData("http://example.com/a", "http://example.com/a")]
    [InlineData("https://example.com/a?b=1#c", "https://example.com/a?b=1#c")]
    public void FieldNavigatesToWebsites(string input, string url) => Assert.Equal(url, WebPanelSites.Target(input)?.AbsoluteUri);

    [Theory]
    [InlineData("javascript:alert(1)")]
    [InlineData("javascript://%0aalert(1)")]
    [InlineData("file:///W:/example.html")]
    [InlineData("data:text/html,<b>hi</b>")]
    [InlineData("search://settings/")]
    [InlineData("about:blank")]
    [InlineData("chrome-extension://abc/page.html")]
    [InlineData("ftp://example.com")]
    [InlineData("hello world")]
    [InlineData("")]
    public void FieldNeverSearchesOrOpensOtherSchemes(string text)
    {
        Assert.Null(WebPanelSites.Target(text));
        Assert.Null(WebPanelSites.OpenAddress(text));
    }

    [Fact]
    public void ArrivedAddressIsEditableAndIdentifiesInsecurePages()
    {
        var url = new Uri("http://user:secret@www.example.com/a?b=1");
        Assert.Equal("http://www.example.com/a?b=1", WebPanelSites.Editable(url));
        Assert.Equal("example.com (not secure)", WebPanelSites.Label(url));
        Assert.Equal("", WebPanelSites.Editable(null));
        Assert.Equal("", WebPanelSites.Label(null));
    }

    [Fact]
    public void SavedSitesAreLimitedToOnePerHostAndStripCredentials()
    {
        var site = WebPanelSites.Keep("https://user:secret@chat.deepseek.com/inbox", "Inbox", []);
        Assert.Equal(new WebPanelSite("Inbox", "https://chat.deepseek.com/inbox"), site);
        Assert.Null(WebPanelSites.Keep("http://www.chat.deepseek.com:8080/a/chat/s/1", "Another chat", [site!]));
        Assert.Null(WebPanelSites.Keep("https://www.claude.ai/chats", "Claude", []));
        Assert.Null(WebPanelSites.Keep("file:///W:/example.html", "Local notes", []));
    }

    [Fact]
    public void SavedSiteNamesFitOnOneLine()
    {
        var url = new Uri("https://www.example.com/");
        Assert.Equal("example.com", WebPanelSites.Name("  ", url));
        Assert.Equal("Mail moc.elgoog Inbox", WebPanelSites.Name("Mail\n\u202Emoc.elgoog\u202C  Inbox", url));
        var longName = string.Concat(Enumerable.Repeat("🔷", 41));
        Assert.Equal(string.Concat(Enumerable.Repeat("🔷", 39)) + "…", WebPanelSites.Name(longName, url));
    }

    [Fact]
    public void SavedSitesAndLastAddressRoundTripWithTheProfileLibrary()
    {
        var profile = new Library();
        Assert.Empty(profile.OwnPanelSites);
        Assert.Null(profile.LastPanelSite);
        profile.OwnPanelSites.Add(new("Example", "https://example.com/"));
        profile.LastPanelSite = "https://example.com/";
        var json = JsonSerializer.Serialize(profile);
        var restored = JsonSerializer.Deserialize<Library>(json)!;
        Assert.Equal(profile.OwnPanelSites, restored.OwnPanelSites);
        Assert.Equal(profile.LastPanelSite, restored.LastPanelSite);
        Assert.Empty(new Library().OwnPanelSites);
    }

    [Fact]
    public void PanelWidthKeepsTheUsersChoiceInAReasonableRange()
    {
        Assert.Equal(380, new Preferences().SidePanelWidth);
        Assert.Equal(300, WebPanelSites.KeptWidth(200));
        Assert.Equal(640, WebPanelSites.KeptWidth(700));
        Assert.Equal(380, WebPanelSites.KeptWidth(double.NaN));
        Assert.Equal(280, WebPanelSites.VisibleWidth(380, 600));
        Assert.Equal(380, WebPanelSites.VisibleWidth(380, 900));
    }
}
