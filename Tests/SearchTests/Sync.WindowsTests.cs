namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseFolderSync(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Folder sync uses an isolated app and a loopback origin.");
        var root = Path.Combine(Path.GetDirectoryName(Path.GetFullPath(app.DataPath))!,
            "folder-sync-smoke-" + Guid.NewGuid().ToString("N"));
        var shared = Path.Combine(root, "shared");
        var remoteData = Path.Combine(root, "peer");
        var sync = app.FolderSync;
        var library = app.Library("Default");
        var beforeLook = app.Prefs.Look;
        var beforeBookmarks = library.Bookmarks.ToList();
        var beforeFolders = library.BookmarkFolders.ToList();
        var beforeIdentities = library.SyncBookmarkIds;
        var beforeSpace = library.SyncHomeSpace;
        var beforeSharedPins = library.SyncSharedPinIds;
        var beforeLocalSpaces = library.SyncRetainedSpaces;
        Directory.CreateDirectory(shared);
        try
        {
            Check(!sync.Enabled && !await sync.SyncNowAsync() && !Directory.EnumerateFileSystemEntries(shared).Any(),
                "Sync starts off and a pass leaves the folder alone.");
            Check(!await sync.EnableAsync(Path.Combine(root, "missing")) && !sync.Enabled,
                "An unavailable selection does not enable sync or create that folder.");
            var peer = new SyncFolder(remoteData, SyncFolder.Join(shared, remoteData));
            var appScope = SyncFolder.AppScope;
            var personalScope = SyncFolder.ProfileScope(SyncFolder.Personal);
            var remoteLook = beforeLook == Look.Dark ? Look.Light : Look.Dark;
            var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000d;
            peer.Publish(peer.Read(appScope), new Dictionary<string, SyncEntry>
            {
                ["set:look"] = new(SyncMerge.Text(remoteLook.ToString().ToLowerInvariant()), now, peer.Device)
            }, now, token);
            var bookmark = Guid.NewGuid().ToString("D").ToUpperInvariant();
            var remoteAddress = origin + "/folder-sync-bookmark";
            peer.Publish(peer.Read(personalScope), new Dictionary<string, SyncEntry>
            {
                ["bm:" + bookmark] = new(SyncMerge.Text(new { title = "Folder sync bookmark", url = remoteAddress }), now, peer.Device),
                ["kids:root"] = new(SyncMerge.Text(new[] { bookmark }), now, peer.Device)
            }, now, token);
            Check(await sync.EnableAsync(shared) && sync.Enabled && sync.LastSynced != null && sync.Problem == null,
                "Selecting a folder immediately completes a real pass and reports its status.");
            Check(app.Prefs.Look == remoteLook, $"Expected peer appearance {remoteLook}, found {app.Prefs.Look}.");
            Check(library.Bookmarks.Any(site => site.Url == remoteAddress), "Add the remote bookmark on join.");
            Check(beforeBookmarks.All(site => library.Bookmarks.Contains(site)),
                "Joining a peer keeps all previous bookmarks. Missing: " +
                string.Join(", ", beforeBookmarks.Except(library.Bookmarks)));
            Check(sync.Others.Count == 1, "The Settings status reports the peer after reading both of its scopes.");
            var scope = Path.Combine(shared, SyncFolder.Inside, appScope);
            var file = Directory.GetFiles(scope, "*.json").Single(path => !path.EndsWith(peer.Device + ".json", StringComparison.OrdinalIgnoreCase));
            var stable = File.ReadAllBytes(file);
            Check(await sync.SyncNowAsync() && stable.SequenceEqual(File.ReadAllBytes(file)),
                "A pass with no changes keeps the existing serialized snapshot.");

            var snapshot = peer.Read(personalScope);
            var deleted = new Dictionary<string, SyncEntry>(snapshot.Own!.Items)
            {
                ["bm:" + bookmark] = new(null, now + 5, peer.Device)
            };
            peer.Publish(snapshot, deleted, now + 5, token);
            Check(await sync.SyncNowAsync() && library.Bookmarks.All(site => site.Url != remoteAddress),
                "A serialized peer tombstone is applied to the live Windows library.");
            Check(await sync.DisableAsync() && !sync.Enabled && !File.Exists(file) &&
                File.Exists(Path.Combine(scope, peer.Device + ".json")) && app.Prefs.Look == remoteLook,
                "Turning sync off removes this app's copy, keeps the peer's copy, and keeps the local setting.");
        }
        finally
        {
            if (sync.Enabled) await sync.DisableAsync();
            app.Prefs.Look = beforeLook;
            library.Bookmarks = beforeBookmarks;
            library.BookmarkFolders = beforeFolders;
            library.SyncBookmarkIds = beforeIdentities;
            library.SyncHomeSpace = beforeSpace;
            library.SyncSharedPinIds = beforeSharedPins;
            library.SyncRetainedSpaces = beforeLocalSpaces;
            app.PreferencesChanged();
            Directory.Delete(root, recursive: true);
        }
    }
}
