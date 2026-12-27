using System.Windows.Threading;

namespace Search.Windows;

internal sealed class Screenshots : IDisposable
{
    private static readonly string[] CapturePrefixes =
    [
        "Screenshot", "Screen Shot", "Capture d’écran", "Capture d'écran", "Bildschirmfoto", "Bildschirmaufnahme",
        "Captura de pantalla", "Schermafbeelding", "Schermopname", "Istantanea schermo", "Screenshot dello schermo",
        "Skärmavbild", "Skärmbild", "Skjermbilde", "Skærmbillede", "Näyttökuva", "Zrzut ekranu", "Captura de Tela",
        "Captura de ecrã", "Снимок экрана", "スクリーンショット", "屏幕截图", "截屏", "螢幕擷取畫面", "螢幕快照", "스크린샷",
    ];

    private readonly Dispatcher dispatcher;
    private readonly Action<string> add;
    private readonly DateTime startedAt = DateTime.UtcNow;
    private readonly HashSet<string> pending = new(StringComparer.OrdinalIgnoreCase);
    private FileSystemWatcher? watch;
    private FileSystemWatcher? parentWatch;
    private bool disposed;

    internal string Folder { get; }
    internal string? WatchError { get; private set; }

    internal Screenshots(string folder, Dispatcher dispatcher, Action<string> add)
    {
        Folder = Path.TrimEndingDirectorySeparator(Path.GetFullPath(folder));
        this.dispatcher = dispatcher;
        this.add = add;
        StartWatching();
    }

    private void StartWatching()
    {
        StopWatching();
        try
        {
            var parent = Path.GetDirectoryName(Folder);
            while (parent is not null && !Directory.Exists(parent)) parent = Path.GetDirectoryName(parent);
            if (parent is not null) WatchParent(parent);
            if (FolderExists()) WatchFiles();
            WatchError = watch is null && parentWatch is null ? $"Can't find {Folder}." : null;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException)
        {
            watch?.Dispose();
            watch = null;
            WatchError = $"Can't watch {Folder}. {error.Message}";
        }
    }

    private bool FolderExists()
    {
        try { return (File.GetAttributes(Folder) & FileAttributes.Directory) != 0; }
        catch (Exception error) when (error is FileNotFoundException or DirectoryNotFoundException) { return false; }
    }

    private void WatchParent(string directory)
    {
        var source = new FileSystemWatcher(directory) { NotifyFilter = NotifyFilters.DirectoryName };
        parentWatch = source;
        bool AffectsFolder(string path) => Folder.Equals(path, StringComparison.OrdinalIgnoreCase) ||
            Folder.StartsWith(Path.TrimEndingDirectorySeparator(path) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase);
        void ParentChanged(bool foundDirectory, bool moved = false) => _ = dispatcher.BeginInvoke(() =>
        {
            if (disposed || parentWatch != source) return;
            var missing = watch is null;
            StartWatching();
            if (missing && foundDirectory && watch is { } ready) CatchFirstFiles(ready, moved);
        });
        source.Created += (_, args) => { if (AffectsFolder(args.FullPath)) ParentChanged(true); };
        source.Deleted += (_, args) => { if (AffectsFolder(args.FullPath)) ParentChanged(false); };
        source.Renamed += (_, args) =>
        {
            if (AffectsFolder(args.FullPath)) ParentChanged(true, moved: true);
            else if (AffectsFolder(args.OldFullPath)) ParentChanged(false);
        };
        source.Error += (_, _) => ParentChanged(false);
        try { source.EnableRaisingEvents = true; }
        catch
        {
            source.Dispose();
            parentWatch = null;
            throw;
        }
    }

    private void WatchFiles()
    {
        var source = new FileSystemWatcher(Folder) { NotifyFilter = NotifyFilters.FileName };
        watch = source;
        void Arrived(string path)
        {
            if (!IsScreenshotName(Path.GetFileName(path))) return;
            _ = dispatcher.BeginInvoke(() =>
            {
                if (!disposed && watch == source) _ = RecordWhenReady(source, path);
            });
        }
        source.Created += (_, args) => Arrived(args.FullPath);
        source.Renamed += (_, args) => Arrived(args.FullPath);
        source.Error += (_, _) => _ = dispatcher.BeginInvoke(() =>
        {
            if (disposed || watch != source) return;
            StartWatching();
        });
        source.EnableRaisingEvents = true;
    }

