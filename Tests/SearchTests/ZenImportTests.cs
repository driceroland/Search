using System.Buffers.Binary;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class ZenImportTests : IDisposable
{
    private readonly DirectoryInfo scratch = Directory.CreateTempSubdirectory("Search-Zen-");
    public void Dispose() => scratch.Delete(recursive: true);

    private string Write(string name, byte[] bytes)
    {
        var path = Path.Combine(scratch.FullName, name);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllBytes(path, bytes);
        return path;
    }

    private static byte[] Pack(string json)
    {
        var bytes = Encoding.UTF8.GetBytes(json);
        using var output = new MemoryStream();
        output.Write("mozLz40\0"u8);
        Span<byte> size = stackalloc byte[4];
        BinaryPrimitives.WriteInt32LittleEndian(size, bytes.Length);
        output.Write(size);
        output.WriteByte((byte)(Math.Min(15, bytes.Length) << 4));
        for (var left = bytes.Length - 15; left >= 0; left -= 255) output.WriteByte((byte)Math.Min(255, left));
        output.Write(bytes);
        return output.ToArray();
    }

    [Fact]
    public void MozillaLiteralsAndOverlappingMatches()
    {
        var text = string.Concat(Enumerable.Repeat("zen spaces ", 100));
        Assert.Equal(text, Encoding.UTF8.GetString(ImportZen.Decode(Pack(text))));
        byte[] stream = [.."mozLz40\0"u8, 17, 0, 0, 0, 0x44, .."abcd"u8, 4, 0, 0x50, .."XYZWV"u8];
        Assert.Equal("abcdabcdabcdXYZWV", Encoding.UTF8.GetString(ImportZen.Decode(stream)));
    }

    [Fact]
    public void RefuseOversizedMalformedTruncatedOrMismatchedBlocks()
    {
        var good = Pack("""{"spaces":[]}""");
        var lying = good.ToArray();
        BinaryPrimitives.WriteInt32LittleEndian(lying.AsSpan(8), int.MaxValue);
        var shortBlock = good.ToArray();
        shortBlock[8] += 4;
        byte[] impossible = [.."mozLz40\0"u8, 7, 0, 0, 0, 0x10, 0x61, 2, 0];
        foreach (var input in new[] { "not a session"u8.ToArray(), "mozLz40\0"u8.ToArray(), good[..^3], lying, shortBlock, impossible })
            Assert.Throws<InvalidDataException>(() => ImportZen.Decode(input));
    }

    private const string Session = """
        {"spaces":[
          {"uuid":"work","name":"Work","icon":"💼","theme":{"rotation":59,"texture":0.4,
            "gradientColors":[{"c":"rgb(240,160,60)"},{"c":[66,133,244],"isPrimary":true},{"c":"#5060af"}]}},
          {"uuid":"play","name":"Weekend","icon":"chrome://browser/skin/zen-icons/selectable/game-controller.svg",
            "theme":{"gradientColors":[{"c":"#D04050","isPrimary":true}]}},
          {"uuid":"other","name":"  "}],
         "folders":[{"id":"a","name":"Research"},{"id":"b","name":"Papers","parentId":"a"},
           {"id":"pair","splitViewGroup":true,"parentId":"a"},{"id":"live","isLiveFolder":true}],
         "groups":[{"id":"reading","name":"Reading","collapsed":true}],
         "tabs":[
          {"zenEssential":true,"entries":[{"url":"https://mail.example/","title":"Mail"}]},
          {"zenEssential":"true","entries":[{"url":"https://calendar.example/"}]},
          {"zenEssential":1,"entries":[{"url":"https://mail.example/"}]},
          {"zenWorkspace":"work","pinned":true,"zenStaticLabel":"My docs","entries":[{"url":"https://docs.example/now"}],
            "_zenPinnedInitialState":{"entry":{"url":"https://user:secret@docs.example/home","title":"Docs"}}},
          {"zenWorkspace":"work","pinned":true,"groupId":"b","entries":[{"url":"https://paper-one.example/"}]},
          {"zenWorkspace":"work","pinned":true,"groupId":"a","entries":[{"url":"https://notes.example/"}]},
          {"zenWorkspace":"work","pinned":true,"groupId":"pair","entries":[{"url":"https://left.example/"}]},
          {"zenWorkspace":"work","pinned":true,"groupId":"b","entries":[{"url":"https://paper-two.example/"}]},
          {"zenWorkspace":"work","pinned":true,"groupId":"live","entries":[{"url":"https://feed-item.example/"}]},
          {"zenWorkspace":"play","pinned":true,"entries":[{"url":"https://game.example/"}]},
          {"zenWorkspace":"play","pinned":true,"entries":[{"url":"javascript:alert(1)"}]},
          {"zenWorkspace":"play","pinned":true,"zenIsGlance":true,"entries":[{"url":"https://glance.example/"}]},
          {"zenWorkspace":"gone","pinned":true,"entries":[{"url":"https://nowhere.example/"}]},
          {"zenWorkspace":"work","groupId":"reading","index":1,
            "entries":[{"url":"https://open.example/"},{"url":"https://old.example/"}]}]}
        """;

    [Fact]
    public void ZenRetainsEssentialOrderFoldersPinnedHomesStaticLabelsAndCurrentOpenEntries()
    {
        var spaces = ImportZen.Read(Pack(Session));
        Assert.Equal(["Work", "Weekend", "Space"], spaces.Select(space => space.Name));
        var work = spaces[0];
        Assert.Equal("briefcase", work.Icon);
        Assert.Equal(["#4285F4", "#F0A03C", "#5060AF"], work.Gradient!.Colours);
        Assert.True(work.Gradient.Grain);
        Assert.Equal(59, work.Gradient.Angle);
        foreach (var space in spaces)
        {
            var tiles = space.Tabs.Where(tab => tab.Pinned && !tab.PinnedAsRow);
            Assert.Equal(["https://mail.example/", "https://calendar.example/"], tiles.Select(tab => tab.PinHome));
        }
        var rows = work.Tabs.Where(tab => tab.PinnedAsRow).ToArray();
        Assert.Equal(6, rows.Length);
        Assert.Equal("https://docs.example/home", rows[0].Url);
        Assert.Equal(rows[0].Url, rows[0].PinHome);
        Assert.Equal("My docs", rows[0].Name);
        var outer = Assert.Single(work.Groups, group => group.Name == "Research");
        Assert.True(outer.PinFolder);
        var inner = Assert.Single(work.Groups, group => group.ParentId == outer.Id);
        Assert.Equal("Papers", inner.Name);
        Assert.Equal(2, rows.Count(tab => tab.GroupId == inner.Id));
        Assert.Equal(["https://notes.example/", "https://left.example/"], rows.Where(tab => tab.GroupId == outer.Id).Select(tab => tab.Url));
        Assert.Equal("https://nowhere.example/", rows[^1].Url);
        var page = Assert.Single(work.Tabs, tab => !tab.IsPin);
        Assert.Equal("https://open.example/", page.Url);
        Assert.True(Assert.Single(work.Groups, group => group.Id == page.GroupId).Collapsed);
        Assert.Equal("gamecontroller", spaces[1].Icon);
        Assert.Equal(SpacePalette.Colour(4), spaces[1].Color);
        Assert.Null(spaces[1].Gradient);
        Assert.Single(spaces[1].Tabs, tab => tab.PinnedAsRow);
        Assert.DoesNotContain(spaces[2].Tabs, tab => tab.PinnedAsRow);
    }

    [Fact]
    public void SplitFolderCyclesCannotLosePinsOrLoop()
    {
        var source = Pack("""
            {"spaces":[{"uuid":"s"}],"folders":[{"id":"a","splitViewGroup":true,"parentId":"a"},
              {"id":"b","splitViewGroup":true,"parentId":"c"},{"id":"c","splitViewGroup":true,"parentId":"b"}],
             "tabs":[{"pinned":true,"groupId":"a","entries":[{"url":"https://self.example/"}]},
             {"pinned":true,"groupId":"b","entries":[{"url":"https://pair.example/"}]}]}
            """);
        var space = Assert.Single(ImportZen.Read(source));
        Assert.Equal(["https://self.example/", "https://pair.example/"], space.Tabs.Select(tab => tab.Url));
        Assert.Empty(space.Groups);
    }

    [Fact]
    public void TornPrimaryRecoversCleanThenDatedCopiesInReverseOrder()
    {
        var main = Write("zen-sessions.jsonlz4", "mozLz40\0garbage"u8.ToArray());
        var clean = Write("zen-sessions-backup/clean.jsonlz4", Pack(Session));
        Write("zen-sessions-backup/zen-sessions-2025.jsonlz4", Pack("""{"spaces":[{"uuid":"s","name":"Old"}]}"""));
        Write("zen-sessions-backup/zen-sessions-2026.jsonlz4", Pack("""{"spaces":[{"uuid":"s","name":"New"}]}"""));
        Assert.Equal(3, ImportZen.ReadFile(main).Count);
        File.Delete(clean);
        Assert.Equal("New", Assert.Single(ImportZen.ReadProfile(scratch.FullName)).Name);
    }

    [Fact]
    public void ARedirectedProfileFileIsNeverRead()
    {
        var outside = Write("other.jsonlz4", Pack(Session));
        var dir = scratch.CreateSubdirectory("one");
        var link = Path.Combine(dir.FullName, "zen-sessions.jsonlz4");
        try { File.CreateSymbolicLink(link, outside); }
        catch (IOException error) when (OperatingSystem.IsWindows() && (error.HResult & 65535) == 1314)
        {
            // Developer Mode is optional. Still exercise the non-file rejection on a restricted desktop.
            Directory.CreateDirectory(link);
        }
        Assert.Throws<InvalidDataException>(() => ImportZen.ReadProfile(dir.FullName));
        Assert.Throws<InvalidDataException>(() => ImportFile.Read(link));
        Assert.Throws<InvalidDataException>(() => ImportFile.Read(outside, 20));
    }

    [Fact]
    public void OldSessionJoinsLegacySpaceIdsAndSkipsPrivateTaskbarAndPopupWindows()
    {
        var workspaces = Write("zen-workspaces.json", """
            {"workspaces":[{"uuid":"w","name":"Code","icon":"🛠"},{"uuid":"h","name":"Home"}]}
            """u8.ToArray());
        Write("sessionstore.jsonlz4", Pack("""
            {"windows":[
             {"isPopup":true,"tabs":[{"entries":[{"url":"https://popup.test/"}]}]},
             {"isPrivate":true,"tabs":[{"entries":[{"url":"https://secret.test/"}]}]},
             {"isTaskbarTab":true,"tabs":[{"entries":[{"url":"https://app.test/"}]}]},
             {"tabs":[{"entries":[{"url":"https://github.example/"}],"pinned":true,"zenWorkspace":"w"},
               {"entries":[{"url":"https://chat.example/"}],"pinned":true,"zenEssential":"true"},
               {"entries":[{"url":"https://work.example/"}],"zenWorkspace":"w"},
               {"entries":[{"url":"https://home.example/"}],"attributes":{"zen-workspace-id":"h"}}]}]}
            """));
        var result = ImportZen.ReadFile(workspaces);
        Assert.Equal(["Code", "Home"], result.Select(space => space.Name));
        Assert.Equal("chevron.left.forwardslash.chevron.right", result[0].Icon);
        Assert.Equal(["https://chat.example/", "https://github.example/", "https://work.example/"], result[0].Tabs.Select(tab => tab.Url));
        Assert.Equal(["https://chat.example/", "https://home.example/"], result[1].Tabs.Select(tab => tab.Url));
    }

    [Fact]
    public void DirectLegacyBackupUsesProfileWorkspaceNamesButKeepsTheSelectedSession()
    {
        Write("zen-workspaces.json", """{"workspaces":[{"uuid":"w","name":"Earlier"}]}"""u8.ToArray());
        Write("zen-sessions.jsonlz4", Pack("""{"spaces":[{"uuid":"a","name":"Current"}]}"""));
        var selected = Write("sessionstore-backups/recovery.baklz4", Pack("""
            {"_closedWindows":[{"tabs":[{"zenWorkspace":"w","entries":[{"url":"https://earlier.test/"}]}]}]}
            """));
        var restored = Assert.Single(ImportZen.ReadFile(selected));
        Assert.Equal("Earlier", restored.Name);
        Assert.Equal("https://earlier.test/", Assert.Single(restored.Tabs).Url);
    }

    [Fact]
    public void LastNormalClosedWindowProvidesMissingOpenPagesWithoutImportingPinsTwice()
    {
        Write("zen-sessions.jsonlz4", Pack("""{"spaces":[{"uuid":"a"},{"uuid":"b"}]}"""));
        Write("sessionstore-backups/recovery.jsonlz4", Pack("""
             {"windows":[{"tabs":[]}],"_closedWindows":[
              {"isPrivate":true,"tabs":[{"entries":[{"url":"https://secret.test/"}]}]},
              {"tabs":[{"zenWorkspace":"b","groupId":"r","index":999,"entries":[{"url":"https://b.test/"}]},
                  {"pinned":true,"entries":[{"url":"https://ignored.test/"}]}],"groups":[{"id":"r","collapsed":true}]}]}
             """));
        var result = ImportZen.ReadProfile(scratch.FullName);
        Assert.Empty(result[0].Tabs);
        Assert.Equal("https://b.test/", Assert.Single(result[1].Tabs).Url);
        var group = Assert.Single(result[1].Groups);
        Assert.True(group.Collapsed);
        Assert.Equal("Group 1", group.Name);
    }

    [Theory]
    [InlineData("#4285F4", 1)]
    [InlineData("#808080", 0)]
    [InlineData("#F2D933", 3)]
    [InlineData("#994DE6", 5)]
    [InlineData("#12", 0)]
    public void ThemeUsesNearestSpaceHue(string colour, int expected) => Assert.Equal(expected, ImportZen.Nearest(colour));

    [Fact]
    public void BrokenColorChannelsAreSkippedAndOpenTabsAreBounded()
    {
        var spaces = JsonSerializer.SerializeToUtf8Bytes(new
        {
            spaces = new[] { new { uuid = "s", theme = new
                { gradientColors = new[] { new { c = new[] { 300, 1, 2 } }, new { c = new[] { 50, 93, 150 } } } } } },
            tabs = Enumerable.Range(1, 325).Select(i => new { entries = new[] { new { url = "https://example.test/" + i } } })
        });
        var result = Assert.Single(ImportZen.Read(spaces));
        Assert.Null(result.Gradient);
        Assert.Equal(300, result.Tabs.Count);
        Assert.Equal("https://example.test/300", result.Tabs[^1].Url);
    }

    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
    private static extern int sqlite3_open([MarshalAs(UnmanagedType.LPUTF8Str)] string path, out nint db);
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
    private static extern int sqlite3_exec(nint db, [MarshalAs(UnmanagedType.LPUTF8Str)] string sql,
        nint callback, nint context, nint error);
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
    private static extern int sqlite3_close(nint db);

    internal static void WithDatabase(string path, string sql, bool wal, Action check)
    {
        Assert.Equal(0, sqlite3_open(path, out var database));
        try
        {
            if (wal) Assert.Equal(0, sqlite3_exec(database, "PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0;", 0, 0, 0));
            Assert.Equal(0, sqlite3_exec(database, sql, 0, 0, 0));
            if (wal) Assert.True(new FileInfo(path + "-wal").Length > 0);
            check();
        }
        finally { sqlite3_close(database); }
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void PlacesReadsProfileOrderFoldersAndEssentialsWithAndWithoutPendingWal(bool wal)
    {
        if (!OperatingSystem.IsWindows()) return;
        var path = Path.Combine(scratch.FullName, "places.sqlite");
        WithDatabase(path, """
                CREATE TABLE zen_workspaces (uuid TEXT, name TEXT, icon TEXT, position INTEGER,
                    created_at INTEGER, theme_colors TEXT, theme_rotation REAL, theme_texture REAL);
                CREATE TABLE zen_pins (uuid TEXT, title TEXT, url TEXT, workspace_uuid TEXT, position INTEGER,
                    is_essential INTEGER, is_group INTEGER, folder_parent_uuid TEXT);
                INSERT INTO zen_workspaces VALUES ('b', 'Studies', '🎓', 1, 2, '[{"c":[60,180,110],"isPrimary":true}]', 45, 0);
                INSERT INTO zen_workspaces VALUES ('a', 'Home', '🏠', 0, 1, NULL, NULL, NULL);
                INSERT INTO zen_pins VALUES ('e1', 'Mail', 'https://mail.example/', NULL, 0, 1, 0, NULL);
                INSERT INTO zen_pins VALUES ('f1', 'Courses', NULL, 'b', 1, 0, 1, NULL);
                INSERT INTO zen_pins VALUES ('p1', 'Lecture', 'https://lecture.example/', 'b', 2, 0, 0, 'f1');
                INSERT INTO zen_pins VALUES ('p2', 'Recipes', 'https://recipes.example/', 'a', 3, 0, 0, NULL);
                INSERT INTO zen_pins VALUES ('p3', 'Bad', 'file:///local', 'a', 4, 0, 0, NULL);
                """, wal, () =>
        {
            Write("sessionstore.jsonlz4", Pack("""
                {"windows":[{"tabs":[{"zenWorkspace":"b","entries":[{"url":"https://reading.example/"}]}]}]}
                """));
            var spaces = ImportZen.ReadFile(path);
            Assert.Equal(["Home", "Studies"], spaces.Select(space => space.Name));
            Assert.Equal("graduationcap", spaces[1].Icon);
            Assert.Equal(SpacePalette.Colour(2), spaces[1].Color);
            Assert.Equal(["Mail", "Recipes"], spaces[0].Tabs.Select(tab => tab.Title));
            var group = Assert.Single(spaces[1].Groups);
            Assert.Equal("Courses", group.Name);
            Assert.Equal(group.Id, Assert.Single(spaces[1].Tabs, tab => tab.PinnedAsRow).GroupId);
            Assert.Equal("https://reading.example/", Assert.Single(spaces[1].Tabs, tab => !tab.IsPin).Url);
        });
    }
}
