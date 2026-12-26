using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class DevModeTests
{
    [Theory]
    [InlineData("localhost")]
    [InlineData("LOCALHOST.")]
    [InlineData("127.0.0.1")]
    [InlineData("127.255.1.2")]
    [InlineData("::1")]
    [InlineData("[::1]")]
    [InlineData("app.localhost")]
    [InlineData("shop.test")]
    [InlineData("0.0.0.0")]
    public void RecognizesLocalDevelopmentHosts(string host) => Assert.True(DevMode.IsLocal(host));

    [Theory]
    [InlineData("site.example")]
    [InlineData("localhost.example")]
    [InlineData("shop.test.example")]
    [InlineData("127.0.0.1.example")]
    [InlineData("127.0.0")]
    [InlineData("127.0.0.256")]
    [InlineData("127.0.0.1\0")]
    [InlineData("10.0.0.1")]
    [InlineData("128.0.0.1")]
    [InlineData("test")]
    public void OtherHostsAreNotLocal(string host) => Assert.False(DevMode.IsLocal(host));

    [Fact]
    public void DefaultsToLocalHttpPagesAndRespectsTheSetting()
    {
        Assert.True(Preferences.FreshInstall().DeveloperLocal);
        var prefs = JsonSerializer.Deserialize<Preferences>("{}")!;
        Assert.True(prefs.DeveloperLocal);
        var mode = new DevMode(() => prefs);
        Assert.True(mode.IsOn(new("http://localhost:3000/"), false));
        Assert.True(mode.IsOn(new("http://[::1]:8080/a?b=c"), false));
        Assert.True(mode.IsOn(new("https://app.test/"), true));
        Assert.False(mode.IsOn(new("https://site.example/"), false));
        Assert.False(mode.IsOn(new("ftp://localhost/"), false));
        Assert.False(mode.IsOn(new("file:///site.html"), false));
        Assert.False(mode.IsOn(new("localhost", UriKind.Relative), false));
        Assert.False(mode.IsOn(null, false));

        prefs.DeveloperLocal = false;
        Assert.False(mode.IsOn(new("http://localhost:3000/"), false));
        Assert.False(JsonSerializer.SerializeToElement(prefs).GetProperty(DevMode.LocalKey).GetBoolean());
    }

    [Fact]
    public void RemembersHostChoicesAcrossUrlsAndRemovesDefaults()
    {
        var prefs = new Preferences();
        var mode = new DevMode(() => prefs);
        var staging = new Uri("https://staging.example/x");
        var local = new Uri("http://localhost:5173/");
        mode.Set(true, staging, false);
        mode.Set(false, local, false);
        mode.Set(true, new("ftp://localhost/"), false);
        Assert.False(mode.IsOn(new("http://example/"), false));

        var saved = JsonSerializer.SerializeToElement(prefs);
        var choices = saved.GetProperty(DevMode.SitesKey);
        Assert.True(choices.GetProperty("staging.example").GetBoolean());
        Assert.False(choices.GetProperty("localhost").GetBoolean());
        prefs = saved.Deserialize<Preferences>()!;
        Assert.True(mode.IsOn(new("http://STAGING.EXAMPLE:8080/other"), false));
        Assert.False(mode.IsOn(new("https://LOCALHOST:3535/other"), false));
        Assert.True(mode.IsOn(new("http://another.localhost/"), false));

        mode.Set(true, local, false);
        mode.Set(false, staging, false);
        Assert.False(JsonSerializer.SerializeToElement(prefs).TryGetProperty(DevMode.SitesKey, out _));
    }

    [Fact]
    public void PrivateChoicesOverrideButDoNotChangeSavedChoices()
    {
        var prefs = new Preferences();
        var mode = new DevMode(() => prefs);
        var page = new Uri("https://site.example/");
        mode.Set(true, page, false);
        Assert.True(mode.IsOn(page, true));
        mode.Set(false, page, true);
        Assert.False(mode.IsOn(new("http://site.example:8080/another"), true));
        Assert.True(mode.IsOn(page, false));
        Assert.True(new DevMode(() => prefs).IsOn(page, true));

        var local = new Uri("http://localhost/");
        mode.Set(false, local, true);
        Assert.True(mode.IsOn(local, false));
        Assert.Single(prefs.DeveloperSites!);
    }

    [Fact]
    public void CacheChoiceAppliesToReloadsOfItsHostForTheProcess()
    {
        var prefs = new Preferences();
        var mode = new DevMode(() => prefs);
        var page = new Uri("http://localhost:3000/a");
        Assert.False(mode.SkipsCache(page));
        mode.SetSkipsCache(true, page);
        Assert.True(mode.SkipsCache(new("https://localhost:3001/b")));
        Assert.False(mode.SkipsCache(new("http://app.localhost/")));
        Assert.False(new DevMode(() => prefs).SkipsCache(page));
        mode.SetSkipsCache(false, page);
        Assert.False(mode.SkipsCache(page));
    }

    [Theory]
    [InlineData("https://site.example@real.example/login?next=/#x", "https://", "real.example", "/login?next=/#x")]
    [InlineData("https://user:pw@real.example:8443/a", "https://", "real.example:8443", "/a")]
    [InlineData("http://[::1]:8080/a", "http://", "[::1]:8080", "/a")]
    [InlineData("https://bücher.example/a", "https://", "xn--bcher-kva.example", "/a")]
    public void BarAddressShowsTheActualAuthorityWithoutCredentials(string url, string scheme, string authority, string rest) =>
        Assert.Equal((scheme, authority, rest), DevMode.BarAddress(new(url)));
}