    // The first capture can create its Screenshots folder and finish before the file watcher starts.
    private void CatchFirstFiles(FileSystemWatcher source, bool moved)
    {
        try
        {
            // Compare timestamps from the same volume. NTFS can stamp both the new directory
            // and its first capture a fraction of a tick before the process clock at startup.
            var created = Directory.GetCreationTimeUtc(Folder);
            // File creation times can lag DateTime.UtcNow by one Windows
            // clock tick. Allow that skew for a directory renamed into place,
            // without importing its older screenshots.
            if (moved) created = startedAt.AddMilliseconds(-16);
            foreach (var path in Directory.EnumerateFiles(Folder))
                if (IsScreenshotName(Path.GetFileName(path)) && File.GetCreationTimeUtc(path) >= created)
                    _ = RecordWhenReady(source, path);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
    }

    private async Task RecordWhenReady(FileSystemWatcher source, string path)
    {
        if (!pending.Add(path)) return;
        try
        {
            for (var attempt = 0; attempt < 20; attempt++)
            {
                await Task.Delay(150);
                if (disposed || !ReferenceEquals(watch, source)) return;
                try
                {
                    if ((File.GetAttributes(path) & (FileAttributes.Directory | FileAttributes.ReparsePoint | FileAttributes.Hidden)) != 0) return;
                    using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
                    if (file.Length == 0) continue;
                    add(path);
                    return;
                }
                catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
            }
        }
        finally
        {
            if (ReferenceEquals(watch, source)) pending.Remove(path);
        }
    }

    internal static bool IsScreenshotName(string name)
    {
        if (Path.GetExtension(name).ToLowerInvariant() is not
            (".png" or ".jpg" or ".jpeg" or ".heic" or ".tiff" or ".tif" or ".gif" or ".pdf" or ".bmp")) return false;
        var stem = Path.GetFileNameWithoutExtension(name);
        foreach (var prefix in CapturePrefixes)
        {
            if (!stem.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) continue;
            var suffix = stem[prefix.Length..].TrimStart();
            if (suffix.Length >= 10 && suffix[4] == '-' && suffix[7] == '-' &&
                Digits(suffix[..4]) && Digits(suffix[5..7]) && Digits(suffix[8..10])) return true;
            if (suffix.Length >= 3 && suffix[0] == '(' && suffix[^1] == ')') suffix = suffix[1..^1];
            if (Digits(suffix)) return true;
        }
        return false;
    }

    private static bool Digits(string text) => text.Length != 0 && text.All(char.IsAsciiDigit);

    internal static Download Record(string path) =>
        new(Path.GetFileName(path), "", path, "Completed", DateTimeOffset.UtcNow) { IsScreenshot = true };

    private void StopWatching()
    {
        watch?.Dispose();
        watch = null;
        parentWatch?.Dispose();
        parentWatch = null;
        pending.Clear();
    }

    public void Dispose()
    {
        disposed = true;
        StopWatching();
    }
}

internal sealed partial class App
{
    internal string? ScreenshotWatchError => screenshots?.WatchError;

    internal string ScreenshotDownloadsFolder(string? folderOverride = null)
    {
        if (IsTest) return Path.Combine(DataPath, "screenshots");
        if (folderOverride is not null && Path.IsPathFullyQualified(folderOverride))
        {
            try { return Path.TrimEndingDirectorySeparator(Path.GetFullPath(folderOverride)); }
            catch (Exception error) when (error is ArgumentException or IOException) { }
        }
        return Path.TrimEndingDirectorySeparator(WindowsFolders.Screenshots);
    }

    private void ConfigureScreenshotDownloads(string? folderOverride = null)
    {
        if (!Prefs.ScreenshotsInDownloads)
        {
            screenshots?.Dispose();
            screenshots = null;
            return;
        }
        var folder = ScreenshotDownloadsFolder(folderOverride);
        if (screenshots is { WatchError: null } current && folder.Equals(current.Folder, StringComparison.OrdinalIgnoreCase)) return;
        screenshots?.Dispose();
        screenshots = new Screenshots(folder, Dispatcher, path =>
        {
            if (front is { PrivateWindow: true } || front?.Active?.Private == true) return;
            var profile = front?.CurrentProfile ?? "Default";
            Loot.Add(Library(profile).Downloads, Screenshots.Record(path));
            Fetches.Refresh(profile);
            Dirty();
        });
    }
}
