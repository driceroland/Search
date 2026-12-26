using System.Text;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class LocalMarkdownPreviewTests
{
    [Theory]
    [InlineData("file:///W:/test/note.md", true)]
    [InlineData("file:///W:/test/note.MARKDOWN?x=1", true)]
    [InlineData("file://server/share/note.md", false)]
    [InlineData("file:///W:/test/note.md.txt", false)]
    [InlineData("https://example.test/markdown-file", false)]
    [InlineData("https://example.test/note.md?source=docs", true)]
    public void IdentifiesTheFileExtension(string url, bool expected) =>
        Assert.Equal(expected, MarkdownDocument.IsMarkdown(new Uri(url)));

    [Theory]
    [InlineData("https://example.test/notes.markdown?rev=2", "text/plain; charset=utf-8", 200, LocalText.Limit, true)]
    [InlineData("https://example.test/export", "text/x-markdown", 200, 512, true)]
    [InlineData("https://example.test/export", "Text/Markdown; charset=UTF-8", 200, -1, true)]
    [InlineData("https://example.test/note.md", "application/octet-stream", 200, 512, false)]
    [InlineData("https://example.test/note.md", "text/html", 200, 512, false)]
    [InlineData("https://example.test/note.md", "text/markdown", 403, 512, false)]
    [InlineData("https://example.test/note.md", "text/markdown", 404, 512, false)]
    [InlineData("https://example.test/note.md", "text/markdown", 200, LocalText.Limit + 1, false)]
    [InlineData("https://example.test/export?name=notes.md", "text/plain", 200, 512, false)]
    [InlineData("file:///W:/test/note.md", "text/markdown", 200, 512, false)]
    public void RemotePreviewRequiresSuccessfulMarkdownResponse(string url, string type, int status, int bytes, bool expected) =>
        Assert.Equal(expected, MarkdownDocument.AcceptsResponse(new Uri(url), type, status, bytes));

    [Fact]
    public void RemotePreviewKeepsHtmlLiteralAndProtectsImageRequests()
    {
        var source = """
            # Café
            [Details](details)

            <script>bad()</script>

            ![chart](chart.png) ![unsafe](http://other.test/x.png) ![local](file:///W:/s.png)
            [secret](https://user:password@example.test/note) [blocked](file:///W:/secret)
            """;
        var html = MarkdownDocument.RenderFragment(source, new Uri("https://example.test/output/note.MD?rev=2"));
        Assert.Contains("<h1 id=\"café\">Café</h1>", html);
        Assert.Contains("href=\"https://example.test/output/details\"", html);
        Assert.Contains("&lt;script&gt;bad()&lt;/script&gt;", html);
        Assert.Contains("src=\"https://example.test/output/chart.png\"", html);
        Assert.Contains("referrerpolicy=\"no-referrer\"", html);
        Assert.DoesNotContain("http://other.test", html);
        Assert.DoesNotContain("file:///", html);
        Assert.DoesNotContain("user:password", html);
    }

    [Fact]
    public void LocalMarkupAnchorsAndFallbacks()
    {
        var source = """
            # Notes
            [Contents](#notes)

            - [x] finished
            - next

            | A | B |
            |---|---|
            | 1 | 2 |

            ```swift
            let a = "<script>"
            ```

            ```mermaid
            flowchart LR
            A --> B
            ```

            <script>alert(1)</script>

            > See llms.txt for the example.

            <Card title="A component">
            Notes inside it.
            </Card>

                indented code
            """;
        var html = MarkdownDocument.Render(source, new Uri("file:///W:/Notes.md"), false);
        foreach (var fragment in new[] { "<h1 id=\"notes\">", "href=\"#notes\"", "type=\"checkbox\" checked disabled",
            "<table>", "<span class=\"keyword\">let</span>", "&lt;script&gt;", "Mermaid diagram source", "A --&gt; B",
            "See llms.txt for the example.", "&lt;Card title=", "Notes inside it.", "<code>indented code</code>" })
            Assert.Contains(fragment, html);
        Assert.DoesNotContain("<script>", html);
        var escaped = MarkdownDocument.RenderFragment("\"\u0301<\u0301", new Uri("file:///W:/Notes.md"));
        Assert.Equal("<p>&quot;\u0301&lt;\u0301</p>", escaped);
    }

    [Fact]
    public void ReadmeKeepsReferenceDefinitionsInsideOuterFence()
    {
        var source = """
            ````markdown
            ```swift
            [manual]: https://example.invalid/example
            ```
            ````

            [manual]: https://example.invalid/actual
            See [manual].
            """;
        var html = MarkdownDocument.Render(source, new Uri("file:///W:/Notes.md"), false);
        Assert.Contains("[manual]: https://example.invalid/example", html);
        Assert.Contains("href=\"https://example.invalid/actual\"", html);
    }

    [Fact]
    public void ExcessiveLinesAndOversizedDraftPauseOnlyThePreview()
    {
        var address = new Uri("file:///W:/Notes.md");
        foreach (var text in new[] { new string('x', LocalText.Limit + 1), string.Concat(Enumerable.Repeat("\r\n", 50_000)) })
        {
            var html = MarkdownDocument.Render(text, address, false);
            Assert.Contains("Preview paused", html);
            Assert.True(Encoding.UTF8.GetByteCount(html) < 8192);
            Assert.Throws<InvalidDataException>(() => MarkdownDocument.RenderFragment(text, address));
        }
    }

    [Theory]
    [InlineData("\n")]
    [InlineData("\r")]
    [InlineData("\r\n")]
    public void ThePreviewCountsTheLastLineAndTreatsCrLfAsOneSeparator(string separator)
    {
        var address = new Uri("file:///W:/notes.md");
        var withinBudget = "# Last line" + string.Concat(Enumerable.Repeat(separator, 49_999));
        Assert.Contains("Last line", MarkdownDocument.RenderFragment(withinBudget, address));
        Assert.Throws<InvalidDataException>(() => MarkdownDocument.RenderFragment(withinBudget + separator, address));
    }

    [Fact]
    public void ThePreviewCountsUtf8BytesBeforeParsingOrResolvingImages()
    {
        var address = new Uri("file:///W:/notes.md");
        const string image = "![chart](chart.png)\n\n\n";
        var text = image + new string('é', (LocalText.Limit - image.Length) / 2);
        Assert.Equal(LocalText.Limit, Encoding.UTF8.GetByteCount(text));
        var images = 0;
        string? Resolve(string _)
        {
            images++;
            return null;
        }
        Assert.Contains("chart", MarkdownDocument.RenderFragment(text, address, image: Resolve));
        Assert.Throws<InvalidDataException>(() => MarkdownDocument.RenderFragment(text + "é", address, image: Resolve));
        Assert.Equal(1, images);
    }

    [Fact]
    public void PathologicalNestingAndUnclosedBracketsKeepTheirText()
    {
        var quotes = string.Concat(Enumerable.Repeat("> ", 2000));
        var brackets = new string('[', 8000) + "unfinished";
        var html = MarkdownDocument.RenderFragment($"{quotes}deep\n\n{brackets}", new Uri("file:///W:/notes.md"));
        Assert.Contains("deep", html);
        Assert.Contains(brackets, html);
        Assert.InRange(html.Split("<blockquote>").Length - 1, 1, 32);
    }

    [Theory]
    [InlineData("\u00e9")]
    [InlineData("e\u0301")]
    public void PreviewOfCodePreservesUnicodeSpelling(string spelling)
    {
        var address = new Uri("file:///W:/notes.md");
        var html = MarkdownDocument.RenderFragment($"```\n{spelling}\n```", address);
        Assert.Equal($"<pre><code>{spelling}</code></pre>", html);
        Assert.Throws<OperationCanceledException>(() =>
            MarkdownDocument.RenderFragment("cancel", address, new CancellationToken(canceled: true)));
    }

    [Fact]
    public void HugeTablesRenderAsCodeInsteadOfGeneratingAMillionEmptyCells()
    {
        var source = "|A|\n" + string.Concat(Enumerable.Repeat("|---", 500)) + "|\n" + string.Concat(Enumerable.Repeat("x\n", 2000));
        var html = MarkdownDocument.RenderFragment(source, new Uri("file:///W:/notes.md"));
        Assert.StartsWith("<pre><code>", html);
        Assert.DoesNotContain("<td>", html);
    }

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
