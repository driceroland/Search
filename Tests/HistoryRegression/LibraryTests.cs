using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class LibraryTests
{
    [Fact]
    public void BookmarkHtmlRoundTripsFoldersAndRejectsUnsafeSchemes()
    {
        const string input = """
            <DL><p><DT><H3>Search &amp; Work</H3><DL><p>
            <DT><A HREF="https://example.test/?a=1&amp;b=2">One &lt; Two</A>
            <DT><A HREF="javascript:alert(1)">Unsafe</A>
            <DT><A HREF="file:///C:/test">File</A></DL><p></DL><p>
            """;
        var bookmark = Assert.Single(Library.ImportBookmarks(input));
        Assert.Equal(new Bookmark("One < Two", "https://example.test/?a=1&b=2", "Search & Work"), bookmark);
        Assert.Equal(bookmark, Assert.Single(Library.ImportBookmarks(Library.ExportBookmarks([bookmark]))));
    }

    [Fact]
    public void HistoryDoesNotRecordPrivateLocalOrBlankTabs()
    {
        var library = new Library();
        library.Record(new Tab { Private = true, Url = "https://private.example/" });
        library.Record(new Tab { Url = "file:///C:/file.html" });
        library.Record(new Tab());
        library.Record(new Tab { Url = "https://one.example/", Title = "One" });
        library.Record(new Tab { Url = "https://one.example/", Title = "Updated" });
        Assert.Equal("Updated", Assert.Single(library.History).Title);
        Assert.Equal("https://one.example/", Assert.Single(library.Offers("Updated")).Url);
    }

    [Fact]
    public void AddressOffersPreferExactMatchesAndForgiveTypos()
    {
        var library = new Library { Bookmarks = [new Bookmark("Downloads", "https://example.test/downloads")] };
        Assert.Equal("Downloads", Assert.Single(library.Offers("dwonloads")).Label);
        Assert.Equal("Downloads", Assert.Single(library.Offers("dwn")).Label);
        Assert.Empty(library.Offers("qz"));
    }

    [Fact]
    public void NetworkBlockerRespectsDomainBoundariesAndFirstPartyPages()
    {
        var tracker = new Uri("https://stats.doubleclick.net/track");
        Assert.True(Shield.Blocks(tracker, new Uri("https://example.org")));
        Assert.False(Shield.Blocks(tracker, new Uri("https://doubleclick.net")));
        Assert.False(Shield.Blocks(new Uri("https://not-doubleclick.net/a"), new Uri("https://example.org")));
        Assert.Contains(".adsbygoogle", Shield.Cosmetics);
    }

    [Theory]
    [InlineData("https://example.test/?a=1&utm_source=test&gclid=2&b=a%2Fb#part", "https://example.test/?a=1&b=a%2Fb#part")]
    [InlineData("https://example.test/?utm_source=test&sig=keep", "https://example.test/?utm_source=test&sig=keep")]
    [InlineData("https://youtu.be/watch?si=who", "https://youtu.be/watch")]
    [InlineData("https://example.test/?si=value", "https://example.test/?si=value")]
    public void CleanAddressDoesNotChangeFunctionalParametersOrSignedUrls(string input, string expected) =>
        Assert.Equal(expected, Shield.CleanLink(new Uri(input)).AbsoluteUri);

    [Fact]
    public void StoreKeepsTheLastReadableVersionAfterAFailedRead()
    {
        var directory = Path.Combine(Path.GetTempPath(), "search-test-" + Guid.NewGuid().ToString("N"));
        try
        {
            var store = new Store(directory);
            Assert.Equal(Look.System, store.Read("preferences", () => new Preferences()).Look);
            store.Write("preferences", new Preferences { Look = Look.Dark });
            store.Write("preferences", new Preferences { Look = Look.Light });
            File.WriteAllText(Path.Combine(directory, "preferences.json"), "{");
            Assert.Equal(Look.Dark, store.Read("preferences", () => new Preferences()).Look);
            Assert.Contains("preferences", store.ReadWarning);
        }
        finally
        {
            if (Directory.Exists(directory)) Directory.Delete(directory, recursive: true);
        }
    }
}
