using System.Windows.Threading;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed class FolderSync
{
    private const string EnrollmentFile = "folder-sync-enrollment";
    private readonly App app;
    private readonly Store store;
    private readonly DispatcherTimer poll;
    private readonly DispatcherTimer pending;
    private readonly SemaphoreSlim operation = new(1, 1);
    private CancellationTokenSource active = new();
    private SyncFolder? sync;
    private FileSystemWatcher? watcher;
    private bool stopped;
    private bool restoreWithoutSession;
    private readonly HashSet<string> restoredScopes = new(StringComparer.Ordinal);
    private bool applying;
    private int configurationVersion;

    internal FolderSync(App app)
    {
        this.app = app;
        store = new Store(app.DataPath);
        poll = new DispatcherTimer(DispatcherPriority.Background, app.Dispatcher) { Interval = TimeSpan.FromSeconds(30) };
        poll.Tick += async (_, _) => await AutomaticPassAsync();
        pending = new DispatcherTimer(DispatcherPriority.Background, app.Dispatcher) { Interval = TimeSpan.FromSeconds(2) };
        pending.Tick += async (_, _) =>
        {
            pending.Stop();
            await AutomaticPassAsync();
        };
    }

    internal string? Folder => sync?.Folder;
    internal bool Enabled => sync != null;
    internal string? Problem { get; private set; }
    internal DateTimeOffset? LastSynced { get; private set; }
    internal IReadOnlyList<string> Others { get; private set; } = [];
    internal event Action? Changed;

    internal string Summary
    {
        get
        {
            if (Folder == null) return Problem ?? "";
            if (Problem != null) return $"{Folder} · {Problem}";
            if (LastSynced == null) return Folder;
            var peers = Others.Count == 0 ? "No other device yet" : string.Join(", ", Others);
            return $"{Folder} · {peers} · {LastSynced.Value.LocalDateTime:g}";
        }
    }

    internal void Start()
    {
        if (stopped || sync != null) return;
        try
        {
            if (store.Read<SyncEnrollment?>(EnrollmentFile, () => null) is not { Folder.Length: > 0 } enrollment ||
                enrollment.Device == Guid.Empty || !Path.IsPathFullyQualified(enrollment.Folder)) return;
            if (!SyncFolder.IsLocalEnrollment(enrollment, app.DataPath))
            {
                Problem = "Choose a sync folder for this device.";
                Changed?.Invoke();
                return;
            }
            sync = new SyncFolder(app.DataPath, enrollment);
            restoreWithoutSession = !app.Prefs.RestoreSession;
            poll.Start();
            Schedule();
            Changed?.Invoke();
        }
        catch (Exception error) when (StorageError(error))
        {
            Problem = "Search couldn't open the saved sync folder.";
            Changed?.Invoke();
        }
    }

    internal void Schedule()
    {
        if (sync == null || stopped || applying) return;
        pending.Stop();
        pending.Start();
    }

    internal void Stop()
    {
        stopped = true;
        configurationVersion++;
        pending.Stop();
        poll.Stop();
        StopWatching();
        active.Cancel();
    }

    internal async Task<bool> ChooseFolderAsync(Window owner)
    {
        var picker = new OpenFolderDialog { Title = "Choose a shared folder for Search Sync" };
        if (Folder != null && Directory.Exists(Folder)) picker.InitialDirectory = Folder;
        return picker.ShowDialog(owner) == true && await EnableAsync(picker.FolderName);
    }

    internal async Task<bool> EnableAsync(string folder)
    {
        var started = ++configurationVersion;
        await operation.WaitAsync();
        try
        {
            if (stopped || started != configurationVersion) return false;
            var enrollment = await Task.Run(() => SyncFolder.Join(folder, app.DataPath));
            if (stopped || started != configurationVersion) return false;
            if (sync != null && string.Equals(sync.Folder, enrollment.Folder, StringComparison.OrdinalIgnoreCase))
                return await RunAsync();
            var target = new SyncFolder(app.DataPath, enrollment);
            await Task.Run(target.CheckWritable);
            if (stopped || started != configurationVersion) return false;
            var previous = sync;
            store.Write(EnrollmentFile, enrollment, keepBackup: false);
            RestartCancellation();
            StopWatching();
            sync = target;
            restoreWithoutSession = false;
            Problem = null;
            LastSynced = null;
            Others = [];
            poll.Start();
            Changed?.Invoke();
            var success = await RunAsync();
            if (previous != null)
            {
                try { await Task.Run(previous.Leave); }
                catch (Exception error) when (StorageError(error))
                {
                    if (!stopped)
                    {
                        Problem = "Some copies remain in the previous sync folder.";
                        Changed?.Invoke();
                    }
                    return false;
                }
            }
            return success;
        }
        catch (Exception error) when (StorageError(error))
        {
            Problem = "Search couldn't use that folder for sync.";
            Changed?.Invoke();
            return false;
        }
        finally { operation.Release(); }
    }

    internal async Task<bool> DisableAsync()
    {
        configurationVersion++;
        active.Cancel();
        pending.Stop();
        await operation.WaitAsync();
        try
        {
            if (stopped) return false;
            if (sync == null) return true;
            var previous = sync;
            try { store.Write<SyncEnrollment?>(EnrollmentFile, null, keepBackup: false); }
            catch (Exception error) when (StorageError(error))
            {
                RestartCancellation();
                Problem = "Search couldn't save the change to its sync settings.";
                Changed?.Invoke();
                return false;
            }
            sync = null;
            poll.Stop();
            StopWatching();
            Problem = null;
            LastSynced = null;
            Others = [];
            try { await Task.Run(previous.Leave); }
            catch (Exception error) when (StorageError(error))
            {
                Problem = "Sync is off. Some of this device's copies remain in the folder.";
            }
            Changed?.Invoke();
            return Problem == null;
        }
        finally { operation.Release(); }
    }

    internal async Task<bool> SyncNowAsync()
    {
        if (stopped || sync == null) return false;
        await operation.WaitAsync();
        try { return await RunAsync(); }
        finally { operation.Release(); }
    }

    private async Task AutomaticPassAsync()
    {
        if (stopped || sync == null || !operation.Wait(0)) return;
        try { await RunAsync(); }
        finally { operation.Release(); }
    }

    private async Task<bool> RunAsync()
    {
        if (stopped || sync is not { } target || active.IsCancellationRequested) return false;
        pending.Stop();
        var token = active.Token;
        var profiles = app.FolderSyncProfiles();
        var peers = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var failed = false;
        foreach (var (scope, profile) in profiles)
        {
            if (token.IsCancellationRequested) return false;
            try
            {
                var read = await Task.Run(() => target.Read(scope, token), token);
                token.ThrowIfCancellationRequested();
                if (profile != null && !app.FolderSyncProfiles().ContainsKey(scope)) continue;
                applying = true;
                Dictionary<string, SyncEntry> merged;
                double now;
                try
                {
                    if (restoreWithoutSession && profile != null && read.State is { } prior && restoredScopes.Add(scope))
                        app.RestoreFolderSyncSpaces(profile, read.Agreed, prior.Items);
                    var current = app.FolderSyncItems(profile, read.Agreed, out var includesSpaces);
                    now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000d;
                    merged = SyncMerge.Pass(current, read.State?.Items, read.Peers.Select(file => file.Items),
                        target.Device, now, (key, text) => profile == null ? key.StartsWith("set:", StringComparison.Ordinal) &&
                            SyncItems.Understood(key, text) : (includesSpaces || !SyncItems.IsSpaceItem(key)) &&
                            !key.StartsWith("set:", StringComparison.Ordinal) && SyncItems.Understood(key, text));
                    var changed = app.ApplyFolderSyncItems(profile, SyncMerge.Live(merged), merged);
                    if (changed || read.State == null || !SyncMerge.Same(read.State.Items, merged))
                        app.SaveFolderSyncChanges();
                }
                finally { applying = false; }
                await Task.Run(() => target.Publish(read, merged, now, token), token);
                foreach (var peer in read.Peers)
                {
                    var name = new string((peer.Name ?? "").Where(character => !char.IsControl(character)).Take(80).ToArray()).Trim();
                    peers[peer.Device] = name.Length == 0 ? $"Device {peer.Device[..8]}" : name;
                }
            }
            catch (OperationCanceledException) when (token.IsCancellationRequested) { return false; }
            catch (Exception error) when (StorageError(error))
            {
                if (token.IsCancellationRequested) return false;
                failed = true;
                Problem = error is not IOException io || io.GetType() != typeof(IOException)
                    ? "Search couldn't read or write the sync folder." : io.Message;
            }
        }
        if (token.IsCancellationRequested) return false;
        Others = peers.Values.OrderBy(name => name, StringComparer.CurrentCultureIgnoreCase).ToArray();
        if (!failed)
        {
            restoreWithoutSession = false;
            Problem = null;
            LastSynced = DateTimeOffset.Now;
        }
        Watch(target);
        Changed?.Invoke();
        return !failed;
    }

    private void RestartCancellation()
    {
        active.Cancel();
        active.Dispose();
        active = new();
    }

    private void Watch(SyncFolder target)
    {
        if (watcher != null) return;
        var root = Path.Combine(target.Folder, SyncFolder.Inside);
        try
        {
            if (!Directory.Exists(root)) return;
            var next = new FileSystemWatcher(root, "*.json")
            {
                IncludeSubdirectories = true,
                NotifyFilter = NotifyFilters.FileName | NotifyFilters.LastWrite
            };
            void Poke(object? sender, FileSystemEventArgs change)
            {
                if (change.Name != null && Path.GetFileNameWithoutExtension(change.Name)
                    .Equals(target.Device, StringComparison.OrdinalIgnoreCase)) return;
                _ = app.Dispatcher.InvokeAsync(() => { if (sync == target) Schedule(); });
            }
            next.Changed += Poke;
            next.Created += Poke;
            next.Deleted += Poke;
            next.Renamed += (sender, change) => Poke(sender, change);
            next.Error += (sender, error) => _ = app.Dispatcher.InvokeAsync(() =>
            {
                if (sync != target || watcher != next) return;
                StopWatching();
                Schedule();
            });
            watcher = next;
            next.EnableRaisingEvents = true;
        }
        catch (Exception error) when (StorageError(error)) { StopWatching(); }
    }

    private void StopWatching()
    {
        watcher?.Dispose();
        watcher = null;
    }

    private static bool StorageError(Exception error) =>
        error is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException;
}

