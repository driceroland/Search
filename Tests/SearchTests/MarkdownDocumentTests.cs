using System.Text;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class MarkdownDocumentTests : IDisposable
{
    private readonly DirectoryInfo folder = Directory.CreateTempSubdirectory("search-md-save-");

    private string CreateNote(string contents = "base")
    {
        var path = Path.Combine(folder.FullName, "notes #1.md");
        File.WriteAllText(path, contents, new UTF8Encoding(false));
        return path;
    }

    private static void EqualBytes(string expected, string path) =>
        Assert.Equal(Encoding.UTF8.GetBytes(expected), File.ReadAllBytes(path));

    [Theory]
    [InlineData("")]
    [InlineData("\uFEFF")]
    [InlineData("\uFEFF\uFEFFtitle")]
    [InlineData("\uFEFFe\u0301\r\none\rtwo\n🇳🇿")]
    public void MixedEndingsBomAndUnicodeSurviveAnEdit(string original)
    {
        var path = CreateNote(original);
        var file = LocalText.Read(path);
        file.Save(file.Text + "!");
        EqualBytes(original + "!", path);
    }

    [Theory]
    [InlineData("a\r\nb\r\n", "a\r\nb\r\n\r\nc")]
    [InlineData("a\rb\r", "a\rb\r\rc")]
    [InlineData("a\nb\n", "a\nb\n\nc")]
    [InlineData("a\r\nb\r", "a\r\nb\r\nc")]
    public void EditorReturnUsesTheFilesExistingConvention(string original, string expected)
    {
        var path = CreateNote(original);
        var file = LocalText.Read(path);
        file.Save(file.Text + "\nc");
        EqualBytes(expected, path);
    }

    [Fact]
    public void PastedWindowsLineBreaksStaySingleInACrFile()
    {
        var path = CreateNote("\uFEFFone\r");
        var file = LocalText.Read(path);
        file.Save(file.Text + "\ntwo\r\nthree");
        EqualBytes("\uFEFFone\r\rtwo\rthree", path);
    }

    [Fact]
    public void SavedBaselineSurvivesTypingUndoAndCleanCopies()
    {
        var path = CreateNote("\uFEFFa\r\n");
        var file = LocalText.Read(path);
        file.Save("a\r\nb\n");
        file.Save("a\r\nb\n");
        file.Save(file.Text + "e\n");
        var copy = Path.Combine(folder.FullName, "copy.md");
        file.SaveAs(copy, file.Text);
        var next = LocalText.Read(copy);
        var clean = Path.Combine(folder.FullName, "clean.md");
        next.SaveAs(clean, next.Text);
        foreach (var item in new[] { path, copy, clean }) EqualBytes("\uFEFFa\r\nb\r\ne\r\n", item);
    }

    [Fact]
    public void SavingWithoutChangesLeavesOriginalFileUntouched()
    {
        var path = CreateNote();
        var timestamp = DateTime.UtcNow.AddDays(-1);
        File.SetLastWriteTimeUtc(path, timestamp);
        var before = File.GetLastWriteTimeUtc(path);
        var file = LocalText.Read(path);
        file.Save(file.Text);
        Assert.Equal(before, File.GetLastWriteTimeUtc(path));
    }

    [Fact]
    public async Task OffMainOpenKeepsOriginalRevisionForConflictDetection()
    {
        var path = CreateNote();
        var first = await Task.Run(() => LocalText.Read(path));
        var second = LocalText.Read(path);
        first.Save("one!");
        Assert.Throws<IOException>(() => second.Save("two!"));
        EqualBytes("one!", path);
        var date = File.GetLastWriteTimeUtc(path);
        File.WriteAllText(path, "ext!");
        File.SetLastWriteTimeUtc(path, date);
        Assert.Throws<IOException>(() => first.Save("more"));
        EqualBytes("ext!", path);
    }

    [Fact]
    public void SameBytesAtReplacedPathAreADifferentFile()
    {
        if (!OperatingSystem.IsWindows()) return;
        var path = CreateNote();
        var file = LocalText.Read(path);
        var replacement = Path.Combine(folder.FullName, "replacement.md");
        File.WriteAllText(replacement, "base");
        File.Replace(replacement, path, null);
        Assert.Throws<IOException>(() => file.SaveAs(path, "draft"));
        EqualBytes("base", path);
        var copy = Path.Combine(folder.FullName, "copy.md");
        file.SaveAs(copy, "draft");
        file.Save("draft again");
        EqualBytes("draft again", copy);
        EqualBytes("base", path);
    }

    [Fact]
    public void DeletedSourceCanBeRescuedWithSaveAs()
    {
        var path = CreateNote();
        var file = LocalText.Read(path);
        File.Delete(path);
        Assert.Throws<InvalidDataException>(() => file.Save("my draft"));
        Assert.Equal("base", file.Text);
        var copy = Path.Combine(folder.FullName, "rescued.md");
        file.SaveAs(copy, "my draft");
        Assert.Equal(copy, file.Path);
        EqualBytes("my draft", copy);
        Assert.False(File.Exists(path));
    }

    [Fact]
    public void FailedSaveAsDoesNotRetargetSubsequentSaves()
    {
        var path = CreateNote("\uFEFFsource\r\n");
        var file = LocalText.Read(path);
        var edited = file.Text + "draft";
        Assert.Throws<IOException>(() => file.SaveAs(Path.Combine(folder.FullName, "missing", "draft.md"), edited));
        Assert.Equal(path, file.Path);
        var destination = Path.Combine(folder.FullName, "copy.md");
        File.WriteAllText(destination, "replace me");
        file.SaveAs(destination, edited);
        Assert.Equal(destination, file.Path);
        file.Save(edited + "!");
        EqualBytes("\uFEFFsource\r\n", path);
        EqualBytes("\uFEFFsource\r\ndraft!", destination);
    }

    [Fact]
    public void AtomicSavePreservesTheOldOpenDescriptor()
    {
        var path = CreateNote();
        var file = LocalText.Read(path);
        using var old = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        file.Save("base!");
        using var reader = new StreamReader(old);
        Assert.Equal("base", reader.ReadToEnd());
        file.Save("base!?");
        EqualBytes("base!?", path);
    }

    [Fact]
    public void ActiveWriterBlocksSaveAndSaveAs()
    {
        var path = CreateNote();
        var file = LocalText.Read(path);
        var copy = Path.Combine(folder.FullName, "copy.md");
        File.WriteAllText(copy, "another draft");
        using (var pending = File.Open(path, FileMode.Open, FileAccess.Write, FileShare.None))
            Assert.Throws<IOException>(() => file.Save("draft"));
        using (var pending = File.Open(copy, FileMode.Open, FileAccess.Write, FileShare.None))
            Assert.Throws<IOException>(() => file.SaveAs(copy, "draft"));
        Assert.Equal(path, file.Path);
        EqualBytes("base", path);
        EqualBytes("another draft", copy);
    }

    [Fact]
    public void OversizeOrNulDraftDoesNotModifyFile()
    {
        var path = CreateNote();
        var file = LocalText.Read(path);
        foreach (var invalid in new[] { "x\0y", new string('x', LocalText.Limit + 1) })
        {
            Assert.Throws<InvalidDataException>(() => file.Save(invalid));
            Assert.Equal("base", file.Text);
            EqualBytes("base", path);
        }
    }

    public void Dispose()
    {
        foreach (var file in folder.EnumerateFiles()) file.Delete();
        folder.Delete();
    }
}
