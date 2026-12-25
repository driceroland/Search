using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SettingsTransferTests
{
    [Fact]
    public void ReadsMacSearchV1SettingsAndKeepsUnspecifiedOptions()
    {
        var settings = SettingsTransfer.Read("""
            {"format":"search-settings","version":1,"look":"dark","sidebar":false,
             "sidebarPosition":"right","roomyTabs":true,"showsBookmarksBar":true,
             "newTabPosition":"top","newTabAfterCurrent":false,"sendsPrivacySignal":true,
             "customFilters":"||example.test", "filterSubscriptions":["https://example.test/filters.txt"]}
            """u8);
        var preferences = new Preferences { DownloadFolder = @"W:\Downloads" };
        settings.Apply(preferences);
        Assert.Equal(Look.Dark, preferences.Look);
        Assert.Equal(TabLayout.AcrossTop, preferences.Layout);
        Assert.True(preferences.SidebarOnRight);
        Assert.True(preferences.RoomyTabs);
        Assert.True(preferences.ShowBookmarksBar);
        Assert.Equal(NewTabPlacement.Top, preferences.NewTabPosition);
        Assert.True(preferences.GlobalPrivacyControl);
        Assert.True(preferences.Shield);
        Assert.Equal(@"W:\Downloads", preferences.DownloadFolder);
    }

    [Fact]
    public void ExportRoundTripsSupportedChoicesAndOmitsLocalPaths()
    {
        var source = new Preferences
        {
            Look = Look.Light, Layout = TabLayout.AcrossTop, HideSidebarUntilHover = true,
            NewTabPosition = NewTabPlacement.End, SleepTabs = false, DownloadFolder = @"W:\PrivateDownloads",
            Shield = false, StripTracking = false, GlobalPrivacyControl = true
        };
        var export = SettingsTransfer.Capture(source).Encode();
        Assert.DoesNotContain("PrivateDownloads", System.Text.Encoding.UTF8.GetString(export));
        var target = new Preferences();
        SettingsTransfer.Read(export).Apply(target);
        Assert.Equal(source.Look, target.Look);
        Assert.Equal(source.Layout, target.Layout);
        Assert.Equal(source.HideSidebarUntilHover, target.HideSidebarUntilHover);
        Assert.Equal(source.NewTabPosition, target.NewTabPosition);
        Assert.Equal(source.SleepTabs, target.SleepTabs);
        Assert.Equal(source.Shield, target.Shield);
        Assert.Equal(source.StripTracking, target.StripTracking);
        Assert.Equal(source.GlobalPrivacyControl, target.GlobalPrivacyControl);
    }

    [Fact]
    public void IdentifiesProtectionsThatAnImportWouldDisable()
    {
        var settings = SettingsTransfer.Read("""
            {"format":"search-settings","version":1,"blocksAdsAndTrackers":false,
             "removesClickIDs":false,"sendsPrivacySignal":false}
            """u8);
        Assert.Equal(new[] { "Block ads and trackers", "Remove tracking parameters", "Send Global Privacy Control" },
            settings.ProtectionsTurnedOff(new Preferences { GlobalPrivacyControl = true }));
    }

    [Theory]
    [InlineData("{}")]
    [InlineData("""{"format":"search-settings","version":2}""")]
    [InlineData("""{"format":"search-spaces","version":1}""")]
    public void RejectsUnknownHeaders(string json) =>
        Assert.Throws<InvalidDataException>(() => SettingsTransfer.Read(System.Text.Encoding.UTF8.GetBytes(json)));
}