internal sealed partial class App
{
    private FolderSync? folderSync;
    internal FolderSync FolderSync => folderSync ??= new FolderSync(this);
    internal void StartFolderSync() => FolderSync.Start();
    internal void ScheduleFolderSync() => folderSync?.Schedule();
    internal void StopFolderSync() => folderSync?.Stop();

    internal Dictionary<string, string?> FolderSyncProfiles()
    {
        var profiles = new Dictionary<string, string?>(StringComparer.Ordinal) { [SyncFolder.AppScope] = null };
        profiles[SyncFolder.ProfileScope(SyncFolder.Personal)] = "Default";
        foreach (var profile in FolderSyncWindows().SelectMany(window => window.SpaceRows).Concat(FolderSyncClosed().SelectMany(session => session.Spaces))
            .Select(space => ProfileName(space.Profile)))
            if (profile != "Default" && Guid.TryParseExact(profile[8..], "N", out var id))
                profiles.TryAdd(SyncFolder.ProfileScope(id), profile);
        return profiles;
    }

    private BrowserWindow[] FolderSyncWindows() =>
        windows.Where(window => !window.PrivateWindow && !window.Transient && !window.IsClosed).ToArray();

    private IReadOnlyList<WindowSession> FolderSyncClosed() => FolderSyncWindows().Length == 0 ? closedWindows : [];

