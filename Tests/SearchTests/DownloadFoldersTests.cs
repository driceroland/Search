using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class DownloadFoldersTests
{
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
        var space = Guid.NewGuid();
        var home = Path.GetTempPath();
        var parent = Path.GetDirectoryName(Path.TrimEndingDirectorySeparator(home))!;
        choices.Remember(space, false, true, Path.Combine(home, "report.pdf"));
        Assert.Equal(Path.GetDirectoryName(Path.Combine(home, "report.pdf")), choices.Initial(space, false, true, parent));
        choices.Remember(space, true, true, Path.Combine(parent, "private.pdf"));
        Assert.Equal(parent, choices.Initial(space, true, true, parent));
        Assert.Equal(parent, choices.Initial(Guid.NewGuid(), false, true, parent));
        Assert.Equal(parent, choices.Initial(space, false, false, parent));
        choices.Clear();
        Assert.Equal(parent, choices.Initial(space, false, true, parent));
    }
}
