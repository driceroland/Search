using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class KeepAwakeTests
{
    [Fact]
    public void NormalChoicesMatchAnExactHostAcrossSchemesAndPorts()
    {
        var settings = new Preferences { KeepsSitesAwake = false };
        var page = new Tab { Url = "https://EXAMPLE.com:8443/path" };
        settings.KeepAwake(page, true);
        Assert.False(settings.KeepsAwake(page));
        var restored = JsonSerializer.Deserialize<Preferences>(JsonSerializer.Serialize(settings))!;
        restored.KeepsSitesAwake = true;
        Assert.True(restored.KeepsAwake(new Tab { Url = "http://example.com/other" }));
        Assert.False(restored.KeepsAwake(new Tab { Url = "https://sub.example.com/" }));
        Assert.False(restored.KeepsAwake(new Tab { Url = "file:///example.com" }));
        Assert.False(restored.KeepsAwake(new Tab { Url = "https://example.company/" }));
        restored.KeepAwake(page, false);
        Assert.Empty(restored.AwakeSites);
    }

    [Fact]
    public void PrivateChoicesBelongToOneLiveTabOnly()
    {
        var prefs = new Preferences();
        var page = new Tab { Url = "https://example.com/" };
        var first = new Tab { Private = true, Url = page.Url };
        var another = new Tab { Private = true, Url = page.Url };
        prefs.KeepAwake(page, true);
        Assert.False(prefs.KeepsAwake(first));
        prefs.KeepAwake(first, true);
        Assert.True(prefs.KeepsAwake(first));
        Assert.False(prefs.KeepsAwake(another));
        first.Url = "https://different.example/";
        Assert.False(prefs.KeepsAwake(first));
        prefs.KeepAwake(first, true);
        Assert.Equal("example.com", Assert.Single(prefs.AwakeSites));
        Assert.DoesNotContain("PrivateAwakeSites", JsonSerializer.Serialize(first));
    }

    [Fact]
    public void ACurrentPinIsProtectedUnlessManuallyPutToSleep()
    {
        var settings = new Preferences { SiteNotifications = true };
        var page = new Tab { Url = "https://example.com/", Pinned = true };
        Assert.Equal("on screen", Sleep.Reason(page, settings, true, true, true));
        Assert.Equal("pinned", Sleep.Reason(page, settings, false, true, false));
        Assert.Null(Sleep.Reason(page, settings, false, true, true));
        Assert.Null(Sleep.Reason(page, settings, false, false, false));
        Assert.NotNull(Sleep.Reason(page, settings, false, false, false, mayNotify: true));
        Assert.NotNull(Sleep.Reason(page, settings, false, true, true, mayNotify: true));
        settings.SiteNotifications = false;
        Assert.Null(Sleep.Reason(page, settings, false, false, false, mayNotify: true));
        page.PlayingAudio = true;
        Assert.Equal("playing sound", Sleep.Reason(page, settings, false, false, false));
    }
}