    private Workspace[] FolderSyncSpaces(string profile)
    {
        return FolderSyncWindows().SelectMany(window => window.SpaceRows)
            .Concat(FolderSyncClosed().SelectMany(session => session.Spaces))
            .Where(space => ProfileName(space.Profile).Equals(profile, StringComparison.OrdinalIgnoreCase))
            .GroupBy(space => space.Id).Select(rows =>
            {
                var leading = rows.First();
                if (rows.Count() == 1) return leading;
                return new Workspace
                {
                    Id = leading.Id, Name = leading.Name, Profile = leading.Profile, Color = leading.Color, Icon = leading.Icon,
                    Gradient = leading.Gradient, Strength = leading.Strength,
                    Tabs = rows.SelectMany(space => space.Tabs).DistinctBy(tab => tab.Id).ToList(),
                    Groups = rows.SelectMany(space => space.Groups).DistinctBy(group => group.Id).ToList()
                };
            }).ToArray();
    }

    private static void BindFolderSyncHome(string profile, Library library, IReadOnlyList<Workspace> spaces)
    {
        if (spaces.Count == 0 || library.SyncHomeSpace != null) return;
        library.SyncHomeSpace = profile == "Default"
            ? spaces.FirstOrDefault(space => space.Id == SyncFolder.PersonalHome)?.Id ?? spaces[0].Id
            : spaces[0].Id;
    }

