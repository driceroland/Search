using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SpaceRoutesTests
{
    [Theory]
    [InlineData("notion.so", "notion.so")]
    [InlineData("  https://www.Notion.so/page?x=1 ", "notion.so")]
    [InlineData("*.notion.so", "notion.so")]
    [InlineData("Docs.Google.com.", "docs.google.com")]
    [InlineData("localhost:3000", "localhost")]
    [InlineData("127.0.0.1", "127.0.0.1")]
    [InlineData("[::1]:8000", "::1")]
    [InlineData("www.com", "www.com")]
    [InlineData("", null)]
    [InlineData("   ", null)]
    [InlineData("notion", null)]
    [InlineData("a..b", null)]
    [InlineData("not a site", null)]
    [InlineData("https://", null)]
    [InlineData("mailto:me@figma.com", null)]
    [InlineData("file:///tmp/a.html", null)]
    [InlineData("search://settings", null)]
    public void TypedSitesNormalizeToTheRuleKey(string input, string? expected) =>
        Assert.Equal(expected, SpaceRoutes.Site(input));

    [Fact]
    public void SpecificSubdomainsWinAndLocalAddressesStayDistinct()
    {
        var home = Guid.NewGuid();
        var work = Guid.NewGuid();
        SpaceRoute[] routes = [new("google.com", home), new("docs.google.com", work),
            new("localhost", work), new("127.0.0.1", home)];
        Assert.Equal(home, Match("https://google.com/"));
        Assert.Equal(home, Match("https://mail.google.com/x"));
        Assert.Equal(work, Match("https://docs.google.com/d/1"));
        Assert.Equal(work, Match("http://a.docs.google.com:8080/"));
        Assert.Equal(home, Match("https://www.google.com/"));
        Assert.Null(Match("https://notgoogle.com/"));
        Assert.Null(Match("https://google.com.evil.example/"));
        Assert.Null(Match("ftp://google.com/"));
        Assert.Null(Match("mailto:me@google.com"));
        Assert.Equal(work, Match("http://localhost:5173/"));
        Assert.Equal(home, Match("http://127.0.0.1:8000/"));
        Assert.Null(Match("http://[::1]:8000/"));
        Guid? Match(string link) => SpaceRoutes.Match(new(link), routes)?.Space;
    }

    [Fact]
    public void OffAndGoneSpacesAndOnlyOutsideFallbacks()
    {
        var home = new Workspace();
        var work = new Workspace();
        var prefs = new Preferences();
        Assert.False(prefs.SendsLinksToSpaces);
        Assert.Empty(prefs.SpaceRoutes);
        Assert.Null(prefs.SpaceForOtherLinks);
        Assert.True(SpaceRoutes.Set(prefs, "figma.com", work.Id));
        Assert.False(SpaceRoutes.Set(prefs, "not a site", home.Id));
        var target = "https://www.figma.com/file/1";
        Assert.Null(Choose(target));
        prefs.SendsLinksToSpaces = true;
        Assert.Null(Choose(target));
        prefs.UsesSpaces = true;
        Assert.Same(work, Choose(target));
        Assert.Null(Choose("https://else.example/", true));
        prefs.SpaceForOtherLinks = home.Id;
        Assert.Same(work, Choose(target, true));
        Assert.Same(home, Choose("https://else.example/", true));
        Assert.Null(Choose("https://else.example/"));
        Assert.Null(Choose("mailto:me@example.com", true));
        prefs.SpaceForOtherLinks = Guid.NewGuid();
        Assert.Null(Choose("https://else.example/", true));
        SpaceRoutes.Set(prefs, "www.figma.com", Guid.NewGuid());
        Assert.Single(prefs.SpaceRoutes);
        Assert.Null(Choose(target));
        prefs.SendsLinksToSpaces = false;
        prefs.SpaceForOtherLinks = home.Id;
        Assert.Null(Choose("https://else.example/", true));
        Workspace? Choose(string url, bool outside = false) => SpaceRoutes.Destination(new(url), prefs, [home, work], outside);
    }

    [Fact]
    public void LegacySessionRulesMoveToPortablePreferencesAndSurviveRestart()
    {
        var directory = Directory.CreateTempSubdirectory("Search-Routes-");
        try
        {
            var store = new Store(directory.FullName);
            var prefs = new Preferences();
            var space = new Workspace { LandHere = ["www.figma.com", "*.figma.com"] };
            SpaceRoutes.Migrate(prefs, [space]);
            Assert.Empty(space.LandHere);
            prefs.SpaceForOtherLinks = space.Id;
            store.Write("preferences", prefs);
            var loaded = store.Read("preferences", () => new Preferences());
            Assert.Equal(new("figma.com", space.Id), Assert.Single(loaded.SpaceRoutes));
            Assert.Equal(space.Id, loaded.SpaceForOtherLinks);
            Assert.True(loaded.UsesSpaces && loaded.SendsLinksToSpaces);
        }
        finally { directory.Delete(recursive: true); }
    }
}
