using System.Text;
using Search.Core;
using Xunit;
using Export = Search.Core.SpacesExport;

namespace Search.Tests;

public sealed class SpacesExportTests
{
    private static Export.Bundle Sample() => new([
        new("Personal", [new("Calendar", "https://cal.example.com/")], [
            new("Work & <Play>") {
                Colour = 1, Icon = "briefcase", Gradient = SpaceGradient.Presets["Dusk"],
                Pins = [new("Mail", "https://mail.example.com/"), new("Loose row", "https://example.com/loose", true),
                    new("Deep row", "https://example.com/deep", true, "F2"),
                    new("Top row \"quoted\"", "https://example.com/top?a=1&b=2", true, "F1")],
                Folders = [new("F1", "Projects", Color: 2), new("F2", "Inner", "F1", 5)],
                Groups = [new("G1", "Research")],
                Tabs = [new("Open one", "https://example.org/1"), new("Grouped", "https://example.org/2", "G1")]
            },
            new("Home") { Pins = [new("News", "https://news.example.com/", true)] }
        ])
    ]);

    [Fact]
    public void AllWindowsAreCombinedInOneSpace()
    {
        var group = new TabGroup { Name = "Research" };
        var first = new Workspace { Name = "Work", Tabs = [new() { Url = "https://example.org/first" }] };
        var second = new Workspace { Id = first.Id, Groups = [group], Tabs = [
            new() { Url = "https://example.org/second", GroupId = group.Id }
        ] };
        var saved = Export.Gather([new() { Spaces = [first] }, new() { Spaces = [second] }], _ => new Library());
        var space = Assert.Single(Assert.Single(Export.Read(Export.Json(saved)).Profiles).Spaces);
        Assert.Equal(["https://example.org/first", "https://example.org/second"], space.Tabs.Select(tab => tab.Url));
        Assert.Equal(group.Id.ToString(), space.Tabs[1].Group);
        Assert.Equal("Research", Assert.Single(space.Groups).Name);
        var links = Library.ImportBookmarks(Export.Html(saved)).ToArray();
        Assert.Equal("Work / Open Tabs / Research", links[0].Folder);
        Assert.Equal("Work / Open Tabs", links[1].Folder);
    }

    [Fact]
    public void MirroredTabsAreCountedOnceAndIdenticalUrlsStayDistinct()
    {
        var group = new TabGroup { Name = "Reading" };
        const string url = "https://example.org/";
        var mirror = new Tab { Title = "Shared", Url = url, GroupId = group.Id };
        var pin = new Tab { Title = "Mail", Url = url, Pinned = true, PinHome = "https://mail.example.com/" };
        var id = Guid.NewGuid();
        WindowSession Row(string title) => new() { Spaces = [new() { Id = id, Groups = [group], Tabs = [
            pin, mirror, new() { Url = url, Title = title }
        ] }] };
        var result = Export.Gather([Row("First"), Row("Second")], _ => new Library());
        var space = result.Profiles[0].Spaces[0];
        Assert.Equal(["Shared", "First", "Second"], space.Tabs.Select(tab => tab.Title));
        Assert.Single(space.Groups);
        Assert.Equal(pin.PinHome, Assert.Single(space.Pins).Url);
    }

    [Fact]
    public void PrivateAndInternalPagesCannotMaskSavedRowsOrLeakData()
    {
        var saved = new Workspace { Tabs = [new() { Url = "https://user:secret@example.com/saved" }] };
        var other = new Workspace { Id = saved.Id, Tabs = [
            new() { Private = true, Url = "https://secret.test/", Title = "secret" },
            new() { Url = Address.Settings }, new(), new() { Url = Address.Downloads },
            new() { Url = "data:text/html,secret" }, new() { Url = "javascript:secret()" },
            new() { Url = "https://secret.test/transient", SharedPinUrl = "https://cal.test/" },
        ] };
        var library = new Library { SharedPins = [new("Calendar", "https://cal.test/")],
            History = [new("History", "https://secret.example/history", DateTimeOffset.UtcNow)],
            Bookmarks = [new("secret", "https://secret.example/")] };
        var result = Export.Gather([new() { Spaces = [other] }, new() { Spaces = [saved] }], _ => library);
        Assert.Equal("https://example.com/saved", Assert.Single(result.Profiles[0].Spaces[0].Tabs).Url);
        Assert.DoesNotContain("secret", Encoding.UTF8.GetString(Export.Json(result)));
        Assert.DoesNotContain("secret", Export.Html(result));
    }

