using System.Text;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class SyncTests
{
    private const double Now = 1_800_000_000;

    [Fact]
    public void ConcurrentItemsMergeAndAnEditAfterSeeingTheWinnerBeatsAClockAhead()
    {
        var first = Pass(new() { ["a"] = "original" }, null, "first", Now);
        var second = Pass(new() { ["a"] = "original", ["b"] = "new" }, null, "second", Now + 30, first);
        Assert.Equal("original", second["a"].Value);
        Assert.Equal(0, second["b"].Stamp);
        var left = Pass(new() { ["a"] = "left" }, first, "first", Now + 10);
        var right = Pass(new() { ["a"] = "right", ["b"] = "new" }, second, "second", Now + 11);
        var merged = SyncMerge.Merge([left, right]);
        Assert.True(SyncMerge.Same(merged, SyncMerge.Merge([right, left])));
        Assert.Equal("right", merged["a"].Value);
        Assert.Equal("new", merged["b"].Value);
        var backwards = Pass(new() { ["a"] = "next", ["b"] = "new" }, merged, "first", Now - 60);
        Assert.Equal("next", backwards["a"].Value);
        Assert.True(backwards["a"].Stamp > merged["a"].Stamp);
        Assert.True(SyncMerge.Same(backwards, Pass(SyncMerge.Live(backwards), backwards, "second", Now + 100)));
    }

    [Fact]
    public void DeletesTravelJoiningDoesNotResurrectAndExplicitLaterEditCanRestore()
    {
        var first = Pass(new() { ["a"] = "initial" }, null, "first", Now);
        var deleted = Pass([], first, "first", Now + 1);
        Assert.Null(deleted["a"].Value);
        Assert.Null(Pass(new() { ["a"] = "stale" }, null, "joining", Now + 2, deleted)["a"].Value);
        var restored = Pass(new() { ["a"] = "explicit" }, deleted, "second", Now - 1);
        Assert.Equal("explicit", restored["a"].Value);
        Assert.Empty(Pass([], deleted, "second", Now + SyncMerge.TombstoneLife + 2));
        var tie = new SyncEntry("text", Now, "first");
        Assert.True(SyncMerge.Wins(tie with { Value = null }, tie));
        Assert.True(SyncMerge.Wins(tie with { Author = "second" }, tie with { Value = null }));
    }

    [Fact]
    public void ResetGuardAndUnreadEntriesSurviveWithoutMakingTombstones()
    {
        var baseline = Enumerable.Range(1, 5).ToDictionary(index => $"pin:{index}", _ => new SyncEntry("pin", Now, "device"));
        baseline["infolder:example"] = new("folder", Now, "device");
        baseline["unknown:future"] = new("value", Now, "future");
        var result = SyncMerge.Pass(new Dictionary<string, string> { ["unknown:future"] = "fallback" },
            baseline, [], "device", Now + 1, (key, _) => key != "unknown:future");
        Assert.True(SyncMerge.Same(baseline, result));
        var edited = Pass(new() { ["pin:1"] = "pin" }, baseline, "device", Now + 1);
        Assert.Null(edited["pin:2"].Value);
    }

    [Fact]
    public void SwiftKeysTombstonesAndUnknownKindsRoundTripAndBadFilesAreIgnored()
    {
        const string id = "918E1B80-2F98-4C48-9366-BAC481FEEAA4";
        const string json = """
            {"device":"918E1B80-2F98-4C48-9366-BAC481FEEAA4","format":1,"items":{
            "future:key":{"d":"old","t":17,"v":"[]"},"set:look":{"d":"old","t":18},
            "bad":{"d":"old","t":-1}},"name":"Other device","scope":"app","written":20}
            """;
        var decoded = Assert.IsType<SyncFile>(SyncMerge.Decode(Encoding.UTF8.GetBytes(json), "app"));
        Assert.Equal(id, decoded.Device);
        Assert.Equal("[]", decoded.Items["future:key"].Value);
        Assert.Null(decoded.Items["set:look"].Value);
        Assert.False(decoded.Items.ContainsKey("bad"));
        Assert.True(SyncMerge.Same(decoded.Items, SyncMerge.Decode(SyncMerge.Encode(decoded), "app")!.Items));
        Assert.Null(SyncMerge.Decode(SyncMerge.Encode(decoded), SyncFolder.ProfileScope(SyncFolder.Personal)));
        Assert.Null(SyncMerge.Decode(SyncMerge.Encode(decoded with { Format = 2 }), "app"));
        Assert.Null(SyncMerge.Decode("{"u8, "app"));
    }

    [Fact]
    public void SyncSettingsUseAnAllowlistAndOnlyExplicitSearches()
    {
        var source = new Preferences
        {
            Look = Look.Dark, SiteIcons = true, GlobalPrivacyControl = true, DownloadFolder = @"W:\private",
            SavePasswords = true, Engine = new SearchEngine("Example", "https://example.test/search?q=%s")
        };
        var personal = new Library { SiteSearches = new() { ["docs"] = "https://docs.test/?q=%s" } };
        personal.LearnedSearches.Add(new SearchSite("Private", "private.test", "https://private.test/?q=%s"));
        var live = SyncSettings.Items(source, personal, new Dictionary<string, string>());
        var target = new Preferences { DownloadFolder = @"W:\local", SavePasswords = false };
        var targetLibrary = new Library();
        Assert.True(SyncSettings.Apply(live, target, targetLibrary));
        Assert.Equal(Look.Dark, target.Look);
        Assert.True(target.SiteIcons);
        Assert.True(target.GlobalPrivacyControl);
        Assert.Equal(source.Engine.Template, target.Engine.Template);
        Assert.Equal(personal.SiteSearches["docs"], targetLibrary.SiteSearches["docs"]);
        Assert.Empty(targetLibrary.LearnedSearches);
        Assert.DoesNotContain("private", string.Join(" ", live.Values), StringComparison.Ordinal);
        Assert.Equal(@"W:\local", target.DownloadFolder);
        Assert.False(target.SavePasswords);
        Assert.False(SyncSettings.Apply(live, target, targetLibrary));
    }

    [Fact]
    public void PinsFoldersAndSpaceAppearanceTravelWhileLocalSessionDataStays()
    {
        var outer = new TabGroup { PinFolder = true, Name = "Folder" };
        var feed = new TabGroup { PinFolder = true, Name = "Feed", ParentId = outer.Id, FeedUrl = "https://feed.test/rss" };
        var pin = new Tab
        {
            Pinned = true, Url = "https://visited.test/private", PinHome = "https://pin.test/", Name = "Pinned",
            PinTitle = "Original title", PinnedAsRow = true, GroupId = outer.Id
        };
        var workspace = new Workspace
        {
            Name = "Research", Color = SpacePalette.Colour(2), Strength = SpaceStrength.Bold,
            Gradient = SpaceGradient.From(["#4285F5", "#33A873"]), LandHere = ["https://route.test/"],
            Tabs = [pin, new() { Url = "https://normal.test/" },
                new() { Pinned = true, Private = true, Url = "https://private.test/" },
                new() { Pinned = true, PinHome = "https://user:password@credentials.test/" }],
            Groups = [outer, feed, new() { Name = "A local tab group" }]
        };
        var source = new Library();
        var current = SyncItems.ProfileItems([workspace], "Default", source, new Dictionary<string, string>());
        var text = string.Join(" ", current.Values);
        foreach (var excluded in new[] { "visited.test", "route.test", "normal.test", "private.test", "credentials.test", "A local tab group" })
            Assert.DoesNotContain(excluded, text, StringComparison.Ordinal);
        var targetPin = new Tab { Id = pin.Id, Pinned = true, Url = "https://same-device.test/", PinTitle = "Local title" };
        var regular = new Tab { Url = "https://local.test/" };
        var targetFolder = new TabGroup { Id = outer.Id, PinFolder = true, Collapsed = true };
        var target = new Workspace { Id = workspace.Id, Tabs = [targetPin, regular], Groups = [targetFolder],
            Splits = [[targetPin.Id, regular.Id]], ActiveId = regular.Id };
        var merged = Pass(current, null, "source", Now);
        Assert.True(SyncItems.ApplySpace(target, target.Id, current));
        Assert.True(SyncItems.ApplyPins(target, target.Id, current, merged));
        Assert.Equal(workspace.Name, target.Name);
        Assert.Equal(SpaceStrength.Bold, target.Strength);
        Assert.Equal(workspace.Gradient!.Colours, target.Gradient!.Colours);
        Assert.Equal("https://same-device.test/", targetPin.Url);
        Assert.Equal("Local title", targetPin.PinTitle);
        Assert.Equal(outer.Id, targetPin.GroupId);
        Assert.True(targetFolder.Collapsed);
        Assert.Equal(outer.Id, target.Groups.Single(group => group.Id == feed.Id).ParentId);
        Assert.Equal(regular.Id, target.ActiveId);
        Assert.Equal(2, Assert.Single(target.Splits).Count);
        pin.SetPin(false);
        var edited = Pass(SyncItems.ProfileItems([workspace], "Default", source, current), merged, "source", Now + 1);
        SyncItems.ApplyPins(target, target.Id, SyncMerge.Live(edited), edited);
        Assert.False(targetPin.IsPin);
        Assert.Contains(targetPin, target.Tabs);
        Assert.Equal(2, Assert.Single(target.Splits).Count);
    }

    [Fact]
    public void BookmarkOrphansAndCyclesKeepTheirPagesAndHistoryDoesNotTravel()
    {
        var library = new Library();
        library.Bookmarks = [new Bookmark("Page", "https://bookmark.test/", "Parent" + " / " + "Child")];
        library.History.Add(new Visit("Private history", "https://history.test/", DateTimeOffset.UtcNow));
        var items = SyncItems.ProfileItems([], "Default", library, new Dictionary<string, string>());
        var bookmark = Assert.Single(items, pair => pair.Value.Contains("bookmark.test", StringComparison.Ordinal));
        var folders = items.Where(pair => pair.Key.StartsWith("bm:", StringComparison.Ordinal) && pair.Key != bookmark.Key).ToArray();
        Assert.Equal(2, folders.Length);
        items["kids:root"] = "[]";
        items["kids:" + folders[0].Key[3..]] = SyncMerge.Text(new[] { folders[1].Key[3..] });
        items["kids:" + folders[1].Key[3..]] = SyncMerge.Text(new[] { folders[0].Key[3..], bookmark.Key[3..] });
        var target = new Library();
        var merged = Pass(items, null, "first", Now);
        Assert.True(SyncItems.ApplyBookmarks(target, items, merged));
        Assert.Equal("https://bookmark.test/", Assert.Single(target.Bookmarks).Url);
        Assert.Equal(2, target.BookmarkFolders.Count);
        Assert.Empty(target.History);
        Assert.False(SyncItems.ApplyBookmarks(target, items, merged));
    }

    [Fact]
    public void JoiningAPeerKeepsOmittedFoldersEvenWhenTheChildSortsFirst()
    {
        const string page = "00000000-0000-0000-0000-000000000001";
        const string parent = "00000000-0000-0000-0000-000000000003";
        const string folder = "00000000-0000-0000-0000-000000000002";
        var items = new Dictionary<string, string>
        {
            ["bm:" + parent] = SyncMerge.Text(new { title = "Parent" }),
            ["bm:" + folder] = SyncMerge.Text(new { title = "Child" }),
            ["bm:" + page] = SyncMerge.Text(new { title = "Page", url = "https://bookmark.test/" }),
            ["kids:root"] = "[]",
            ["kids:" + parent] = SyncMerge.Text(new[] { folder }),
            ["kids:" + folder] = SyncMerge.Text(new[] { page })
        };
        var target = new Library();
        var merged = Pass(items, null, "first", Now);
        Assert.True(SyncItems.ApplyBookmarks(target, items, merged));
        Assert.Equal("Parent / Child", Assert.Single(target.Bookmarks).Folder);
        Assert.False(SyncItems.ApplyBookmarks(target, items, merged));
    }

    [Fact]
    public void EditingANativeBookmarkAndRenamingItsFolderKeepTheirSharedIds()
    {
        var library = new Library();
        var parent = Assert.IsType<string>(library.AddBookmarkFolder("Parent"));
        var bookmark = Assert.IsType<Bookmark>(library.AddBookmark("Old", "https://old.test/", parent));
        var before = SyncItems.ProfileItems([], "Default", library, new Dictionary<string, string>());
        var bookmarkKey = Assert.Single(before, pair => pair.Value.Contains("old.test", StringComparison.Ordinal)).Key;
        var folderKey = Assert.Single(before, pair => pair.Value.Contains("Parent", StringComparison.Ordinal)).Key;
        Assert.True(library.EditBookmark(bookmark, "New", "https://new.test/", parent));
        Assert.True(library.RenameBookmarkFolder(parent, "Renamed"));
        var after = SyncItems.ProfileItems([], "Default", library, before);
        Assert.Contains("new.test", after[bookmarkKey], StringComparison.Ordinal);
        Assert.Contains("Renamed", after[folderKey], StringComparison.Ordinal);
        Assert.Equal(before.Keys.Order(), after.Keys.Order());
    }

    [Fact]
    public void TwoDevicesUseRealFilesAndOnlyRemoveTheirOwnSnapshots()
    {
        using var sandbox = new Sandbox();
        var first = sandbox.Device("first");
        var second = sandbox.Device("second");
        var left = Publish(first, SyncFolder.AppScope, new() { ["set:look"] = "\"dark\"" }, Now);
        var right = Publish(second, SyncFolder.AppScope, new() { ["set:look"] = "\"light\"", ["set:spaces"] = "true" }, Now + 1);
        Assert.Equal(left["set:look"], right["set:look"]);
        var merged = Publish(first, SyncFolder.AppScope, SyncMerge.Live(left), Now + 2);
        Assert.Equal("true", merged["set:spaces"].Value);
        var folder = Path.Combine(sandbox.Share, SyncFolder.Inside, SyncFolder.AppScope);
        var ownPath = Path.Combine(folder, first.Device + ".json");
        var ownBytes = File.ReadAllBytes(ownPath);
        Publish(first, SyncFolder.AppScope, SyncMerge.Live(merged), Now + 10);
        Assert.Equal(ownBytes, File.ReadAllBytes(ownPath));
        Assert.Empty(first.Read(SyncFolder.ProfileScope(Guid.NewGuid())).Peers);
        first.Leave();
        Assert.False(File.Exists(ownPath));
        Assert.True(File.Exists(Path.Combine(folder, second.Device + ".json")));
        Assert.Empty(Directory.GetFiles(folder, "*.tmp"));
    }

    [Fact]
    public void TamperedAndUnavailableFoldersNeverOverwriteAnExistingSnapshot()
    {
        using var sandbox = new Sandbox();
        var device = sandbox.Device("device");
        Publish(device, SyncFolder.AppScope, new() { ["set:spaces"] = "true" }, Now);
        var reading = device.Read(SyncFolder.AppScope);
        var path = Path.Combine(sandbox.Share, SyncFolder.Inside, SyncFolder.AppScope, device.Device + ".json");
        File.WriteAllText(path, "changed");
        Assert.Throws<IOException>(() => device.Read(SyncFolder.AppScope));
        Assert.Throws<IOException>(() => device.Publish(reading, new() { ["set:spaces"] = new("false", Now + 1, device.Device) }, Now + 1));
        Assert.Throws<IOException>(device.Leave);
        Assert.Equal("changed", File.ReadAllText(path));
        Directory.Move(sandbox.Share, sandbox.Share + "-offline");
        Assert.Throws<IOException>(() => device.Read(SyncFolder.AppScope));
        Assert.False(Directory.Exists(sandbox.Share));
    }

    [Fact]
    public void CopiedEnrollmentHasNoAuthorityInAnotherDataDirectory()
    {
        using var sandbox = new Sandbox();
        var first = sandbox.Data("first");
        var copied = sandbox.Data("copy");
        var enrollment = SyncFolder.Join(sandbox.Share, first);
        Assert.True(SyncFolder.IsLocalEnrollment(enrollment, first));
        Assert.False(SyncFolder.IsLocalEnrollment(enrollment, copied));
        Assert.Throws<IOException>(() => SyncFolder.Join(sandbox.Share, Path.Combine(sandbox.Share, SyncFolder.Inside)));
    }

    [Fact]
    public void AnInterruptedPublishRetainsTheLocalCheckpointAndRetriesWithoutAFalseEdit()
    {
        using var sandbox = new Sandbox();
        var device = sandbox.Device("device");
        var original = Publish(device, SyncFolder.AppScope, new() { ["set:spaces"] = "false" }, Now);
        var reading = device.Read(SyncFolder.AppScope);
        var next = Pass(new() { ["set:spaces"] = "true" }, original, device.Device, Now + 1);
        Directory.Move(sandbox.Share, sandbox.Share + "-offline");
        Assert.Throws<IOException>(() => device.Publish(reading, next, Now + 1));
        Directory.Move(sandbox.Share + "-offline", sandbox.Share);
        var interrupted = device.Read(SyncFolder.AppScope);
        Assert.True(SyncMerge.Same(next, interrupted.State!.Items));
        Assert.True(SyncMerge.Same(original, interrupted.Own!.Items));
        var retried = Publish(device, SyncFolder.AppScope, new() { ["set:spaces"] = "true" }, Now + 100);
        Assert.True(SyncMerge.Same(next, retried));
        Assert.True(SyncMerge.Same(next, device.Read(SyncFolder.AppScope).Own!.Items));
    }

    private static Dictionary<string, SyncEntry> Pass(Dictionary<string, string> here, Dictionary<string, SyncEntry>? baseline,
        string name, double now, params Dictionary<string, SyncEntry>[] peers) =>
        SyncMerge.Pass(here, baseline, peers, name, now, (_, _) => true);

    private static Dictionary<string, SyncEntry> Publish(SyncFolder device, string scope, Dictionary<string, string> here, double now)
    {
        var reading = device.Read(scope);
        var merged = SyncMerge.Pass(here, reading.State?.Items, reading.Peers.Select(peer => peer.Items),
            device.Device, now, SyncItems.Understood);
        device.Publish(reading, merged, now);
        return merged;
    }

    private sealed class Sandbox : IDisposable
    {
        private readonly string root = Path.Combine(Path.GetTempPath(), "search-folder-sync-" + Guid.NewGuid().ToString("N"));
        public string Share { get; }
        public Sandbox()
        {
            Share = Path.Combine(root, "share");
            Directory.CreateDirectory(Share);
        }

        public SyncFolder Device(string label)
        {
            var data = Data(label);
            return new SyncFolder(data, SyncFolder.Join(Share, data));
        }

        public string Data(string label) => Path.Combine(root, label);

        public void Dispose() => Directory.Delete(root, recursive: true);
    }
}
