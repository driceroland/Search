using System.Text;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class LocalMarkdownPreviewTests
{
    [Theory]
    [InlineData("file:///W:/test/note.md", true)]
    [InlineData("file:///W:/test/note.MARKDOWN?x=1", true)]
    [InlineData("https://example.test/markdown-file", false)]
    [InlineData("https://example.test/note.md?source=docs", true)]
    public void IdentifiesTheFileExtension(string url, bool expected) =>
        Assert.Equal(expected, MarkdownDocument.IsMarkdown(new Uri(url)));

    [Fact]
    public void RendersCommonMarkdownAndKeepsThePreviewInert()
    {
        const string input = """
            # Note

            A **bold** word and [another note](next.md).

            [Unsupported](javascript:alert%281%29)

            <script>window.injected = true</script>
            """;
        var rendered = MarkdownDocument.Render(input, new Uri("file:///W:/test/note.md"), true);
        Assert.Contains("<h1", rendered);
        Assert.Contains("<strong>bold</strong>", rendered);
        Assert.Contains("href=\"file:///W:/test/next.md\"", rendered);
        Assert.Contains("color-scheme:dark", rendered);
        Assert.Contains("default-src 'none'", rendered);
        Assert.DoesNotContain("href=\"javascript:", rendered);
        Assert.DoesNotContain("<script>", rendered);
    }

    [Fact]
    public void SavingKeepsUtf8BomAndLineEnds()
    {
        var path = CreateNote();
        try
        {
            var source = LocalText.Read(path);
            Assert.Equal("# Note\n\nBody\n", source.Text);
            source.Save("# Edited\n\nÉdité\n");
            var bytes = File.ReadAllBytes(path);
            Assert.True(bytes.AsSpan().StartsWith(Encoding.UTF8.Preamble));
            Assert.Equal("# Edited\r\n\r\nÉdité\r\n", File.ReadAllText(path));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void SavingChecksWhetherAnotherEditorChangedTheFile()
    {
        var path = CreateNote();
        try
        {
            var source = LocalText.Read(path);
            File.WriteAllText(path, "Another editor");
            Assert.Throws<IOException>(() => source.Save("Superseded draft"));
            Assert.Equal("Another editor", File.ReadAllText(path));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void RejectsBinaryText()
    {
        var path = CreateNote();
        try
        {
            File.WriteAllBytes(path, [0x00, 0x55, 0x18]);
            Assert.Throws<InvalidDataException>(() => LocalText.Read(path));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void ReadsARegularUtf8FileWithoutDependingOnItsExtension()
    {
        var path = Path.Combine(Path.GetTempPath(), "search-text-" + Guid.NewGuid().ToString("N") + ".config");
        try
        {
            File.WriteAllText(path, "Localized text é");
            Assert.Equal("Localized text é", LocalText.Read(path).Text);
            File.WriteAllBytes(path, [0xc3, 0x28]);
            Assert.Throws<InvalidDataException>(() => LocalText.Read(path));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void RefusesFilesPastTheReleasedFiveMebibyteLimit()
    {
        var path = CreateNote();
        try
        {
            using (var stream = File.OpenWrite(path)) stream.SetLength(LocalText.Limit + 1);
            Assert.Equal(5 * 1024 * 1024, LocalText.Limit);
            Assert.Throws<InvalidDataException>(() => LocalText.Read(path));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void RefusesDirectories() =>
        Assert.Throws<InvalidDataException>(() => LocalText.Read(Path.GetTempPath()));

    private static string CreateNote()
    {
        var path = Path.Combine(Path.GetTempPath(), "search-markdown-" + Guid.NewGuid().ToString("N") + ".md");
        File.WriteAllText(path, "# Note\r\n\r\nBody\r\n", new UTF8Encoding(true));
        return path;
    }
}
