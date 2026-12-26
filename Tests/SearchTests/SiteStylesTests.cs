using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SiteStylesTests : IDisposable
{
    private readonly string folder = Path.Combine(Path.GetTempPath(), "styles-" + Guid.NewGuid().ToString("N"));
    public void Dispose()
    {
        if (Directory.Exists(folder)) Directory.Delete(folder, recursive: true);
    }

    [Fact]
    public void ASiteIsItsHostWithoutWww()
    {
        Assert.Equal("example.test", SiteStyles.Host(new Uri("https://www.Example.test/a?b")));
        Assert.Equal("news.example.test", SiteStyles.Host(new Uri("http://news.example.test/")));
        Assert.Equal("www2.example.test", SiteStyles.Host(new Uri("https://www2.example.test/")));
        Assert.Equal("xn--bcher-kva.example", SiteStyles.Host(new Uri("https://bücher.example/")));
        Assert.Null(SiteStyles.Host(new Uri("about:blank")));
        Assert.Null(SiteStyles.Host(new Uri("file:///W:/page.html")));
        Assert.Null(SiteStyles.Host(null));
    }

    [Fact]
    public void StylesAreKeptAndReadBack()
    {
        var store = new Store(folder);
        var styles = new SiteStyles(store) { On = true };
        const string css = "body { background: pink !important; }\n/* \"quoted\" */";
        Assert.True(styles.Set("www.example.test", css));
        styles.Set("other.test", "body { color: red }");
        styles.Set("other.test", "  \n ");
        Assert.Equal("example.test", Assert.Single(styles.All()).Key);
        styles.Write(store);
        var again = new SiteStyles(store);
        Assert.Equal(css, again.Written("example.test"));
        Assert.Null(again.Css("example.test"));
        again.On = true;
        Assert.Equal(css, again.Css("example.test"));
        Assert.Null(again.Css("other.test"));
        again.Set("example.test", "");
        again.Write(store);
        Assert.Empty(new SiteStyles(store).All());
    }

    [Fact]
    public void TheEditorResizesAndKeepsItsSize()
    {
        var prefs = new Preferences();
        var first = StylePanelSize.Kept(prefs);
        Assert.Equal(new StylePanelSize(420, 220), first);
        var larger = first.Pulled(-180, 200, 1200, 900);
        Assert.Equal(new StylePanelSize(600, 420), larger);
        Assert.Equal(StylePanelSize.Least, first.Pulled(500, -500, 1200, 900));
        var most = first.Pulled(-5000, 5000, 1200, 900);
        Assert.True(most.Width < 1200 && most.Height < 900);
        larger.Keep(prefs);
        var restored = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.Equal(larger, StylePanelSize.Kept(restored));
    }

    [Fact]
    public void TurningTheSettingOffKeepsTheStyles()
    {
        var styles = new SiteStyles(new Store(folder)) { On = true };
        Assert.True(new Preferences().SitesStyles);
        styles.Set("a.test", "p { color: red }");
        Assert.NotEmpty(styles.DocumentStart(new Library()));
        styles.On = false;
        Assert.Null(styles.Css("a.test"));
        Assert.Equal("p { color: red }", styles.Written("a.test"));
        Assert.Empty(styles.DocumentStart(new Library()));
        Assert.False(JsonSerializer.Deserialize<Preferences>("""{"sites.styles":false}""")!.SitesStyles);
    }

    [Fact]
    public void OldWindowsSheetsStayWithinTheirProfileUntilEdited()
    {
        var styles = new SiteStyles(new Store(folder)) { On = true };
        var first = new Library();
        var second = new Library();
        var address = new Uri("https://www.example.test/");
        first.Site(address).Css = "h1{color: red}";
        Assert.Equal("h1{color: red}", styles.Css("example.test", first));
        Assert.Null(styles.Css("example.test", second));
        styles.Set("example.test", "h2{color: blue}", first);
        Assert.Empty(first.Site(address).Css);
        Assert.Equal("h2{color: blue}", styles.Css("example.test", second));
        styles.Set("example.test", "", first);
        Assert.Null(styles.Css("example.test", first));
    }

    [Fact]
    public void InvalidOrOversizedChangesDoNotRemoveThePreviousSheet()
    {
        var styles = new SiteStyles(new Store(folder));
        Assert.True(styles.Set("a.test", "p{}"));
        Assert.False(styles.Set("a.test", new string('é', SiteStyles.Limit / 2 + 1)));
        Assert.False(styles.Set("user@a.test", "a{}"));
        Assert.False(styles.Set("a.test/path", "a{}"));
        Assert.Equal("p{}", styles.Written("a.test"));
    }
}
