using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class HomeGridTests
{
    private static Bookmark Page(string title, string folder) => new(title, $"https://{title}.example/", folder);

    [Fact]
    public void OnlyTopLevelHomeSitesInFolderOrder()
    {
        var profile = new Library { Bookmarks = [Page("elsewhere", ""), Page("nested", "Work / Home")] };
        Assert.Empty(HomeGrid.Sites(profile));
        profile.Bookmarks.AddRange([Page("a", " hOmE "), Page("deep", " hOmE  / Sub"), Page("b", " hOmE ")]);
        for (var index = 0; index < 20; index++) profile.Bookmarks.Add(Page($"s{index}", " hOmE "));
        var shown = HomeGrid.Sites(profile);
        Assert.Equal(16, shown.Count);
        Assert.Equal(["a", "b", "s0"], shown.Take(3).Select(item => item.Title));
        Assert.Equal("s13", shown[^1].Title);
        profile.Bookmarks = [Page("new", "Home")];
        Assert.Equal("new", Assert.Single(HomeGrid.Sites(profile)).Title);
    }

    [Fact]
    public void StopsAfterEnoughAcceptedSites()
    {
        var profile = new Library { Bookmarks =
            [Page("a", "Home"), Page("deep", "Home / Nested"), Page("b", "Home"), Page("c", "Home"), Page("d", "Home")] };
        var visited = new List<string>();
        var pages = HomeGrid.Sites(profile, 2, url => { visited.Add(url.Host); return url.Host != "b.example"; });
        Assert.Equal(["a.example", "b.example", "c.example"], visited);
        Assert.Equal(["a", "c"], pages.Select(page => page.Title));
        Assert.Empty(HomeGrid.Sites(profile, 0));
    }

    [Fact]
    public void EmptyBlankTabShowsGridUntilTypingStarts()
    {
        Assert.True(new Preferences().HomeBookmarks);
        Assert.True(HomeGrid.ShowsSites(true, ""));
        Assert.False(HomeGrid.ShowsSites(true, "a"));
        Assert.False(HomeGrid.ShowsSites(false, ""));
    }

    [Theory]
    [InlineData(0, 0)]
    [InlineData(1, 50)]
    [InlineData(4, 50)]
    [InlineData(5, 108)]
    [InlineData(12, 166)]
    [InlineData(16, 224)]
    public void GridHeightLeavesSpaceForTiles(int count, double height) => Assert.Equal(height, HomeGrid.Height(count));
}