    internal Dictionary<string, string> FolderSyncItems(string? profile, IReadOnlyDictionary<string, string> agreed,
        out bool includesSpaces)
    {
        includesSpaces = true;
        if (profile == null) return SyncSettings.Items(Prefs, Library("Default"), agreed);
        var library = Library(profile);
        var spaces = FolderSyncSpaces(profile);
        includesSpaces = spaces.Length > 0;
        BindFolderSyncHome(profile, library, spaces);
        return SyncItems.ProfileItems(spaces, profile, library, agreed);
    }

    internal void RestoreFolderSyncSpaces(string profile, IReadOnlyDictionary<string, string> live,
        IReadOnlyDictionary<string, SyncEntry> merged)
    {
        var spaces = FolderSyncSpaces(profile);
        if (spaces.Length == 0 || spaces.Any(space => space.Tabs.Any(tab => tab.Pinned))) return;
        var library = Library(profile);
        if (profile == "Default" && !spaces.Any(space => space.Id == library.SyncHomeSpace))
            library.SyncHomeSpace = spaces[0].Id;
        ApplyFolderSyncProfileSpaces(profile, library, live, merged, library.SyncSharedPinIds);
    }

    internal bool ApplyFolderSyncItems(string? profile, IReadOnlyDictionary<string, string> live,
        IReadOnlyDictionary<string, SyncEntry> merged)
    {
        if (profile == null)
        {
            if (!SyncSettings.Apply(live, Prefs, Library("Default"))) return false;
            PreferencesChanged();
            return true;
        }
        var library = Library(profile);
        var sharedBefore = library.SyncSharedPinIds;
        var changed = SyncItems.ApplySharedPins(library, live, merged);
        changed |= SyncItems.ApplyBookmarks(library, live, merged);
        changed |= ApplyFolderSyncProfileSpaces(profile, library, live, merged, sharedBefore);
        if (changed)
            foreach (var window in FolderSyncWindows().Where(window => window.SpaceRows.Any(space => ProfileName(space.Profile) == profile)))
                window.RefreshFolderSync();
        return changed;
    }

    private bool ApplyFolderSyncProfileSpaces(string profile, Library library, IReadOnlyDictionary<string, string> live,
        IReadOnlyDictionary<string, SyncEntry> merged, IReadOnlyDictionary<string, Guid>? priorShared)
    {
        var open = FolderSyncWindows().Where(window => window.SpaceRows.Any(space => ProfileName(space.Profile) == profile)).ToArray();
        var closed = FolderSyncClosed().Where(session => session.Spaces.Any(space => ProfileName(space.Profile) == profile)).ToArray();
        var existing = FolderSyncSpaces(profile);
        if (existing.Length == 0) return false;
        var order = SyncItems.SpaceOrder(live, existing.Select(space => SyncItems.WireSpace(space, profile, library)));
        var newSpaces = order.Except(existing.Select(space => SyncItems.WireSpace(space, profile, library))).ToArray();
        var owner = open.FirstOrDefault(window => window == front) ?? open.FirstOrDefault();
        var changed = false;
        var visited = new HashSet<Guid>();
        foreach (var window in open)
            changed |= window.ApplyFolderSyncSpaces(profile, library, live, merged, order, window == owner ? newSpaces : [], priorShared, visited);
        for (var index = 0; index < closed.Length; index++)
            changed |= ApplyFolderSyncSpaces(closed[index], profile, library, live, merged, order,
                index == 0 ? newSpaces : [], priorShared, visited);
        return changed;
    }

