using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PageZoomTests
{
    private static readonly Uri Site = new("https://news.example.test/one");

    [Fact]
    public void StartsAtTheDefaultAndStoresOnlyTheExactHost()
    {
        var prefs = new Preferences { DefaultZoom = 1.25 };
        Assert.Equal(1.25, PageZoom.ForPage(prefs, Site));
        Assert.True(PageZoom.Remember(prefs, Site, 1.5, false, false));
        var entry = Assert.Single(prefs.PageZoomByHost);
        Assert.Equal("news.example.test", entry.Key);
        Assert.Equal(1.5, PageZoom.ForPage(prefs, new("http://NEWS.example.test:8080/two")));
        foreach (var other in new[] { "https://example.test", "https://www.news.example.test", "https://news.example.test.org" })
            Assert.Equal(1.25, PageZoom.ForPage(prefs, new(other)));
        prefs.DefaultZoom = .8;
        Assert.Equal(1.5, PageZoom.ForPage(prefs, Site));
        Assert.True(PageZoom.Remember(prefs, Site, .8, false, false));
        Assert.Empty(prefs.PageZoomByHost);
        prefs.DefaultZoom = .95;
        Assert.Equal(.95, PageZoom.ForPage(prefs, Site));
    }

    [Fact]
    public void CompensatesForRepeatedFloatingPointStepsAtTheDefault()
    {
        var prefs = new Preferences { DefaultZoom = .9 };
        Assert.True(PageZoom.Remember(prefs, Site, .91, false, false));
        Assert.True(PageZoom.Remember(prefs, Site, .9 * WheelZoom.Step / WheelZoom.Step, false, false));
        Assert.False(PageZoom.Remember(prefs, Site, .905, false, false));
        Assert.Empty(prefs.PageZoomByHost);
    }

    [Fact]
    public void PrivateTabsReadTheStartingZoomButNeverWriteOrClearIt()
    {
        var prefs = new Preferences { DefaultZoom = .85 };
        var legacy = new SitePreferences { Zoom = 1.4 };
        PageZoom.Remember(prefs, Site, 1.2, false, false);
        Assert.False(PageZoom.Remember(prefs, Site, 2, true, false, legacy));
        Assert.False(PageZoom.Remember(prefs, Site, .85, true, false, legacy));
        Assert.Equal(1.2, PageZoom.ForPage(prefs, Site));
        Assert.Equal(1.4, legacy.Zoom);
        Assert.False(PageZoom.Remember(prefs, new Uri("file:///W:/example.html"), 2, false, false));
        Assert.False(PageZoom.Remember(prefs, new Uri("about:blank"), 2, false, false));
        Assert.Single(prefs.PageZoomByHost);
    }

    [Fact]
    public void PdfZoomDoesNotAlterThePagesOnItsSite()
    {
        var prefs = new Preferences { DefaultZoom = 1.2 };
        PageZoom.Remember(prefs, Site, .8, false, false);
        Assert.Equal(1, PageZoom.ForPage(prefs, Site, pdf: true));
        Assert.False(PageZoom.Remember(prefs, Site, 4, false, true));
        Assert.Equal(.8, PageZoom.ForPage(prefs, Site));
        Assert.True(PageZoom.IsPdf(Site, "Application/PDF; charset=binary"));
        var file = new Uri("https://news.example.test/download.PDF?version=2");
        Assert.True(PageZoom.IsPdf(file, null));
        Assert.False(PageZoom.IsPdf(file, "text/html"));
    }

    [Fact]
    public void PageAndPdfLimitsMatchTheRelease()
    {
        Assert.Equal(.4, PageZoom.Limit(.1));
        Assert.Equal(3, PageZoom.Limit(4));
        Assert.Equal(.2, PageZoom.Limit(.1, true));
        Assert.Equal(6, PageZoom.Limit(7, true));
        Assert.Equal(1, PageZoom.Limit(double.NaN));
    }

    [Fact]
    public void SettingHasEveryFivePercentStopFromFiftyToThreeHundred()
    {
        var value = .5;
        Assert.Equal(.5, PageZoom.StepDefault(value, -1));
        for (var n = 55; n <= 300; n += 5)
        {
            value = PageZoom.StepDefault(value, 1);
            Assert.Equal(n / 100.0, value);
        }
        Assert.Equal(3, PageZoom.StepDefault(value, 1));
        for (var n = 295; n >= 50; n -= 5)
        {
            value = PageZoom.StepDefault(value, -1);
            Assert.Equal(n / 100.0, value);
        }
        Assert.Equal(1, PageZoom.StepDefault(value, 0));
        Assert.Equal(1.25, PageZoom.StepDefault(1.23, 1));
        Assert.Equal(1.20, PageZoom.StepDefault(1.23, -1));
        Assert.Equal("Actual Size", PageZoom.ActualSizeTitle(new()));
        Assert.Equal("Actual Size (125%)", PageZoom.ActualSizeTitle(new() { DefaultZoom = 1.25 }));
        Assert.Equal("113%", PageZoom.Percent(1.125));
    }

    [Fact]
    public void SavedWindowsConfigurationAndInternationalHostsRoundTrip()
    {
        var prefs = JsonSerializer.Deserialize<Preferences>("""{"DefaultZoom":1.23}""")!;
        Assert.Equal(1.23, PageZoom.Default(prefs));
        var address = new Uri("https://bücher.example/a");
        PageZoom.Remember(prefs, address, 1.75, false, false);
        var stored = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(prefs))!;
        Assert.Equal(1.75, PageZoom.ForPage(stored, new Uri("https://xn--bcher-kva.example/b")));
        Assert.Equal(1.23, PageZoom.ForPage(stored, Site));
        Assert.Equal(.25, PageZoom.Default(new() { DefaultZoom = .25 }));
        Assert.Equal(5, PageZoom.Default(new() { DefaultZoom = 5 }));
    }

    [Fact]
    public void OldSessionZoomMigratesOnceBeforeTheTabMovesAndStaysInItsProfile()
    {
        var prefs = new Preferences();
        var home = new Library();
        var work = new Library();
        var session = JsonSerializer.Deserialize<WindowSession>("""
            {"Spaces":[{"Profile":"Default","Tabs":[{"Url":"https://news.example.test/a","Zoom":1.5}]},
            {"Profile":"Work","Tabs":[{"Url":"https://news.example.test/b","Zoom":0.8}]}]}
            """)!;
        Library LibraryFor(string profile) => profile == "Default" ? home : work;
        PageZoom.Migrate(session, prefs, LibraryFor);
        Assert.Equal(1.5, PageZoom.ForPage(prefs, Site, home.Site(Site)));
        Assert.Equal(.8, PageZoom.ForPage(prefs, Site, work.Site(Site)));
        Assert.Empty(prefs.PageZoomByHost);
        var tab = session.Spaces[0].Tabs[0];
        Assert.Null(tab.LegacyZoom);
        tab.Url = "https://other.example.test/";
        tab.Zoom = 1.5;
        Assert.DoesNotContain("\"Zoom\"", JsonSerializer.Serialize(tab));
        PageZoom.Migrate(session, prefs, LibraryFor);
        Assert.False(home.Sites.ContainsKey("other.example.test"));
        Assert.True(PageZoom.Remember(prefs, Site, 1, false, false, home.Site(Site)));
        Assert.Null(home.Site(Site).Zoom);
        Assert.Equal(.8, work.Site(Site).Zoom);
    }

    [Fact]
    public void ANewerResetOrHostChoiceWinsOverOldSleepingTabs()
    {
        var prefs = new Preferences();
        var library = new Library();
        var session = new WindowSession
        {
            Spaces =
            [
                new Workspace { Tabs = [new Tab { Url = Site.AbsoluteUri, LegacyZoom = 1.75, LastUsed = DateTimeOffset.UnixEpoch }] },
                new Workspace { Tabs = [new Tab { Url = Site.AbsoluteUri, LegacyZoom = 1 }] }
            ]
        };
        PageZoom.Migrate(session, prefs, _ => library);
        Assert.Empty(library.Sites);
        PageZoom.Remember(prefs, Site, 1.25, false, false);
        session.Spaces[0].Tabs[0].LegacyZoom = 1.75;
        PageZoom.Migrate(session, prefs, _ => library);
        Assert.Empty(library.Sites);
        Assert.Equal(1.25, PageZoom.ForPage(prefs, Site));
    }

    [Fact]
    public void PrivateAndPdfLegacyValuesNeverEnterTheLibrary()
    {
        var session = new WindowSession
        {
            Spaces = [new Workspace
            {
                Tabs = [new Tab { Url = Site.AbsoluteUri, LegacyZoom = 2, Private = true },
                    new Tab { Url = Site.AbsoluteUri + ".pdf", LegacyZoom = 4 }]
            }]
        };
        PageZoom.Migrate(session, new(), _ => throw new InvalidOperationException("Unexpected legacy profile access."));
        Assert.All(session.Spaces[0].Tabs, tab => Assert.Null(tab.LegacyZoom));
    }
}