    [Fact]
    public void PrivateWindowsAndIncompleteMirrorsCannotReplaceASpacesSavedTabs()
    {
        var saved = new Tab { Url = "https://example.org/saved", Title = "Saved" };
        var ordinary = new Workspace { Name = "Work", Tabs = [saved] };
        var pending = new Workspace { Id = ordinary.Id, Name = "Work", Tabs = [new() { Id = saved.Id }] };
        var secret = new Workspace { Id = ordinary.Id, Name = "Private", Profile = "Hidden",
            Tabs = [new() { Id = saved.Id, Url = "https://secret.test/" }] };
        var file = Export.Gather([
            new() { PrivateWindow = true, Spaces = [secret] }, new() { Spaces = [pending] }, new() { Spaces = [ordinary] }
        ], profile =>
        {
            Assert.Equal("Default", profile);
            return new Library();
        });
        var space = Assert.Single(Assert.Single(file.Profiles).Spaces);
        Assert.Equal("Work", space.Name);
        Assert.Equal("Saved", Assert.Single(space.Tabs).Title);
        Assert.DoesNotContain("secret", Encoding.UTF8.GetString(Export.Json(file)));
    }

    [Fact]
    public void SharedPinNavigationNeverAppearsAsAnOpenTabWhenHomesDiffer()
    {
        var profile = new Library { SharedPins = [new("Mail", "https://mail.example/")] };
        var space = new Workspace { Tabs = [
            new() { SharedPinUrl = "https://mail.example", Url = "https://secret.test/message" },
            new() { SharedPinUrl = "https://old.example/", Url = "https://secret.test/draft" },
            new() { Url = "https://mail.example/", Title = "A separate tab" }
        ] };
        var saved = Export.Gather([new() { Spaces = [space] }], _ => profile);
        Assert.Equal("Mail", Assert.Single(saved.Profiles[0].EverySpace).Title);
        Assert.Equal("A separate tab", Assert.Single(saved.Profiles[0].Spaces[0].Tabs).Title);
        Assert.DoesNotContain("secret", Export.Html(saved));
        Assert.DoesNotContain("secret", Encoding.UTF8.GetString(Export.Json(saved)));
    }

    [Fact]
    public void PinAliasesAreTrimmedAndBlankNamesUseTheSavedPinTitle()
    {
        var space = new Workspace { Tabs = [
            new() { Pinned = true, PinHome = "https://mail.example/", PinTitle = "Mail",
                Name = " \n", Title = "A message", Url = "https://mail.example/message" },
            new() { Pinned = true, PinHome = "https://docs.example/", PinTitle = "Docs",
                Name = "  Notes  ", Url = "https://docs.example/notes" }
        ] };
        var saved = Export.Gather([new() { Spaces = [space] }], _ => new Library());
        var pins = Assert.Single(Assert.Single(saved.Profiles).Spaces).Pins;
        Assert.Equal(["Mail", "Notes"], pins.Select(pin => pin.Title));
        Assert.Equal(["https://mail.example/", "https://docs.example/"], pins.Select(pin => pin.Url));
    }

    [Fact]
    public void BookmarksPageHasAFolderPerSpaceAndNamedSharedFoldersFirst()
    {
        var club = new Export.Profile("Club", [new("Chat", "https://chat.example.com/")], [new("Games")]);
        var roots = Library.ParseBookmarksHtml(Export.Html(new([Sample().Profiles[0], club])));
        Assert.Equal(["Every Space (Personal)", "Every Space (Club)", "Work & <Play>", "Home", "Games"],
            roots.Select(node => node.Label));
        Assert.Equal("Calendar", Assert.Single(roots[0].Children).Label);
        Assert.Equal("Chat", Assert.Single(roots[1].Children).Label);
        Assert.Empty(roots[^1].Children);
        var work = roots[2].Children;
        Assert.Equal(["Mail", "Projects", "Loose row", "Open Tabs"], work.Select(node => node.Label));
        Assert.Equal(["Inner", "Top row \"quoted\""], work[1].Children.Select(node => node.Label));
        Assert.Equal(["Research", "Open one"], work[3].Children.Select(node => node.Label));
    }

