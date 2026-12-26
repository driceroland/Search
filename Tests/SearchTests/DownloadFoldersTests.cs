using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class DownloadFoldersTests
{
    [Fact]
    public void DestinationRespectsSpaceProfileAndSettingsInOrder()
    {
        var prefs = new Preferences();
        var space = Guid.NewGuid();
        var active = new DownloadScope("Work", space);
        var profile = active with { Space = null };
        Assert.Equal("system", active.Folder(prefs, "system"));
        prefs.DownloadFolder = "settings";
        prefs.ProfileDownloadFolders["Work"] = "work";
        prefs.SpaceDownloadFolders[space] = "project";
        Assert.Equal("project", active.Folder(prefs, "system"));
        Assert.Equal("work", profile.Folder(prefs, "system"));
        Assert.Equal("settings", new DownloadScope("Personal", null).Folder(prefs, "system"));
        Assert.False(active.ReplaceRefused(prefs, "system", "work", "other"));
        Assert.True(active.ReplaceRefused(prefs, "system", "project", "new"));
        Assert.Equal("new", active.Folder(prefs, "system"));
        Assert.Equal("work", profile.Folder(prefs, "system"));
        prefs.SpaceDownloadFolders.Clear();
        Assert.True(active.ReplaceRefused(prefs, "system", "work", "docs"));
        Assert.Equal("docs", profile.Folder(prefs, "system"));
        Assert.Equal("settings", prefs.DownloadFolder);
    }

    [Fact]
    public void ChangingTheDefaultForgetsThePriorSaveDialogChoice()
    {
        var choices = new DownloadFolders();
        var profile = new DownloadScope("Personal", null);
        choices.Remember(profile, false, true, Path.Combine(Path.GetTempPath(), "example.pdf"), "old");
        Assert.Equal("new", choices.Initial(profile, false, true, "new"));
        Assert.Equal("old", choices.Initial(profile, false, true, "old"));
    }

    [Theory]
    [InlineData(@"..\CON.txt", "_CON.txt")]
    [InlineData("folders/photo.png", "photo.png")]
    [InlineData("photo:thumbnails.png", "photo_thumbnails.png")]
    [InlineData("...", "Download")]
    public void UntrustedNamesResolveToAFileName(string supplied, string expected) =>
        Assert.Equal(expected, Loot.FileName(supplied));

    [Fact]
    public void CanWriteCreatesARequestedFolderAndLeavesNoProbe()
    {
        var open = Path.Combine(Path.GetTempPath(), "search-downloads-" + Guid.NewGuid().ToString("N"));
        Assert.True(Loot.CanWriteTo(open));
        try
        {
            Assert.Empty(Directory.GetFiles(open));
            var file = Path.Combine(open, "file");
            File.WriteAllText(file, "test");
            Assert.False(Loot.CanWriteTo(file));
            File.Delete(file);
        }
        finally { Directory.Delete(open); }
    }

    [Fact]
    public void ReservedNamesAndExistingFilesAreSkipped()
    {
        var open = Path.Combine(Path.GetTempPath(), "search-downloads-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(open);
        try
        {
            var existing = Path.Combine(open, "report.pdf");
            File.WriteAllText(existing, "original");
            var reserved = Path.Combine(open, "report (1).pdf");
            Assert.Equal(Path.Combine(open, "report (2).pdf"), Loot.AvailablePath(open, "report.pdf", path => path == reserved));
            Assert.Equal("original", File.ReadAllText(existing));
            File.Delete(existing);
        }
        finally { Directory.Delete(open); }
    }

    [Fact]
    public void FolderChoicesAreEphemeralPerSpaceAndIgnorePrivateSelections()
    {
        var choices = new DownloadFolders();
        var space = new DownloadScope("Default", Guid.NewGuid());
        var home = Path.GetTempPath();
        var parent = Path.GetDirectoryName(Path.TrimEndingDirectorySeparator(home))!;
        choices.Remember(space, false, true, Path.Combine(home, "report.pdf"), parent);
        Assert.Equal(Path.GetDirectoryName(Path.Combine(home, "report.pdf")), choices.Initial(space, false, true, parent));
        choices.Remember(space, true, true, Path.Combine(parent, "private.pdf"), parent);
        Assert.Equal(parent, choices.Initial(space, true, true, parent));
        Assert.Equal(parent, choices.Initial(space with { Space = Guid.NewGuid() }, false, true, parent));
        Assert.Equal(parent, choices.Initial(space with { Profile = "Work" }, false, true, parent));
        Assert.Equal(parent, choices.Initial(space with { Space = null }, false, true, parent));
        Assert.Equal(parent, choices.Initial(space, false, false, parent));
        choices.Clear();
        Assert.Equal(parent, choices.Initial(space, false, true, parent));
    }
}
