// Generated from Tests/SearchTests/MarkdownTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class MarkdownTests
{
    private string html(string text)
    {
        return Markdown.page(text, @base: @base).html;
    }

    [global::Xunit.Fact]
    public void testFirstHeadingBecomesTheTitleAndLeavesTheBody()
    {
        var page = Markdown.page("# Getting *started*\n\nHello.", @base: @base);
        ((Action)(() => { var __swiftActual1 = page.title; var __swiftExpected1 = "Getting started"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        ((Action)(() => { var __swiftActual2 = page.html; var __swiftExpected2 = "<p>Hello.</p>"; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testHeadingBelowASectionIsNotTheTitle()
    {
        var page = Markdown.page("## Setup\n\n# Later\n", @base: @base);
        global::Xunit.Assert.Null(page.title);
        global::Xunit.Assert.True(page.html.contains("<h1 id=\"later\">Later</h1>"));
    }

    [global::Xunit.Fact]
    public void testFrontMatterGivesTheTitleAndIsNotShown()
    {
        var page = Markdown.page("---\ntitle: \"Intro to Things\"\nurl: https://x.test\n---\n\nBody text.", @base: @base);
        ((Action)(() => { var __swiftActual3 = page.title; var __swiftExpected3 = "Intro to Things"; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = page.html; var __swiftExpected4 = "<p>Body text.</p>"; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
    }

    [global::Xunit.Fact]
    public void testNoteToAgentsAboutLlmsTxtIsDropped()
    {
        var page = Markdown.page("> ## Documentation Index\n> Fetch the complete documentation index at: https://docs.example.test/llms.txt\n\n# Quickstart\n\n> A real quote.", @base: @base);
        ((Action)(() => { var __swiftActual5 = page.title; var __swiftExpected5 = "Quickstart"; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        global::Xunit.Assert.False(page.html.contains("llms.txt"));
        ((Action)(() => { var __swiftActual6 = page.html; var __swiftExpected6 = "<blockquote><p>A real quote.</p></blockquote>"; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
    }

    [global::Xunit.Fact]
    public void testRawScriptIsDropped()
    {
        var @out = html("<script>alert(1)</script>\n\nText <script>x()</script> here");
        global::Xunit.Assert.False(@out.lowercased().contains("<script"));
    }

    [global::Xunit.Fact]
    public void testDangerousAddressesAreNotLinked()
    {
        var @out = html("[click](javascript:alert(1)) ![x](data:text/html,hi) <a href=\"javascript:bad()\">a</a>");
        global::Xunit.Assert.False(@out.contains("javascript:"));
        global::Xunit.Assert.False(@out.contains("data:"));
        global::Xunit.Assert.True(@out.contains("click"));
    }

    [global::Xunit.Fact]
    public void testAttributesAreTrimmedToTheSafeOnes()
    {
        var @out = html("<img src=\"/a.png\" onerror=\"steal()\" alt=\"A\">");
        ((Action)(() => { var __swiftActual7 = @out; var __swiftExpected7 = "<img alt=\"A\" src=\"https://docs.example.test/a.png\" loading=\"lazy\">"; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
    }

    [global::Xunit.Fact]
    public void testTextIsEscaped()
    {
        ((Action)(() => { var __swiftActual8 = html("1 < 2 & \"so\" 3 > 2"); var __swiftExpected8 = "<p>1 &lt; 2 &amp; &quot;so&quot; 3 &gt; 2</p>"; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
    }

    [global::Xunit.Fact]
    public void testEntitiesPassThrough()
    {
        ((Action)(() => { var __swiftActual9 = html("AT&amp;T &copy; &#8212;"); var __swiftExpected9 = "<p>AT&amp;T &copy; &#8212;</p>"; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
    }

    [global::Xunit.Fact]
    public void testRelativeAddressesResolveAgainstTheTwin()
    {
        var @out = html("[next](next.md) [root](/pricing) [here](#setup) ![pic](img/a.png)");
        global::Xunit.Assert.True(@out.contains("href=\"https://docs.example.test/guide/next.md\""));
        global::Xunit.Assert.True(@out.contains("href=\"https://docs.example.test/pricing\""));
        global::Xunit.Assert.True(@out.contains("href=\"#setup\""));
        global::Xunit.Assert.True(@out.contains("src=\"https://docs.example.test/guide/img/a.png\""));
    }

    [global::Xunit.Fact]
    public void testEmptyPictureIsLeftOut()
    {
        ((Action)(() => { var __swiftActual10 = html("Before ![]() after"); var __swiftExpected10 = "<p>Before  after</p>"; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
    }

    [global::Xunit.Fact]
    public void testReferenceLinks()
    {
        var @out = html("See [the docs][d] and [Docs].\n\n[d]: https://x.test/a \"Title\"\n[docs]: https://x.test/b");
        global::Xunit.Assert.True(@out.contains("<a href=\"https://x.test/a\" title=\"Title\">the docs</a>"));
        global::Xunit.Assert.True(@out.contains("<a href=\"https://x.test/b\">Docs</a>"));
    }

    [global::Xunit.Fact]
    public void testBareAddressesAreLinkedWithoutTheirFullStop()
    {
        var @out = html("Go to https://example.test/a_b. Or www.example.test!");
        global::Xunit.Assert.True(@out.contains("<a href=\"https://example.test/a_b\">https://example.test/a_b</a>."));
        global::Xunit.Assert.True(@out.contains("<a href=\"https://www.example.test\">www.example.test</a>!"));
    }

    [global::Xunit.Fact]
    public void testEmphasis()
    {
        ((Action)(() => { var __swiftActual11 = html("*a* **b** _c_ __d__ ~~e~~"); var __swiftExpected11 = "<p><em>a</em> <strong>b</strong> <em>c</em> <strong>d</strong> <del>e</del></p>"; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
    }

    [global::Xunit.Fact]
    public void testUnderscoresInsideWordsAndStarsInsideCodeStayPut()
    {
        ((Action)(() => { var __swiftActual12 = html("snake_case_name and `a*b*c` and 2 * 3 * 4"); var __swiftExpected12 = "<p>snake_case_name and <code>a*b*c</code> and 2 * 3 * 4</p>"; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
    }

    [global::Xunit.Fact]
    public void testEscapedPunctuation()
    {
        ((Action)(() => { var __swiftActual13 = html("\\*not em\\* and \\[not a link\\]"); var __swiftExpected13 = "<p>*not em* and [not a link]</p>"; global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
    }

    [global::Xunit.Fact]
    public void testHardBreaks()
    {
        ((Action)(() => { var __swiftActual14 = html("one  \ntwo\\\nthree\nfour"); var __swiftExpected14 = "<p>one<br>two<br>\nthree\nfour</p>"; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
    }

    [global::Xunit.Fact]
    public void testFencedCodeKeepsItsTextAndLanguage()
    {
        var @out = html("```bash theme={null}\necho \"<hi>\" *x*\n```");
        ((Action)(() => { var __swiftActual15 = @out; var __swiftExpected15 = "<pre><code class=\"language-bash\">echo &quot;&lt;hi&gt;&quot; *x*</code></pre>"; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
    }

    [global::Xunit.Fact]
    public void testFourSpacesIsNotCode()
    {
        ((Action)(() => { var __swiftActual16 = html("    Indented, as MDX does."); var __swiftExpected16 = "<p>Indented, as MDX does.</p>"; global::Xunit.Assert.Equal(__swiftExpected16, __swiftActual16); }))();
    }

    [global::Xunit.Fact]
    public void testTightAndLooseLists()
    {
        ((Action)(() => { var __swiftActual17 = html("- a\n- b"); var __swiftExpected17 = "<ul><li>a</li><li>b</li></ul>"; global::Xunit.Assert.Equal(__swiftExpected17, __swiftActual17); }))();
        ((Action)(() => { var __swiftActual18 = html("- a\n\n- b"); var __swiftExpected18 = "<ul><li><p>a</p></li><li><p>b</p></li></ul>"; global::Xunit.Assert.Equal(__swiftExpected18, __swiftActual18); }))();
    }

    [global::Xunit.Fact]
    public void testNestedAndOrderedLists()
    {
        var @out = html("3. three\n4. four\n   - inner\n   - more\n5. five");
        ((Action)(() => { var __swiftActual19 = @out; var __swiftExpected19 = "<ol start=\"3\"><li>three</li><li>four\n<ul><li>inner</li><li>more</li></ul></li><li>five</li></ol>"; global::Xunit.Assert.Equal(__swiftExpected19, __swiftActual19); }))();
    }

    [global::Xunit.Fact]
    public void testCodeInsideAListItem()
    {
        var @out = html("1. Run:\n\n   ```bash\n   mint dev \\\n     --port 3000\n   ```\n2. Done");
        global::Xunit.Assert.True(@out.contains("<pre><code class=\"language-bash\">mint dev \\\n  --port 3000</code></pre>"));
        global::Xunit.Assert.True(@out.hasPrefix("<ol><li><p>Run:</p>"));
    }

    [global::Xunit.Fact]
    public void testTaskList()
    {
        var @out = html("- [ ] todo\n- [x] done");
        ((Action)(() => { var __swiftActual20 = @out; var __swiftExpected20 = "<ul><li><input type=\"checkbox\" disabled> todo</li><li><input type=\"checkbox\" checked disabled> done</li></ul>"; global::Xunit.Assert.Equal(__swiftExpected20, __swiftActual20); }))();
    }

    [global::Xunit.Fact]
    public void testSentenceEndingInANumberIsNotAList()
    {
        ((Action)(() => { var __swiftActual21 = html("It began\n1984. Then it ended."); var __swiftExpected21 = "<p>It began\n1984. Then it ended.</p>"; global::Xunit.Assert.Equal(__swiftExpected21, __swiftActual21); }))();
    }

    [global::Xunit.Fact]
    public void testTable()
    {
        var @out = html("| Name | Cost |\n| :--- | ---: |\n| `a|b` | **1** |");
        ((Action)(() => { var __swiftActual22 = @out; var __swiftExpected22 = "<div class=\"office-wide\"><table><thead><tr><th style=\"text-align:left\">Name</th><th style=\"text-align:right\">Cost</th></tr></thead><tbody><tr><td style=\"text-align:left\"><code>a|b</code></td><td style=\"text-align:right\"><strong>1</strong></td></tr></tbody></table></div>"; global::Xunit.Assert.Equal(__swiftExpected22, __swiftActual22); }))();
    }

    [global::Xunit.Fact]
    public void testSetextHeadingsAndRules()
    {
        var page = Markdown.page("Title\n=====\n\nSub\n---\n\n***", @base: @base);
        ((Action)(() => { var __swiftActual23 = page.title; var __swiftExpected23 = "Title"; global::Xunit.Assert.Equal(__swiftExpected23, __swiftActual23); }))();
        ((Action)(() => { var __swiftActual24 = page.html; var __swiftExpected24 = "<h2 id=\"sub\">Sub</h2>\n<hr>"; global::Xunit.Assert.Equal(__swiftExpected24, __swiftActual24); }))();
    }

    [global::Xunit.Fact]
    public void testRepeatedHeadingsGetTheirOwnIds()
    {
        ((Action)(() => { var __swiftActual25 = html("## Setup\n## Setup"); var __swiftExpected25 = "<h2 id=\"setup\">Setup</h2>\n<h2 id=\"setup-1\">Setup</h2>"; global::Xunit.Assert.Equal(__swiftExpected25, __swiftActual25); }))();
    }

    [global::Xunit.Fact]
    public void testCommentsAreDropped()
    {
        ((Action)(() => { var __swiftActual26 = html("<!-- a\nb -->\nText <!-- c --> end"); var __swiftExpected26 = "<p>Text  end</p>"; global::Xunit.Assert.Equal(__swiftExpected26, __swiftActual26); }))();
    }

    [global::Xunit.Fact]
    public void testComponentsGiveTheirTitlesAndStepAside()
    {
        var @out = html("<Steps>\n  <Step title=\"Make your first call\">\n    Install the SDK and send a message.\n\n    [Go to the quickstart](/get-started)\n  </Step>\n</Steps>");
        ((Action)(() => { var __swiftActual27 = @out; var __swiftExpected27 = "<p class=\"office-part\"><strong>Make your first call</strong></p>\n<p>Install the SDK and send a message.</p>\n<p><a href=\"https://docs.example.test/get-started\">Go to the quickstart</a></p>".replacingOccurrences(of: "\n\n", with: "\n"); global::Xunit.Assert.Equal(__swiftExpected27, __swiftActual27); }))();
    }

    [global::Xunit.Fact]
    public void testCardTitleLinksWhereTheCardGoes()
    {
        var @out = html("<Card\n  title=\"Pricing\"\n  href=\"/pricing\"\n  icon=\"coins\"\n>\n  How it's billed.\n</Card>");
        global::Xunit.Assert.True(@out.hasPrefix("<p class=\"office-part\"><a href=\"https://docs.example.test/pricing\"><strong>Pricing</strong></a></p>"));
        global::Xunit.Assert.True(@out.contains("<p>How it&#39;s billed.</p>"));
    }

    [global::Xunit.Fact]
    public void testCalloutsBecomeQuotes()
    {
        var @out = html("<Note>\n  Looking to chat? Visit [the app](https://app.test).\n</Note>");
        ((Action)(() => { var __swiftActual28 = @out; var __swiftExpected28 = "<blockquote>\n<p>Looking to chat? Visit <a href=\"https://app.test\">the app</a>.</p>\n</blockquote>"; global::Xunit.Assert.Equal(__swiftExpected28, __swiftActual28); }))();
    }

    [global::Xunit.Fact]
    public void testInlineHtmlThatIsKnownIsKept()
    {
        ((Action)(() => { var __swiftActual29 = html("[<u>Markdown</u>](https://x.test) <kbd>⌘R</kbd> <span>plain</span>"); var __swiftExpected29 = "<p><a href=\"https://x.test\"><u>Markdown</u></a> <kbd>⌘R</kbd> plain</p>"; global::Xunit.Assert.Equal(__swiftExpected29, __swiftActual29); }))();
    }

    [global::Xunit.Fact]
    public void testDetailsSurvive()
    {
        var @out = html("<details>\n<summary>More</summary>\n\nHidden text.\n\n</details>");
        ((Action)(() => { var __swiftActual30 = @out; var __swiftExpected30 = "<details>\n<summary>More</summary>\n<p>Hidden text.</p>\n</details>"; global::Xunit.Assert.Equal(__swiftExpected30, __swiftActual30); }))();
    }
}