    [Fact]
    public void HtmlHasSharedPinsThenSquaresNestedFoldersListedPinsAndGroupedTabs()
    {
        var html = Export.Html(Sample());
        Assert.StartsWith("<!DOCTYPE NETSCAPE-Bookmark-file-1>", html);
        var rows = Library.ImportBookmarks(html).ToArray();
        Assert.Equal(["Calendar", "Mail", "Deep row", "Top row \"quoted\"", "Loose row", "Grouped", "Open one", "News"],
            rows.Select(row => row.Title));
        Assert.Equal("Every Space", rows[0].Folder);
        Assert.Equal("Work & <Play> / Projects / Inner", rows[2].Folder);
        Assert.Equal("https://example.com/top?a=1&b=2", rows[3].Url);
        Assert.Equal("Work & <Play> / Open Tabs / Research", rows[5].Folder);
        Assert.Equal("Home", rows[^1].Folder);
    }

    [Fact]
    public void NamesAndAddressesAreEscaped()
    {
        var html = Export.Html(Sample());
        Assert.Contains("<H3>Work &amp; &lt;Play&gt;</H3>", html);
        Assert.Contains("HREF=\"https://example.com/top?a=1&amp;b=2\"", html);
        Assert.Contains("Top row &quot;quoted&quot;", html);
        Assert.DoesNotContain("<Play>", html);
    }

    [Fact]
    public void OrphanFoldersMoveToTheRootAndCyclesCannotRecurse()
    {
        var space = new Export.Space("Odd") {
            Folders = [new("A", "Orphan", "missing"), new("B", "Self", "B")],
            Pins = [new("In orphan", "https://example.com/a", true, "A"), new("Lost", "https://example.com/b", true, "none")]
        };
        var html = Export.Html(new([new("P", [], [space])]));
        Assert.DoesNotContain("Self", html);
        Assert.Equal(["Odd / Orphan", "Odd"], Library.ImportBookmarks(html).Select(item => item.Folder));
    }

    [Fact]
    public void V1RoundTripKeepsTheReleasedShapeAndRejectsOtherFiles()
    {
        var bytes = Export.Json(Sample());
        var bundle = Export.Read(bytes);
        Assert.Equal(bytes, Export.Json(bundle));
        using var document = System.Text.Json.JsonDocument.Parse(bytes);
        Assert.Equal(["exported", "format", "profiles", "version"],
            document.RootElement.EnumerateObject().Select(field => field.Name));
        var json = Encoding.UTF8.GetString(bytes);
        Assert.Contains("\"format\": \"search-spaces\"", json);
        Assert.Contains("\"listed\": false", json);
        Assert.Contains("\"colours\": [", json);
        Assert.DoesNotContain("drawn", json);
        Assert.Throws<InvalidDataException>(() => Export.Read("""{"history":[]}"""u8.ToArray()));
        Assert.Throws<InvalidDataException>(() => Export.Read("""{"format":"other","version":1,"profiles":[]}"""u8.ToArray()));
        Assert.Throws<InvalidDataException>(() => Export.Read("""{"format":"search-spaces","version":2,"profiles":[]}"""u8.ToArray()));
        Assert.Throws<InvalidDataException>(() => Export.Read(new byte[Export.Limit + 1]));
    }

    [Fact]
    public void AFolderColorThatDoesNotReadLeavesTheFileReadable()
    {
        var json = Encoding.UTF8.GetString(Export.Json(Sample())).Replace("\"color\": 2", "\"color\": \"blue\"");
        var folders = Export.Read(Encoding.UTF8.GetBytes(json)).Profiles[0].Spaces[0].Folders;
        Assert.Equal(["Projects", "Inner"], folders.Select(folder => folder.Name));
        Assert.Null(folders[0].Color);
        Assert.Equal(5, folders[1].Color);
    }

