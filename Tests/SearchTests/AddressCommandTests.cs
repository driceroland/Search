using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class AddressCommandTests
{
    [Theory]
    [InlineData("  Preferences ", "preferences")]
    [InlineData("private TAB", "private")]
    [InlineData("open blank tab", null)]
    [InlineData("show back history", null)]
    [InlineData("show forward history", null)]
    [InlineData("boost", null)]
    [InlineData("css", null)]
    [InlineData("settings for gmail", null)]
    [InlineData("sett", null)]
    [InlineData("downlaods", null)]
    public void OnlyWholeAliasesRunOnReturn(string typed, string? id) =>
        Assert.Equal(id, AddressCommands.Exact(typed)?.Id);

    [Theory]
    [InlineData("down", "download")]
    [InlineData("dwn", "download")]
    [InlineData("Downl", "download")]
    [InlineData("dowloads", "download")]
    [InlineData("priv", "private")]
    [InlineData("setings", "preferences")]
    [InlineData("side", "sidebar")]
    [InlineData("weather", null)]
    [InlineData("downlaods", "download")]
    [InlineData("do", null)]
    [InlineData("downloads", null)]
    [InlineData("downloads.example.com", null)]
    public void SuggestionsDoNotRunPartialTermsOrTreatAddressesAsCommands(string typed, string? id) =>
        Assert.Equal(id, AddressCommands.Near(typed)?.Id);

    [Fact]
    public void SpacesAreOnlyOfferedWhenEnabled()
    {
        Assert.Null(AddressCommands.Exact("new space", false));
        Assert.Null(AddressCommands.Near("spac", false));
        Assert.Equal("newSpace", AddressCommands.Exact("new space", true)?.Id);
        Assert.Equal("newSpace", AddressCommands.Near("spac", true)?.Id);
    }

    [Fact]
    public void MenuWordsUseTheReleaseAliasesAndPrioritizeNamesThatStartWithTheQuery()
    {
        var commands = new (string Id, string Title)[]
        {
            ("zoomReset", "Reset Zoom"), ("zoomIn", "Zoom In"), ("zoomOut", "Zoom Out"),
            ("view.style", "Edit Site Style…"), ("hide", "Hide Elements…"), ("developer", "Developer Tools"),
            ("private", "New Private Tab"), ("pip", "Float Video"), ("bookmarks.bar", "Show Bookmarks Bar"),
            ("tabs.sleep", "Put Tab to Sleep")
        };
        string[] List(string text, int limit = 4) => AddressCommands.Listed(text, commands,
            command => command.Title, command => command.Id, limit).Select(item => item.Id).ToArray();
        Assert.Equal(["zoomIn", "zoomOut"], List("zoom", 2));
        Assert.Equal(["zoomIn", "zoomOut", "zoomReset"], List("zoom"));
        Assert.Equal(["hide"], List("hide el"));
        Assert.Equal(["hide"], List("zap"));
        Assert.Equal(["developer"], List("devtools"));
        Assert.Equal(["view.style"], List("CSS"));
        Assert.Equal(["view.style"], List("boost"));
        Assert.Equal(["bookmarks.bar"], List("bar bookm"));
        Assert.Equal(["private"], List("priv tab"));
        Assert.Equal(["pip"], List("picture in picture"));
        Assert.Equal(["tabs.sleep"], List("discard"));
        Assert.Empty(List("zo"));
        Assert.Empty(List("zoom.com"));
        Assert.Empty(List("zoom", 0));
        Assert.True(AddressCommands.RequiresPage("reader"));
        Assert.True(AddressCommands.RequiresPage("view.style"));
        Assert.False(AddressCommands.RequiresPage("bookmarks.bar"));
    }

    [Fact]
    public void LiveMenuTitlesKeepTheirCanonicalWordsWithoutOutrankingVisibleMatches()
    {
        var commands = new (string Id, string Title, string Keywords)[]
        {
            ("bookmarks.bar", "Hide Bookmarks Bar", "Show Bookmarks Bar"),
            ("bookmarks", "Show Bookmarks", ""),
            ("spaces.2", "Design Studio", "Space 2"),
            ("reopen", "Reopen 3 Closed Tabs", "Reopen closed tab")
        };
        string[] List(string text) => AddressCommands.Listed(text, commands, item => item.Title, item => item.Id,
            keywords: item => item.Keywords).Select(item => item.Title).ToArray();
        Assert.Equal(["Show Bookmarks", "Hide Bookmarks Bar"], List("show bookm"));
        Assert.Equal(["Design Studio"], List("space 2"));
        Assert.Equal(["Design Studio"], List("stud des"));
        Assert.Equal(["Reopen 3 Closed Tabs"], List("reopen closed tab"));

        var words = Fuzzy.Words("show bookm");
        Assert.True(AddressCommands.MenuRank(words, "Show Bookmarks", "bookmarks", "") >
            AddressCommands.MenuRank(words, "Hide Bookmarks Bar", "bookmarks.bar", "Show Bookmarks Bar"));
        Assert.True(AddressCommands.RepresentsAlias("spaces.new", AddressCommands.Exact("new space")?.Id));
        Assert.Null(AddressCommands.Exact("hide bookmarks bar"));
        Assert.Null(AddressCommands.Exact("Design Studio"));
    }

    [Fact]
    public void ExtensionActionsMatchNameAndButtonLabelAndSkipDisabledOrMissingButtons()
    {
        var entries = new Dictionary<string, ExtensionEntry>
        {
            [new string('a', 32)] = new("A Dark Tool", "popup.html", null, null),
            [new string('b', 32)] = ExtensionEntry.Read("Dark Reader", """
                {"action":{"default_title":"Night mode","default_popup":"popup.html"}}
                """),
            [new string('c', 32)] = new("Dark Theme", null, "panel.html", null),
            [new string('d', 32)] = new("Dark Off", "popup.html", null, null) { Enabled = false },
            [new string('e', 32)] = new("Dark Options", null, null, "options.html"),
            [new string('f', 32)] = new("A Dark Page", "action.html", null, null)
        };
        string[] Names(string typed) => AddressCommands.Extensions(typed, entries).Select(item => item.Value.Name).ToArray();
        Assert.Equal(["Dark Reader", "Dark Theme", "A Dark Tool"], Names("da"));
        Assert.Equal(["Dark Reader"], Names("Dark re"));
        Assert.Equal(["Dark Reader"], Names("mod dar"));
        foreach (var phrase in new[] { "", "d", "dark.com", "https://dark.com", "reader.org" })
            Assert.Empty(Names(phrase));
        Assert.Empty(AddressCommands.Extensions("bit", new Dictionary<string, ExtensionEntry>()));
    }

    [Fact]
    public void StartsWordDistinguishesComponentsFromEmbeddedStrings()
    {
        Assert.True(Fuzzy.StartsWord("api", "team/api"));
        Assert.True(Fuzzy.StartsWord("api", "rapid-api"));
        Assert.False(Fuzzy.StartsWord("api", "rapid"));
        Assert.False(Fuzzy.StartsWord("api", "가api"));
        Assert.True(Fuzzy.StartsWord("/api", "team/api"));
        Assert.False(Fuzzy.StartsWord("", "anything"));
    }

    [Fact]
    public void AnExactHistoryMatchComesBeforeATypoOnlyBookmark()
    {
        var library = new Library();
        var bookmark = new Bookmark("Nodes dashboard", "https://dashboards.example/d/nodes");
        library.Bookmarks.Add(bookmark);
        Assert.Equal(bookmark.Url, Assert.Single(library.Offers("noda")).Url);
        library.Record(new Tab { Title = "Noda", Url = "https://wiki.example/noda" });
        Assert.Equal(["https://wiki.example/noda", bookmark.Url], library.Offers("noda").Select(item => item.Url));
        Assert.Equal(bookmark.Url, library.Offers("nodes").First().Url);
        library.Record(new Tab { Title = "대한민국 기사", Url = "https://example.org/notes" });
        Assert.Equal("https://example.org/notes", Assert.Single(library.Offers("대한국민 notes")).Url);
    }

    [Fact]
    public void MenuAndSettingsMatchesUseWordPrefixesInEitherOrder()
    {
        Assert.True(AddressCommands.MatchesMenuTitle("el hide", "Hide an element"));
        Assert.True(AddressCommands.MatchesMenuTitle("appear", "Appearance Settings"));
        Assert.False(AddressCommands.MatchesMenuTitle("appear.example", "Appearance Settings"));
    }

    [Theory]
    [InlineData("hist bac", AddressCommands.BackHistory)]
    [InlineData("forward history", AddressCommands.ForwardHistory)]
    public void TabHistoryCommandsAreDiscoverableAsMenuSuggestions(string typed, string expected)
    {
        var commands = new[]
        {
            (Id: AddressCommands.BackHistory, Title: "Show Back History"),
            (Id: AddressCommands.ForwardHistory, Title: "Show Forward History"),
        };
        Assert.Equal(expected, Assert.Single(AddressCommands.Listed(typed, commands, item => item.Title, item => item.Id)).Id);
    }
}
