using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class AddressCommandTests
{
    [Theory]
    [InlineData("  Preferences ", "preferences")]
    [InlineData("private TAB", "private")]
    [InlineData("open blank tab", "blankTab")]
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
}