    [Fact]
    public void MergeKeepsHierarchyColorsAndGroupsWithoutActivatingPagesOrDuplicatingRows()
    {
        var library = new Library();
        var browser = new Browser(new WindowSession(), new());
        browser.Restore();
        ImportSidebars.SpacesResult Merge() => ImportSidebars.SearchSpaces(Export.Read(Export.Json(Sample())),
            browser.Session, [], _ => library, true);
        var result = Merge();
        Assert.Equal((2, 6, 2), (result.Spaces, result.Pins, result.Tabs));
        Assert.Equal(["Work & <Play>", "Home"], browser.Session.Spaces.Select(s => s.Name));
        Assert.Equal("Calendar", Assert.Single(library.SharedPins).Title);
        var work = browser.Space;
        Assert.Equal("#4285F5", work.Color);
        Assert.Equal("Dusk", work.Gradient!.Name);
        Assert.Equal("briefcase", work.Icon);
        Assert.Null(work.Active);
        Assert.Equal("Mail", Assert.Single(work.Tabs, tab => tab.Pinned && !tab.PinnedAsRow).Label);
        var inner = work.Groups.Single(group => group.Name == "Inner");
        Assert.Equal(5, inner.FolderColour);
        Assert.Equal(2, work.Groups.Single(group => group.Id == inner.ParentId).FolderColour);
        Assert.Equal(inner.Id, work.Tabs.Single(tab => tab.Label == "Deep row").GroupId);
        Assert.Equal(work.Groups.Single(group => group.Name == "Research").Id, work.Tabs.Single(tab => tab.Label == "Grouped").GroupId);
        var again = Merge();
        Assert.Equal((0, 0, 0), (again.Spaces, again.Pins, again.Tabs));
        Assert.Equal(3, work.Groups.Count);
        browser.SwitchSpace(work);
        Assert.Equal(Address.Blank, browser.Active!.Url);
    }

    [Fact]
    public void OtherProfilesHaveSeparateSignInsAndTheirSharedPinsBecomeLocalFavorites()
    {
        var clubs = new Export.Profile("Club", [new("Chat", "https://chat.example.com/")], [new("Games"), new("Home")]);
        var file = new Export.Bundle([Sample().Profiles[0], clubs]);
        var html = Export.Html(file);
        Assert.Contains("Every Space (Personal)", html);
        Assert.Contains("Every Space (Club)", html);
        var libraries = new Dictionary<string, Library>();
        Library Get(string key) => libraries.TryGetValue(key, out var value) ? value : libraries[key] = new();
        var current = new Workspace { Name = "Original", Profile = "Work" };
        var session = new WindowSession { Spaces = [current], SpaceId = current.Id };
        var import = ImportSidebars.SearchSpaces(file, session, [], Get, true);
        Assert.Equal("Work", import.FirstSpace!.Profile);
        var club = session.Spaces.Single(item => item.Name == "Games").Profile;
        Assert.NotEqual("Work", club);
        Assert.Equal("Club", Get(club).ProfileLabel);
        Assert.Empty(Get(club).SharedPins);
        Assert.Equal(2, session.Spaces.Count(space => space.Profile == club));
        Assert.All(session.Spaces.Where(space => space.Profile == club), space => Assert.Equal("Chat", Assert.Single(space.Tabs).Title));
        Assert.Equal(0, ImportSidebars.SearchSpaces(file, session, [], Get, true).Spaces);
    }

    [Fact]
    public void ExistingLocalRowsSurviveAndUntrustedLinksAreSkipped()
    {
        var home = new Workspace { Tabs = [new() { Private = true, Url = Address.Blank }] };
        var work = new Workspace { Name = "Work", Tabs = [new() { Pinned = true, Url = "https://www.test.example/me/" }] };
        var data = new Export.Space("work") {
            Pins = [new("same", "http://test.example/me/page"), new("sibling", "https://test.example/media"),
                new("port", "http://test.example:456/me"), new("file", "file:///tmp/other")],
            Tabs = [new("bad", "javascript:alert(1)"), new("file", "file:///tmp/test")],
            Folders = [new("F", "Feed", Items: [new("Post", "https://news.test/post")]), new("E", "Empty")]
        };
        var destination = new WindowSession { Spaces = [home], SpaceId = home.Id };
        var result = ImportSidebars.SearchSpaces(new([new("Main", [], [data])]), destination, [work], _ => new(), true);
        Assert.Same(home, Assert.Single(destination.Spaces));
        Assert.Equal((0, 3, 0), (result.Spaces, result.Pins, result.Tabs));
        Assert.Equal("Feed", Assert.Single(work.Groups).Name);
        Assert.Equal(4, work.Tabs.Count);
    }
}