    internal static bool ApplyFolderSyncSpaces(WindowSession session, string profile, Library library,
        IReadOnlyDictionary<string, string> live, IReadOnlyDictionary<string, SyncEntry> merged, IReadOnlyList<Guid> order,
        IReadOnlyList<Guid> added, IReadOnlyDictionary<string, Guid>? priorShared, HashSet<Guid> visited)
    {
        var changed = false;
        foreach (var id in added)
        {
            session.Spaces.Add(new Workspace { Id = id, Profile = profile });
            changed = true;
        }
        var local = session.Spaces.Where(space => ProfileName(space.Profile) == profile).ToArray();
        foreach (var space in local)
        {
            var id = SyncItems.WireSpace(space, profile, library);
            var key = "space:" + id.ToString("D").ToUpperInvariant();
            if (merged.TryGetValue(key, out var entry) && entry.Value == null &&
                space.Id != library.SyncHomeSpace && id != SyncFolder.PersonalHome)
            {
                // A remote space deletion must never close this window's work or private tabs.
                if (space.Id != session.SpaceId && session.Spaces.Count > 1 && space.Tabs.Count == 0 &&
                    space.Groups.All(group => group.PinFolder))
                    changed |= session.Spaces.Remove(space);
                else
                    changed |= (library.SyncRetainedSpaces ??= []).Add(space.Id);
                continue;
            }
            if (live.ContainsKey(key) && library.SyncRetainedSpaces?.Remove(space.Id) == true)
                changed = true;
            changed |= SyncItems.ApplySpace(space, id, live);
            changed |= SyncItems.ApplyPins(space, id, live, merged, priorShared, visited.Add(space.Id));
        }
        if (library.SyncRetainedSpaces?.Count == 0) library.SyncRetainedSpaces = null;
        var positions = order.Select((id, index) => (id, index)).ToDictionary(item => item.id, item => item.index);
        var sorted = new Queue<Workspace>(session.Spaces.Where(space => ProfileName(space.Profile) == profile)
            .OrderBy(space => positions.GetValueOrDefault(SyncItems.WireSpace(space, profile, library), int.MaxValue)));
        var spaces = session.Spaces.Select(space => ProfileName(space.Profile) == profile ? sorted.Dequeue() : space).ToList();
        if (!spaces.SequenceEqual(session.Spaces))
        {
            session.Spaces = spaces;
            changed = true;
        }
        return changed;
    }

    internal void SaveFolderSyncChanges()
    {
        if (IsTest) return;
        Save();
        if (dataFailure != null) throw new IOException("Search couldn't save the synced changes locally.");
    }
}

internal sealed partial class BrowserWindow
{
    internal bool ApplyFolderSyncSpaces(string profile, Library library, IReadOnlyDictionary<string, string> live,
        IReadOnlyDictionary<string, SyncEntry> merged, IReadOnlyList<Guid> order, IReadOnlyList<Guid> added,
        IReadOnlyDictionary<string, Guid>? priorShared, HashSet<Guid> visited) =>
        App.ApplyFolderSyncSpaces(browser.Session, profile, library, live, merged, order, added, priorShared, visited);

    internal void RefreshFolderSync()
    {
        RefreshSpaceChrome();
        if (libraryPanel == LibraryPage.Bookmarks) ShowLibrary(LibraryPage.Bookmarks);
    }
}
