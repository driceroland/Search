using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SettingsTransferTests
{
    [Fact]
    public void SettingsFileRoundTripIncludesExactlyTheReleaseKeysInOrder()
    {
        var source = new Preferences
        {
            Look = Look.Dark, Layout = TabLayout.AcrossTop, SidebarOnRight = true, HideSidebarUntilHover = true,
            RoomyTabs = true, ShowGroupColourBelowTabs = true, CompactTabStrip = true, NavigationOnLeft = true,
            ShowBookmarksBar = true, NewTabPosition = NewTabPlacement.Top, NewTabAfterCurrent = true,
            GroupControlLinks = true, SleepTabs = false, Shield = false, StripTracking = false,
            GlobalPrivacyControl = true, UsesCustomFilters = true, CustomFilters = "exemple.fr##.publicité",
            FilterSubscriptions = ["https://example.com/filter.txt"]
        };
        var data = SettingsTransfer.Capture(source).Encode();
        using var doc = System.Text.Json.JsonDocument.Parse(data);
        Assert.Equal([
            "blocksAdsAndTrackers", "compactTabStrip", "customFilters", "filterSubscriptions", "format",
            "groupsCommandLinks", "look", "navigationOnLeft", "newTabAfterCurrent", "newTabPosition",
            "removesClickIDs", "roomyTabs", "sendsPrivacySignal", "showsBookmarksBar", "showsGroupColourBelowTabs",
            "sidebar", "sidebarHides", "sidebarPosition", "sleepsTabs", "usesCustomFilters", "version"
        ], doc.RootElement.EnumerateObject().Select(property => property.Name));
        var target = new Preferences();
        SettingsTransfer.Read(data).Apply(target, addSubscriptions: true);
        Assert.Equal(data, SettingsTransfer.Capture(target).Encode());
    }

    [Fact]
    public void PartialFilesWriteValidHeadersAndLeaveEveryUnspecifiedPreferenceUntouched()
    {
        var target = new Preferences
        {
            NewTabPosition = NewTabPlacement.End, Look = Look.Light, Layout = TabLayout.AcrossTop,
            SidebarOnRight = true, ShowBookmarksBar = true, GroupControlLinks = true, UsesCustomFilters = true,
            CustomFilters = "example.net##.banner", FilterSubscriptions = ["https://lists.example/current"]
        };
        var before = SettingsTransfer.Capture(target).Encode();
        var empty = SettingsTransfer.Read(new SettingsTransfer().Encode());
        Assert.Equal("search-settings", empty.Format);
        Assert.Equal(1, empty.Version);
        empty.Apply(target, addSubscriptions: true);
        var future = SettingsTransfer.Read("""
            {"format":"search-settings","version":1,"look":"new","sidebarPosition":"floating",
             "newTabPosition":"start","sidebar":null,"customFilters":null,"showsBookmarksBar":null}
            """u8);
        future.Apply(target, addSubscriptions: true);
        Assert.Equal(before, SettingsTransfer.Capture(target).Encode());
        var partial = new SettingsTransfer { NewTabPosition = "next", UsesCustomFilters = false, CustomFilters = "" };
        SettingsTransfer.Read(partial.Encode()).Apply(target);
        Assert.Equal(NewTabPlacement.BesideCurrent, target.NewTabPosition);
        Assert.False(target.UsesCustomFilters);
        Assert.Equal("", target.CustomFilters);
        Assert.Equal("https://lists.example/current", Assert.Single(target.FilterSubscriptions));
        Assert.True(target.SidebarOnRight);
    }

    [Fact]
    public void LargeUnicodeRuleListsUseTheUtf8ByteLimit()
    {
        var fits = new SettingsTransfer { CustomFilters = new string('é', 300000) };
        var bytes = fits.Encode();
        Assert.InRange(bytes.Length, 600000, 601000);
        Assert.Equal(fits.CustomFilters, SettingsTransfer.Read(bytes).CustomFilters);
        Assert.Throws<InvalidDataException>(() => new SettingsTransfer { CustomFilters = new string('é', 524288) }.Encode());
    }

    [Fact]
    public void TransferPreservesSeparateTabAndToolbarChoicesAndUsesOptInSubscriptions()
    {
        var source = new Preferences
        {
            NewTabPosition = NewTabPlacement.End, NewTabAfterCurrent = true, CompactTabStrip = true,
            ShowGroupColourBelowTabs = true, NavigationOnLeft = true, GroupControlLinks = true,
            UsesCustomFilters = true, CustomFilters = "example.com##.ad",
            FilterSubscriptions = ["https://example.com/filter.txt"]
        };
        var data = SettingsTransfer.Capture(source).Encode();
        using var doc = System.Text.Json.JsonDocument.Parse(data);
        Assert.True(doc.RootElement.GetProperty("groupsCommandLinks").GetBoolean());
        Assert.True(doc.RootElement.GetProperty("showsGroupColourBelowTabs").GetBoolean());
        Assert.Equal(21, doc.RootElement.EnumerateObject().Count());
        var transfer = SettingsTransfer.Read(data);
        var restored = new Preferences();
        transfer.Apply(restored);
        Assert.Empty(restored.FilterSubscriptions);
        Assert.True(restored.NewTabAfterCurrent && restored.CompactTabStrip && restored.GroupControlLinks);
        Assert.True(restored.ShowGroupColourBelowTabs && restored.NavigationOnLeft && restored.UsesCustomFilters);
        Assert.Equal(NewTabPlacement.End, restored.NewTabPosition);
        Assert.Equal("example.com##.ad", restored.CustomFilters);
        transfer.Apply(restored, addSubscriptions: true);
        transfer.Apply(restored, addSubscriptions: true);
        Assert.Equal(source.FilterSubscriptions, restored.FilterSubscriptions);
        var disable = SettingsTransfer.Read("""{"format":"search-settings","version":1,"usesCustomFilters":false}"""u8);
        Assert.Equal("your custom filters", Assert.Single(disable.ProtectionsTurnedOff(restored)));
    }

    [Fact]
    public void FilterSubscriptionsAreValidatedBeforeImport()
    {
        var transfer = new SettingsTransfer { FilterSubscriptions = [
            "https://lists.example:443/current.txt", "https://LISTS.example/new.txt#fragment",
            "https://lists.example/new.txt", "https://user:secret@lists.example/private.txt", "http://lists.example/plain"] };
        Assert.Equal(["https://lists.example/new.txt"], transfer.NewSubscriptions(new()
            { FilterSubscriptions = ["https://lists.example/current.txt"] }));
    }

    [Fact]
    public void FilesAreBoundedAtomicAndExcludeUnrelatedPreferences()
    {
        var file = Path.Combine(Path.GetTempPath(), $"transfer-{Guid.NewGuid():N}.JSON");
        try
        {
            var source = new Preferences { Look = Look.Dark };
            SettingsTransfer.Capture(source).WriteFile(file);
            source.CustomFilters = new string('x', SettingsTransfer.Limit);
            Assert.Throws<InvalidDataException>(() => SettingsTransfer.Capture(source).WriteFile(file));
            Assert.Equal("dark", SettingsTransfer.ReadFile(file).Look);
            File.WriteAllText(file, """{"format":"search-settings","version":1,"bench":true,"downloads.ask":false,"look":"dark"}""");
            var exported = System.Text.Encoding.UTF8.GetString(SettingsTransfer.ReadFile(file).Encode());
            Assert.DoesNotContain("bench", exported);
            Assert.DoesNotContain("downloads.ask", exported);
            File.WriteAllBytes(file, new byte[SettingsTransfer.Limit + 1]);
            Assert.Throws<InvalidDataException>(() => SettingsTransfer.ReadFile(file));
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void FilesMustBeRegularJsonDocuments()
    {
        var directory = Directory.CreateTempSubdirectory("Search-Transfer-");
        var link = Path.Combine(directory.FullName, "alias.json");
        try
        {
            var source = Path.Combine(directory.FullName, "other.txt");
            File.WriteAllBytes(source, SettingsTransfer.Capture(new()).Encode());
            Assert.Throws<InvalidDataException>(() => SettingsTransfer.ReadFile(source));
            Directory.CreateDirectory(Path.Combine(directory.FullName, "folder.json"));
            Assert.Throws<InvalidDataException>(() => SettingsTransfer.ReadFile(Path.Combine(directory.FullName, "folder.json")));
            try { File.CreateSymbolicLink(link, source); }
            catch (UnauthorizedAccessException) when (OperatingSystem.IsWindows()) { return; }
            catch (IOException error) when (OperatingSystem.IsWindows() && (error.HResult & 0xffff) == 1314) { return; }
            Assert.Throws<InvalidDataException>(() => SettingsTransfer.ReadFile(link));
        }
        finally { directory.Delete(recursive: true); }
    }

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
    [InlineData("""{"format":"search-settings"}""")]
    [InlineData("""{"version":1}""")]
    [InlineData("""{"format":"search-settings","version":1,"filterSubscriptions":[null]}""")]
    [InlineData("""{"format":"search-settings","version":2}""")]
    [InlineData("""{"format":"search-spaces","version":1}""")]
    public void RejectsUnknownHeaders(string json) =>
        Assert.Throws<InvalidDataException>(() => SettingsTransfer.Read(System.Text.Encoding.UTF8.GetBytes(json)));
}

public sealed class SettingsTransferTurnsOffTests
{
    [Fact]
    public void ProtectionsTheFileTurnsOffAreNamedWithoutMutatingPreferences()
    {
        var prefs = new Preferences { Shield = true, StripTracking = false, GlobalPrivacyControl = true, UsesCustomFilters = true };
        var before = SettingsTransfer.Capture(prefs).Encode();
        var file = new SettingsTransfer
        {
            BlocksAdsAndTrackers = false, RemovesClickIDs = false, SendsPrivacySignal = false, UsesCustomFilters = false
        };
        Assert.Equal(["Block ads and trackers", "Send Global Privacy Control", "your custom filters"],
            file.ProtectionsTurnedOff(prefs));
        Assert.Empty(new SettingsTransfer().ProtectionsTurnedOff(prefs));
        Assert.Empty(new SettingsTransfer { BlocksAdsAndTrackers = true, SendsPrivacySignal = true }
            .ProtectionsTurnedOff(prefs));
        Assert.Equal(before, SettingsTransfer.Capture(prefs).Encode());
    }
}
