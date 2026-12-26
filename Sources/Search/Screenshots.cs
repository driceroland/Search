using System.Windows.Threading;

namespace Search.Windows;

internal sealed class Screenshots : IDisposable
{
    private readonly string folder;
    private readonly Dispatcher dispatcher;
    private readonly Action<string> add;
    private readonly HashSet<string> pending = new(StringComparer.OrdinalIgnoreCase);
    private FileSystemWatcher? watch;
    private bool disposed;

    internal Screenshots(string folder, Dispatcher dispatcher, Action<string> add)
    {
        this.folder = Path.GetFullPath(folder);
        this.dispatcher = dispatcher;
        this.add = add;
        StartWatching();
    }

    private void StartWatching()
    {
        watch?.Dispose();
        watch = null;
        pending.Clear();
        var directory = Directory.Exists(folder) ? folder : Path.GetDirectoryName(folder);
        while (directory is not null && !Directory.Exists(directory)) directory = Path.GetDirectoryName(directory);
        if (directory is null) return;
        var source = new FileSystemWatcher(directory)
        {
            NotifyFilter = NotifyFilters.FileName | NotifyFilters.DirectoryName,
        };
        watch = source;
        var watchingImages = directory.Equals(folder, StringComparison.OrdinalIgnoreCase);
        FileSystemEventHandler arrival = (_, args) =>
        {
            if (watchingImages && !IsImage(args.FullPath)) return;
            _ = dispatcher.BeginInvoke(() =>
            {
                if (disposed || !ReferenceEquals(watch, source)) return;
                if (watchingImages) _ = RecordWhenReady(source, args.FullPath);
                else if (Directory.Exists(folder)) Restart();
            });
        };
        source.Created += arrival;
        source.Renamed += (_, args) => arrival(source, args);
        source.Error += (_, _) => _ = dispatcher.BeginInvoke(() =>
        {
            if (!disposed && ReferenceEquals(watch, source)) Restart();
        });
        try { source.EnableRaisingEvents = true; }
        catch
        {
            source.Dispose();
            watch = null;
            throw;
        }
    }

    private void Restart()
    {
        try { StartWatching(); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException) { }
    }

    private async Task RecordWhenReady(FileSystemWatcher source, string path)
    {
        if (!pending.Add(path)) return;
        try
        {
            for (var attempt = 0; attempt < 8; attempt++)
            {
                await Task.Delay(150);
                if (disposed || !ReferenceEquals(watch, source)) return;
                try
                {
                    if ((File.GetAttributes(path) & (FileAttributes.Directory | FileAttributes.ReparsePoint)) != 0) return;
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

    private static bool IsImage(string path) => Path.GetExtension(path).ToLowerInvariant() is
        ".png" or ".jpg" or ".jpeg" or ".webp";

    public void Dispose()
    {
        disposed = true;
        watch?.Dispose();
        watch = null;
        pending.Clear();
    }
}
