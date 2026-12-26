using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class LiveFoldersTests
{
    private static readonly Uri Source = new("https://blog.example/feeds/main.xml");
    private static FeedRead? Parse(string xml) => Feed.Parse(System.Text.Encoding.UTF8.GetBytes(xml), Source);

    [Fact]
    public void RssReadsTitlesLinksGuidAndEntities()
    {
        var feed = Parse("""
            <rss version="2.0"><channel><title>Tom &amp; Jerry&#8217;s</title>
            <item><title><![CDATA[Cats <b>&</b> dogs]]></title><link>https://blog.example/1</link></item>
            <item><title>Fish &amp;amp; chips &#x2014; again</title><link>/posts/1</link></item>
            <item><title>spread  over
              lines</title><link>two.html</link></item>
            <item><link>https://x.example/notes/7</link></item>
            <item><title>By guid</title><guid>https://x.example/g</guid></item>
            <item><title>No link</title><guid isPermaLink="false">123</guid></item>
            <item><title>Nowhere</title></item><item><link>javascript:x</link></item>
            </channel></rss>
            """)!;
        Assert.Equal("Tom & Jerry’s", feed.Title);
        Assert.Equal(Source, feed.Feed);
        Assert.Equal(["Cats <b>&</b> dogs", "Fish & chips — again", "spread over lines", "x.example/notes/7", "By guid"],
            feed.Items.Select(item => item.Title));
        Assert.Equal(["https://blog.example/1", "https://blog.example/posts/1", "https://blog.example/feeds/two.html",
            "https://x.example/notes/7", "https://x.example/g"], feed.Items.Select(item => item.Link));
    }

    [Fact]
    public void AtomUsesOnlyAlternateLinksAndEntryTitles()
    {
        var feed = Parse("""
            <feed xmlns="http://www.w3.org/2005/Atom"><title>Release notes</title>
            <entry><title type="html">v1.2 &lt;em&gt;stable&lt;/em&gt;</title>
            <link rel="self" href="/api/1"/><link rel="alternate" href="/releases/v1.2"/>
            <source><title>Different</title></source></entry>
            <entry><title>No rel</title><link href="/two"/></entry>
            <entry><title>Only self</title><link rel="self" href="/three"/></entry></feed>
            """)!;
        Assert.Equal("Release notes", feed.Title);
        Assert.Equal(["v1.2 stable", "No rel"], feed.Items.Select(item => item.Title));
        Assert.Equal("https://blog.example/releases/v1.2", feed.Items[0].Link);
    }

    [Fact]
    public void RdfAndIncompleteFeedsKeepFinishedPosts()
    {
        var rdf = Parse("""
            <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
              <channel><title>Old School</title></channel>
              <item><title>One</title><link>https://x.example/1</link></item>
            </rdf:RDF>
            """)!;
        Assert.Equal("Old School", rdf.Title);
        Assert.Equal("One", Assert.Single(rdf.Items).Title);
        Assert.Null(Parse("not xml at all"));
        Assert.Null(Parse("<html><title>Site</title></html>"));
        Assert.Null(Parse("<!DOCTYPE rss [<!ENTITY x 'ignored'>]><rss>&x;</rss>"));
        var broken = Parse("<rss><channel><item><title>Kept</title><link>/k</link></item><item><title>Bad &nbsp;")!;
        Assert.Equal("Kept", Assert.Single(broken.Items).Title);
        Assert.Equal("blog.example", broken.Title);
    }

    [Fact]
    public void TwelveDistinctPostsKeepIdsByLink()
    {
        var items = string.Concat(Enumerable.Range(1, 30).Select(i =>
            $"<item><title>P{i}</title><link>/{(i == 2 ? 1 : i)}</link></item>"));
        var feed = Parse("<rss><channel>" + items + "</channel></rss>")!;
        Assert.Equal(12, feed.Items.Count);
        Assert.Equal(["P1", "P3"], feed.Items.Take(2).Select(item => item.Title));
        var fresh = new FeedItem(Guid.NewGuid(), "New", "https://blog.example/recent");
        var updated = Feed.KeepingIds([fresh, feed.Items[0] with { Id = Guid.NewGuid() }], feed.Items);
        Assert.Equal(fresh, updated[0]);
        Assert.Equal(feed.Items[0], updated[1]);
    }

    [Fact]
    public void OnlyWebFeedsAreDiscoveredAndResolved()
    {
        var page = new Uri("https://site.example/blog/");
        var html = """
            <link rel="stylesheet" href="/style">
            <link rel="alternate" type="application/json" href="/feed.json">
            <LINK REL='alternate' TYPE='application/atom+xml' HREF='atom.xml?a=1&amp;b=2'>
            <link rel="alternate" type="application/rss+xml" href="/rss.xml">
            """;
        Assert.Equal("https://site.example/blog/atom.xml?a=1&b=2", Feed.Discover(System.Text.Encoding.UTF8.GetBytes(html), page)?.AbsoluteUri);
        Assert.Null(Feed.Discover("<link rel=alternate type=application/rss+xml href='javascript:x'>"u8.ToArray(), page));
        Assert.Null(Feed.Discover("<html></html>"u8.ToArray(), page));
        Assert.Equal("https://example.com/feed", Feed.Address("example.com/feed")?.AbsoluteUri);
        Assert.Equal("http://example.com/rss", Feed.Address("  http://example.com/rss  ")?.AbsoluteUri);
        foreach (var bad in new[] { "file:///etc/passwd", "javascript:alert(1)", "two words", "", "https://user:pass@example.org/" })
            Assert.Null(Feed.Address(bad));
    }

    [Fact]
    public void SessionAndExportPreserveFeedsAndUnreadablePostListsAreDiscarded()
    {
        var post = new FeedItem(Guid.NewGuid(), "A", "https://example.org/a");
        var group = new TabGroup { PinFolder = true, FeedUrl = Source.AbsoluteUri, Items = [post] };
        var json = System.Text.Json.JsonSerializer.Serialize(group);
        var restored = System.Text.Json.JsonSerializer.Deserialize<TabGroup>(json)!;
        Assert.Equal(post, Assert.Single(restored.Items!));
        var legacy = System.Text.Json.JsonSerializer.Deserialize<TabGroup>("""{"Name":"Work","Collapsed":true}""")!;
        Assert.False(legacy.IsLive);
        var plain = System.Text.Json.JsonSerializer.Serialize(legacy);
        Assert.DoesNotContain("FeedUrl", plain);
        Assert.DoesNotContain("Items", plain);
        var damaged = System.Text.Json.JsonSerializer.Deserialize<TabGroup>(
            """{"PinFolder":true,"FeedUrl":"https://example.org/feed","Items":"unavailable"}""")!;
        Assert.True(damaged.IsLive);
        Assert.Null(damaged.Items);
        var bundle = SpacesExport.Gather([new() { Spaces = [new() { Groups = [group] }] }], _ => new Library());
        var folder = Assert.Single(SpacesExport.Read(SpacesExport.Json(bundle)).Profiles[0].Spaces[0].Folders);
        Assert.Equal(Source.AbsoluteUri, folder.Feed);
        Assert.Equal(post.Link, Assert.Single(folder.Items!).Url);
    }

    [Fact]
    public void LiveFoldersCannotContainPinsOrSubfolders()
    {
        var browser = new Browser(new WindowSession(), new());
        browser.Restore();
        var live = browser.NewPinFolder("Blog")!;
        var plain = browser.NewPinFolder("Plain")!;
        live.FeedUrl = Source.AbsoluteUri;
        Assert.False(PinTree.CanMake(browser.Space, live.Id));
        Assert.False(PinTree.CanMove(browser.Space, plain.Id, live.Id));
        Assert.True(PinTree.CanMove(browser.Space, live.Id, plain.Id));
        var tab = browser.Open("https://example.org/post");
        Assert.False(browser.DropTab(tab, DropZone.Listed, 0, live.Id));
        plain.ParentId = live.Id;
        tab.SetPin(true, true, live.Id);
        PinTree.Normalize(browser.Space);
        Assert.Null(tab.GroupId);
        Assert.Null(plain.ParentId);
        var incoming = new SpacesExport.Space(browser.Space.Name)
        {
            Folders = [new("F", "Blog")], Pins = [new("Post", "https://other.example/post", true, "F")]
        };
        ImportSidebars.SearchSpaces(new([new("Profile", [], [incoming])]), browser.Session, [], _ => new(), true);
        Assert.NotEqual(live.Id, browser.Space.Tabs.Single(item => item.Label == "Post").GroupId);
    }
}
