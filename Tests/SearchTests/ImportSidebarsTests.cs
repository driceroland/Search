using System.Text;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ImportSidebarsTests : IDisposable
{
    private readonly DirectoryInfo scratch = Directory.CreateTempSubdirectory("Search-sidebars-");
    public void Dispose() => scratch.Delete(recursive: true);

    private string Write(string name, string json)
    {
        var path = Path.Combine(scratch.FullName, name);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path, json);
        return path;
    }

    [Fact]
    public void ArdiaKeepsProfilesParkedPinsAndDeepestFoldersInFocusedWindowOrder()
    {
        var input = """
            {"profileOrder":["default","p-work"],"profiles":{
              "default":{"name":"Home","color":"green","icon":"symbol:house"},
              "p-work":{"name":"Work","dataId":"p-work","icon":"💼"},
              "p-side":{"name":"Side","dataId":"default"}},
             "windows":[{"id":"other","tabIds":["t7"]},{"id":"w1","tabIds":["t1","t2","t3","t4","t5","t6","t7","t8"]}],
             "focusedWindowId":"w1",
             "tabs":[{"id":"t1","profileId":"default","pin":{"as":"tile"},"pinnedUrl":"https://mail.example/","url":"https://mail.example/x","title":"Mail"},
               {"id":"t2","profileId":"default","pin":{"as":"row"},"pinnedUrl":"https://docs.example/","title":"Docs","customTitle":"My docs","pinKey":"docs"},
               {"id":"t3","profileId":"default","url":"https://deep.example/","title":"Deep"},
               {"id":"t4","profileId":"default","url":"https://today.example/","title":"Not pinned"},
               {"id":"t5","profileId":"p-work","pin":{"as":"row"},"url":"javascript:alert(1)","title":"Dropped"},
               {"id":"t6","profileId":"p-work","pin":{"as":"row"},"url":"https://user:pw@jira.example/","title":"Jira"},
               {"id":"t7","profileId":"default","pin":{"as":"row"},"url":"https://top.example/","title":"In top"},
               {"id":"t8","profileId":"default","pin":{"as":"row"},"pinKey":"docs","url":"https://duplicate.example/"}],
             "groups":[{"id":"g1","name":"Reading","pinned":true,"tabIds":["t3","t7"]},
               {"id":"g2","name":"Deeper","pinned":true,"parentId":"g1","tabIds":["t3"]}],
             "parkedPins":{"p-side":{"tabs":[{"id":"s1","pin":{"as":"row"},"url":"https://side.example/","title":"Side pin","groupId":"pg"}],
               "groups":[{"id":"pg","name":"Parked folder","pinned":true}]}}}
            """u8.ToArray();
        var result = ImportSidebars.Ardia(input);
        Assert.Equal(["Home", "Work", "Side"], result.Spaces.Select(space => space.Name));
        var home = result.Spaces[0];
        Assert.Equal("Default", home.Profile);
        Assert.Equal("house", home.Icon);
        Assert.Equal(SpacePalette.Colour(2), home.Color);
        Assert.Equal(["Mail", "My docs", "Deep", "In top"], home.Tabs.Select(tab => tab.Title));
        Assert.False(home.Tabs[0].PinnedAsRow);
        Assert.Equal("https://mail.example/", home.Tabs[0].PinHome);
        var outer = Assert.Single(home.Groups, group => group.Name == "Reading");
        var inner = Assert.Single(home.Groups, group => group.ParentId == outer.Id);
        Assert.Equal("Deeper", inner.Name);
        Assert.Equal(inner.Id, home.Tabs[2].GroupId);
        Assert.Equal(outer.Id, home.Tabs[3].GroupId);
        var work = result.Spaces[1];
        Assert.Equal("Work", result.ProfileNames![work.Profile]);
        Assert.Equal("briefcase", work.Icon);
        Assert.Equal("https://jira.example/", Assert.Single(work.Tabs).Url);
        var side = result.Spaces[2];
        Assert.Equal("Default", side.Profile);
        Assert.Equal("Parked folder", Assert.Single(side.Groups).Name);
        Assert.Equal("Side pin", Assert.Single(side.Tabs).Title);
        Assert.Equal("Work", Assert.Single(ImportSidebars.Ardia(input, "Profile p-work").Spaces).Name);
        Assert.Throws<InvalidDataException>(() => ImportSidebars.Ardia("{}"u8.ToArray()));
    }

    [Fact]
    public void YabUsesHomeUrlsFolderPathsAndSharedOrSeparateTiles()
    {
        var list = Write("spaces.json", """
            [{"id":"00000000-0000-0000-0000-000000000001","name":"Personal","icon":"🏠"},
             {"id":"aaaa","name":"Work","icon":"terminal","ownSignIns":true,"paint":{"swatch":"coral"}},
             {"id":"../outside","name":"Invalid"}]
            """);
        Write("session.json", """
            {"tabs":[{"pin":"tile","home":"https://mail.example/","url":"https://mail.example/inbox","homeTitle":"Mail"},
              {"kept":true,"home":"https://a.example/","homeTitle":"A","folder":"f2","folderName":"Inner",
                "folderPath":[{"id":"f1","name":"Outer"}]},
              {"kept":true,"url":"https://b.example/","title":"B","name":"Bee"},
              {"url":"https://today.example/","title":"Today"}]}
            """);
        Write("session-AAAA.json", """{"tabs":[{"kept":true,"url":"https://w.example/","title":"W","folder":"f9","folderName":"Tools"}]}""");
        Write("session-" + ImportSidebars.YabShared + ".json", """{"tabs":[{"pin":"tile","url":"https://shared.example/","title":"Shared"}]}""");
        Write("ChromiumProfiles/" + ImportSidebars.YabFirst + "-shared.json", """{"physical":"shared"}""");
        scratch.CreateSubdirectory("Chromium/space-AAAA");

        var own = ImportSidebars.Yab(list);
        Assert.Equal(["Personal", "Work"], own.Spaces.Select(space => space.Name));
        var personal = own.Spaces[0];
        Assert.Equal(["Mail", "A", "Bee"], personal.Tabs.Select(tab => tab.Title));
        Assert.Equal("https://mail.example/", personal.Tabs[0].Url);
        Assert.Equal("house", personal.Icon);
        var inner = Assert.Single(personal.Groups, group => group.Id == personal.Tabs[1].GroupId);
        Assert.Equal("Inner", inner.Name);
        Assert.Equal("Outer", Assert.Single(personal.Groups, group => group.Id == inner.ParentId).Name);
        var work = own.Spaces[1];
        Assert.Equal("terminal", work.Icon);
        Assert.Equal(SpacePalette.Colour(4), work.Color);
        Assert.Equal("Work", own.ProfileNames![work.Profile]);
        Write("settings.json", """{"pins.everySpace":true}""");
        var shared = ImportSidebars.Yab(list);
        Assert.Equal("Shared", Assert.Single(shared.Spaces[0].Tabs, tab => !tab.PinnedAsRow).Title);
        Assert.DoesNotContain(shared.Spaces[1].Tabs, tab => !tab.PinnedAsRow);
        Assert.Equal("Personal", Assert.Single(ImportSidebars.Yab(list, "space-SHARED").Spaces).Name);
        Assert.Equal("Work", Assert.Single(ImportSidebars.Yab(list, "space-AAAA").Spaces).Name);
    }

    private const string ArcData = """
        {"sidebar":{"containers":["id",{"spaces":["first",
           {"title":"Office","containerIDs":["unpinned","today","pinned","rows"],"profile":{"custom":{"directoryBasename":"Profile 2"}}},
           {"title":"Home","profile":{"default":{}},"newContainerIDs":[{"pinned":{}},"rows2"]}],
          "topAppsContainerIDs":[{"default":{}},"tiles",{"custom":{"_0":{"directoryBasename":"Profile 2"}}},"tiles2"],
          "items":["rows",{"id":"rows","childrenIds":["folder","link"]},
           {"id":"folder","title":"Projects","data":{"list":{}},"childrenIds":["folder","link"]},
           {"id":"link","title":"Written name","data":{"tab":{"savedURL":"https://work.example/"}}},
           {"id":"today","childrenIds":["ignored"]},{"id":"ignored","data":{"tab":{"savedURL":"https://ignored.example/"}}},
           {"id":"tiles","childrenIds":["mail"]},{"id":"mail","data":{"tab":{"savedURL":"https://mail.example/"}}},
           {"id":"tiles2","childrenIds":["work"]},{"id":"work","data":{"tab":{"savedURL":"https://office.example/"}}},
           {"id":"rows2","childrenIds":["link","file"]},{"id":"file","data":{"tab":{"savedURL":"file:///local"}}}]}]}}
        """;

    [Fact]
    public void ArcReadsBothContainerLabelsFiltersProfilesAndDoesNotDuplicateReferences()
    {
        var path = Write("StorableSidebar.json", ArcData);
        Write("User Data/Local State", """{"profile":{"info_cache":{"Profile 2":{"name":"  Team  "}}}}""");
        var sidebar = ImportArc.ReadFile(path);
        Assert.Equal(["Office", "Home"], sidebar.Spaces.Select(space => space.Name));
        var work = sidebar.Spaces[0];
        Assert.Equal("Team", sidebar.ProfileNames![work.Profile]);
        Assert.Equal(["https://office.example/", "https://work.example/"], work.Tabs.Select(tab => tab.Url));
        Assert.Equal("Written name", work.Tabs[1].Name);
        Assert.Equal("Projects", Assert.Single(work.Groups).Name);
        Assert.Equal("https://mail.example/", Assert.Single(sidebar.Spaces[1].Tabs).Url);
        Assert.Equal("Office", Assert.Single(ImportArc.Read(Encoding.UTF8.GetBytes(ArcData), "Profile 2")).Name);
    }

    [Fact]
    public void ReimportReusesProfilesAndFoldersAndRespectsPinnedRowPreferences()
    {
        var path = Write("StorableSidebar.json", ArcData);
        var libraries = new Dictionary<string, Library>();
        Library Get(string id) => libraries.TryGetValue(id, out var item) ? item : libraries[id] = new();
        foreach (var rows in new[] { true, false })
        {
            var current = new Workspace { Name = "Existing", Profile = "Default", Tabs = [new Tab { Url = "https://existing.example/" }] };
            var window = new WindowSession { Spaces = [current], SpaceId = current.Id };
            var prefs = new Preferences { ListPins = rows, PinFolders = true, UsesSpaces = true };
            ImportSidebars.SpacesResult Bring() => ImportSidebars.BrowserSpaces(ImportArc.ReadFile(path), window, [], Get, prefs);
            var first = Bring();
            Assert.Equal(2, first.Spaces);
            Assert.Equal(rows ? 3 : 2, first.Pins);
            Assert.Equal(rows ? 0 : 1, first.Tabs);
            var work = Assert.Single(window.Spaces, item => item.Name == "Office");
            Assert.Equal("Profile 2", Get(work.Profile).ProfileLabel);
            var named = Assert.Single(work.Tabs, tab => tab.Name == "Written name");
            Assert.Equal(rows, named.PinnedAsRow);
            var group = Assert.Single(work.Groups);
            Assert.Equal(group.Id, named.GroupId);
            Assert.Equal(rows, group.PinFolder);
            var second = Bring();
            Assert.Equal((0, 0, 0), (second.Spaces, second.Pins, second.Tabs));
            Assert.Single(work.Groups);
            Assert.Equal(2, work.Tabs.Count);
            Assert.Equal(3, window.Spaces.Count);
        }
    }

    [Fact]
    public void ZenMergedIntoAWindowKeepsFolderCollapseAndStaticLabels()
    {
        var file = Write("zen-sessions.json", """
            {"spaces":[{"uuid":"s","name":"Study"}],
             "groups":[{"id":"g","name":"TODO","collapsed":true}],
             "tabs":[{"zenWorkspace":"s","groupId":"g","zenStaticLabel":"Mine","entries":[{"url":"https://learn.example/","title":"Lesson"}]}]}
            """);
        var current = new Workspace();
        var window = new WindowSession { Spaces = [current], SpaceId = current.Id };
        ImportSidebars.BrowserSpaces(new(ImportZen.ReadFile(file)), window, [], _ => new Library(), new Preferences());
        Assert.Equal("Study", Assert.Single(window.Spaces).Name);
        var tab = Assert.Single(current.Tabs);
        Assert.Equal("Mine", tab.Name);
        Assert.Equal("Lesson", tab.Title);
        Assert.True(tab.Waiting);
        Assert.True(Assert.Single(current.Groups).Collapsed);
    }

    [Fact]
    public void ChromiumBookmarksKeepRootOrderNestedFoldersAndConcurrentEdits()
    {
        var path = Write("Bookmarks", """
            {"roots":{
              "synced":{"children":[{"type":"url","name":"Phone","url":"https://phone.test/"}]},
              "other":{"children":[{"type":"url","name":"Other copy","url":"https://home.test/"}]},
              "bookmark_bar":{"children":[
                {"type":"url","name":"Home","url":"https://home.test/"},
                {"type":"folder","name":"Work","children":[{"type":"folder","name":"Articles","children":[
                  {"type":"url","name":"Story","url":"https://user:pw@news.test/1"},
                  {"type":"url","name":"Not a web address","url":"javascript:alert(1)"}]}]},
                {"type":"url","name":"Duplicate","url":"https://home.test/"}]}}}
            """);
        var incoming = ImportFile.BrowserBookmarks(path);
        Assert.Equal(["Home", "Story", "Duplicate", "Other copy", "Phone"], incoming.Select(bookmark => bookmark.Title));
        Assert.Equal(["", "Work / Articles", "", "Other", "Mobile"], incoming.Select(bookmark => bookmark.Folder));
        Assert.Equal("https://news.test/1", incoming[1].Url);
        List<Bookmark> destination = [new Bookmark("Changed while reading", "https://home.test/")];
        Assert.Equal(3, ImportFile.MergeBookmarks(incoming, destination));
        Assert.Equal(0, ImportFile.MergeBookmarks(incoming, destination));
        Assert.Equal("Changed while reading", destination[0].Title);
        Assert.Throws<InvalidDataException>(() => ImportFile.BrowserBookmarks(Write("not-bookmarks.json", "{}")));
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void FirefoxBookmarksUseToolbarMenuOtherAndMobileWithoutTagsOrSeparators(bool wal)
    {
        if (!OperatingSystem.IsWindows()) return;
        var file = Path.Combine(scratch.FullName, "places.sqlite");
        ZenImportTests.WithDatabase(file, """
            CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT);
            CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, parent INTEGER, title TEXT, guid TEXT, fk INTEGER, position INTEGER);
            INSERT INTO moz_places VALUES (1,'https://toolbar.test/'), (2,'https://menu.test/'),
                (3,'https://other.test/'), (4,'https://mobile.test/'), (5,'file:///not-a-web-page'), (6,'https://tags.test/');
            INSERT INTO moz_bookmarks VALUES
                (1,2,0,'Toolbar','toolbar_____',NULL,1),(2,2,0,'Menu','menu________',NULL,0),
                (3,2,0,'Other','unfiled_____',NULL,2),(4,2,0,'Mobile','mobile______',NULL,3),
                (5,2,1,'Tags','tags________',NULL,0),(6,2,1,'News',NULL,NULL,1),(7,2,6,'Daily',NULL,NULL,0),
                (8,1,7,'Headlines',NULL,1,0),(9,1,2,'Menu link',NULL,2,0),
                (10,1,3,'Other link',NULL,3,0),(11,1,4,'Phone link',NULL,4,0),
                (12,1,1,'Invalid',NULL,5,0),(13,1,5,'Bookkeeping',NULL,6,0),(14,3,2,NULL,NULL,NULL,1);
            """, wal, () =>
        {
            var imported = ImportFile.BrowserBookmarks(file);
            Assert.Equal(["Headlines", "Menu link", "Other link", "Phone link"], imported.Select(item => item.Title));
            Assert.Equal(["News / Daily", "", "Other", "Mobile"], imported.Select(item => item.Folder));
        });
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void DiaSQLiteExportKeepsFavoritesNestedGroupsAndMultiplePanesButOmitsDeletedAndLooseTabs(bool wal)
    {
        if (!OperatingSystem.IsWindows()) return;
        var file = Path.Combine(scratch.FullName, "tabs.db");
        ZenImportTests.WithDatabase(file, """
            CREATE TABLE spaces (id TEXT PRIMARY KEY, title TEXT, creation_date TEXT, theme TEXT);
            CREATE TABLE nodes (id INTEGER PRIMARY KEY, kind TEXT, entity_id TEXT, parent_id INTEGER, "order" INTEGER, deleted_at TEXT, space_id TEXT);
            CREATE TABLE tab_groups (id TEXT PRIMARY KEY, title TEXT);
            CREATE TABLE content_panes (id TEXT PRIMARY KEY, custom_title TEXT);
            CREATE TABLE web_contents (id INTEGER PRIMARY KEY, content_pane_id TEXT, url TEXT, title TEXT);
            INSERT INTO spaces VALUES ('work','Work','2026-10-02','neutral'),('home','Home','2026-10-01','yellow');
            INSERT INTO nodes VALUES (1,'pinned_container','pc1',NULL,0,NULL,'home'),(2,'pinned_container','pc2',NULL,1,NULL,'work'),
                (3,'favorites','fav1',NULL,2,NULL,'home'),(4,'tab','t1',3,0,NULL,'home'),(5,'content_pane','p1',4,0,NULL,'home'),
                (6,'tab','t2',1,0,NULL,'home'),(7,'content_pane','p2',6,0,NULL,'home'),(8,'group','g1',1,1,NULL,'home'),
                (9,'tab','t3',8,0,NULL,'home'),(10,'content_pane','p3',9,0,NULL,'home'),(11,'content_pane','p4',9,1,NULL,'home'),
                (12,'group','g2',8,1,NULL,'home'),(13,'tab','t4',12,0,NULL,'home'),(14,'content_pane','p5',13,0,NULL,'home'),
                (15,'tab','t5',1,2,'2026-10-20','home'),(16,'content_pane','p6',15,0,NULL,'home'),
                (17,'tab','t6',2,0,NULL,'work'),(18,'content_pane','p7',17,0,NULL,'work'),
                (19,'window','w1',NULL,3,NULL,'home'),(20,'tab','t7',19,0,NULL,'home'),(21,'content_pane','p8',20,0,NULL,'home');
            INSERT INTO tab_groups VALUES ('g1','Reading'),('g2','Deep');
            INSERT INTO content_panes VALUES ('p1',NULL),('p2','My docs'),('p3',NULL),('p4',NULL),('p5',NULL),('p6',NULL),('p7',NULL),('p8',NULL);
            INSERT INTO web_contents (content_pane_id,url,title) VALUES ('p1','https://mail.example/','Mail'),('p2','https://docs.example/','Docs'),
                ('p3','https://left.example/','Left'),('p4','https://right.example/','Right'),('p5','https://deep.example/','Deep read'),
                ('p6','https://gone.example/','Deleted'),('p7','https://ci.example/','CI'),('p8','https://open.example/','Open');
            """, wal, () =>
        {
            var result = ImportSidebars.Dia(file);
            Assert.Equal(["Home", "Work"], result.Spaces.Select(space => space.Name));
            var home = result.Spaces[0];
            Assert.Equal(SpacePalette.Colour(3), home.Color);
            Assert.Equal(["Mail", "My docs", "Left", "Right", "Deep read"], home.Tabs.Select(tab => tab.Title));
            Assert.False(home.Tabs[0].PinnedAsRow);
            Assert.True(home.Tabs[1].PinnedAsRow);
            var reading = Assert.Single(home.Groups, group => group.Name == "Reading");
            Assert.Equal(reading.Id, home.Tabs[2].GroupId);
            Assert.Equal(reading.Id, home.Tabs[3].GroupId);
            Assert.Equal(reading.Id, Assert.Single(home.Groups, group => group.Name == "Deep").ParentId);
            Assert.Equal("CI", Assert.Single(result.Spaces[1].Tabs).Title);
        });
    }

    [Fact]
    public void NonSQLiteDiaInputIsRejectedWithoutAnyModification()
    {
        if (!OperatingSystem.IsWindows()) return;
        var file = Write("tabs.db", "Not a readable SQLite file");
        var error = Assert.Throws<InvalidDataException>(() => ImportSidebars.Dia(file));
        Assert.Contains("unencrypted SQLite export", error.Message);
        Assert.Equal("Not a readable SQLite file", File.ReadAllText(file));
    }
}
