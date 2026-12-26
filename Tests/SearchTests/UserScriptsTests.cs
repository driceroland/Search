using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class UserScriptsTests : IDisposable
{
    private readonly string folder = Path.Combine(Path.GetTempPath(), "user-scripts-" + Guid.NewGuid().ToString("N"));
    private const string Minimal = "// ==UserScript==\n// @match https://example.test/*\n// ==/UserScript==\n";
    public void Dispose()
    {
        if (Directory.Exists(folder)) Directory.Delete(folder, recursive: true);
    }

    [Fact]
    public void HeaderParsingAndDefaults()
    {
        var header = UserScript.ParseHeader("""
            // ==UserScript==
            // @name Example
            // @description  Example script
            // @match https://*.example.test/watch*
            // @match *://plain.test/*
            // @exclude-match https://example.test/watch/settings*
            // @exclude *login*
            // @run-at document-start
            // @noframes
            // @inject-into page
            // ==/UserScript==
            """);
        Assert.Equal("Example", header.Name);
        Assert.Equal("Example script", header.Description);
        Assert.Equal(2, header.Matches.Count);
        Assert.Equal(2, header.Excludes.Count);
        Assert.Equal(UserScriptTiming.DocumentStart, header.RunAt);
        Assert.True(header.NoFrames);
        Assert.Equal(UserScriptWorld.Page, header.World);
        var minimal = UserScript.ParseHeader(Minimal);
        Assert.Null(minimal.Name);
        Assert.Equal(UserScriptTiming.DocumentEnd, minimal.RunAt);
        Assert.False(minimal.NoFrames);
        Assert.Equal(UserScriptWorld.Content, minimal.World);
    }

    [Fact]
    public void MatchPatternsAndExclusions()
    {
        var script = new UserScript("sample.js", """
            // ==UserScript==
            // @match https://*.example.test/watch*
            // @match *://plain.test/*
            // @exclude-match https://sub.example.test/watch/private*
            // @exclude *view=draft*
            // ==/UserScript==
            """);
        Assert.Equal("sample", script.Name);
        foreach (var url in new[] { "https://example.test/watch?v=1", "https://www.example.test/watch/123",
            "https://A.B.EXAMPLE.TEST/watch", "http://plain.test", "https://plain.test:8000/a/b" })
            Assert.True(script.Matches(new Uri(url)), url);
        foreach (var url in new[] { "http://example.test/watch", "https://notexample.test/watch", "https://example.test/home",
            "https://sub.example.test/watch/private/1", "https://example.test/watch?view=draft", "search://settings",
            "file:///W:/page.html", "about:blank", "data:text/plain,example" })
            Assert.False(script.Matches(new Uri(url)), url);
        Assert.False(script.Matches(null));
    }

    [Theory]
    [InlineData("file:///*")]
    [InlineData("search://settings/*")]
    [InlineData("javascript://*")]
    [InlineData("https://*.example..test/*")]
    [InlineData("https://ex*ample.test/*")]
    [InlineData("https://example.test")]
    [InlineData("https://example.test:8000/*")]
    public void InvalidPatternsNeverGrantAccess(string pattern) => Assert.Null(UserScriptPattern.Match(pattern));

    [Fact]
    public void InvalidExclusionCannotExpandScope()
    {
        var source = Minimal.Replace("// ==/UserScript==", "// @exclude-match invalid\n// ==/UserScript==");
        var script = new UserScript("narrow.js", source);
        Assert.False(script.Matches(new Uri("https://example.test/")));
        Assert.Empty(script.Wrapped);
    }

    [Fact]
    public void TrailingSlashIsPartOfTheMatch()
    {
        Assert.Equal("https://example.test/docs/", UserScriptPattern.Normalized(new Uri("https://EXAMPLE.test:8443/docs/#section")));
        Assert.Equal("https://example.test/", UserScriptPattern.Normalized(new Uri("https://example.test")));
        var script = new UserScript("docs.js", Minimal.Replace("/*", "/docs/*"));
        Assert.True(script.Matches(new Uri("https://example.test/docs/")));
        Assert.False(script.Matches(new Uri("https://example.test/docs")));
    }

    [Fact]
    public void ExcludeHoldsAgainstEscapedLetters()
    {
        var script = new UserScript("docs.js", Minimal.Replace("// ==/UserScript==", "// @exclude https://example.test/admin/*\n// ==/UserScript=="));
        var address = new Uri("https://example.test/%61dmin/x?q=%61");
        Assert.Equal("https://example.test/admin/x?q=%61", UserScriptPattern.Normalized(address));
        Assert.False(script.Matches(address));
        Assert.False(script.Matches(new Uri("https://example.test/admin/")));
        Assert.Equal("/a%2Fb%20c~-%zz%4", UserScriptPattern.UnescapingUnreserved("/a%2Fb%20c%7e%2D%zz%4"));
    }

    [Fact]
    public async Task FolderLoadingSafetyAndIsolation()
    {
        Directory.CreateDirectory(folder);
        void Write(string file, string text) => File.WriteAllText(Path.Combine(folder, file), text);
        Write("2-site.js", Minimal);
        Write("10-page.JS", Minimal.Replace("// @match", "// @inject-into page\n// @match"));
        Write("11-no-match.js", "document.title = 'ignored';");
        Write("12-too-big.js", Minimal + new string('a', UserScripts.SizeLimit));
        File.WriteAllBytes(Path.Combine(folder, "13-binary.js"), [0xff, 0xfd]);
        Write("14-unclosed.js", "// ==UserScript==\n// @match https://example.test/*");
        Write(".hidden.js", Minimal);
        Write("not-a-script.md", Minimal);
        var scripts = new UserScripts(folder);
        var url = new Uri("https://example.test/");
        Assert.False(scripts.On);
        Assert.Empty(scripts.Loaded);
        await scripts.Reload(true);
        Assert.Equal(["2-site.js", "10-page.JS"], scripts.Loaded.Select(script => script.Id));
        Assert.Equal(["11-no-match.js", "12-too-big.js", "13-binary.js", "14-unclosed.js"], scripts.Skipped.Select(item => item.Id));
        Assert.Equal(UserScriptWorld.Content, scripts.Loaded[0].Metadata.World);
        Assert.Equal(UserScriptWorld.Page, scripts.Loaded[1].Metadata.World);
        Assert.Same(scripts.Loaded[0], scripts.ScriptsFor(url).First());
        Assert.Empty(scripts.ScriptsFor(url, isPrivate: true));
        Assert.Empty(scripts.ScriptsFor(new Uri("search://settings/")));
        await scripts.Reload(false);
        Assert.Empty(scripts.ScriptsFor(url));
        Assert.Empty(scripts.Loaded);
        Assert.Empty(scripts.Skipped);
    }

    [Fact]
    public void PageWorldScriptsStayInTheMainFrameUnlessAtDocumentStart()
    {
        UserScript Read(string metadata) => new("timing.js", Minimal.Replace("// @match", metadata + "\n// @match"));
        Assert.True(Read("// @inject-into page").MainFrameOnly);
        Assert.True(Read("// @inject-into page\n// @run-at document-idle").MainFrameOnly);
        Assert.False(Read("// @inject-into page\n// @run-at document-start").MainFrameOnly);
        Assert.True(Read("// @inject-into page\n// @run-at document-start\n// @noframes").MainFrameOnly);
        Assert.False(Read("").MainFrameOnly);
        Assert.True(Read("// @noframes").MainFrameOnly);
    }

    [Fact]
    public async Task ReloadReadsAtMostAHundredFilesOffTheMainThread()
    {
        Directory.CreateDirectory(folder);
        for (var n = 1; n <= 105; n++) File.WriteAllText(Path.Combine(folder, $"s{n:000}.js"), Minimal);
        var scripts = new UserScripts(folder);
        await scripts.Reload(true);
        Assert.Equal(100, scripts.Loaded.Count);
        Assert.Equal("s001.js", scripts.Loaded.First().Id);
        Assert.Equal("s100.js", scripts.Loaded.Last().Id);
        Assert.Equal("5 more files", Assert.Single(scripts.Skipped).Id);
        var pending = scripts.Reload(true);
        await scripts.Reload(false);
        await pending;
        Assert.False(scripts.On);
        Assert.Empty(scripts.Loaded);
    }

    [Fact]
    public async Task FirstScanAnnouncesItselfOnceTheScriptsAreThere()
    {
        var scripts = new UserScripts(folder);
        await scripts.Reload(false);
        Assert.False(Directory.Exists(folder));
        Directory.CreateDirectory(folder);
        File.WriteAllText(Path.Combine(folder, "a.js"), Minimal);
        var seen = new List<int>();
        scripts.Changed += () => seen.Add(scripts.Loaded.Count);
        await scripts.Reload(true);
        Assert.Equal([1], seen);
        Assert.Single(scripts.ScriptsFor(new Uri("https://example.test/test")));
    }

    [Fact]
    public void PreferenceOffByDefault()
    {
        Assert.False(new Preferences().UserScripts);
        Assert.True(JsonSerializer.Deserialize<Preferences>("""{"sites.scripts":true}""")!.UserScripts);
    }
}
