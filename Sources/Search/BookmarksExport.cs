using System.Globalization;
using System.IO.Compression;
using System.Text;
using System.Text.Json;

namespace Search.Core;

/// <summary>Profile-specific bookmark exports and recovery copies made immediately before replacement.</summary>
public sealed class BookmarksExport
{
    public const int MaximumCopies = 5;
    private const int ArchiveLimit = 256 * 1024 * 1024;
    private static readonly object ArchiveGate = new();
    private static readonly UTF8Encoding Utf8 = new(false, true);

    public sealed record Copy(string FileName, DateTimeOffset SavedAt);
    public sealed record Import(IReadOnlyList<BookmarkNode> Roots, string Source, int Count, int Dropped);

    // Keep only bookmark state in an archive. Restoring one must never roll back history,
    // settings, downloads, or other information kept alongside bookmarks in a Library.
    private sealed record Snapshot(int Version, string Profile, List<Bookmark> Sites, List<BookmarkFolder> Folders,
        string LastFolder, HashSet<string> Expanded, string? Source);

    private readonly string directory;
    private readonly string prefix;
    private readonly string profile;

    public BookmarksExport(string dataPath, string profile)
    {
        if (profile.Length is 0 or > 120 || profile.Any(c => !char.IsAsciiLetterOrDigit(c) && c is not ('-' or '_')))
            throw new ArgumentException("Invalid bookmark profile.", nameof(profile));
        directory = Path.Combine(Path.GetFullPath(dataPath), "Backups");
        prefix = profile == "Default" ? "bookmarks." : $"bookmarks-{profile}.";
        this.profile = profile;
    }

    public static string FileName(string profileLabel, bool several)
    {
        if (!several) return "Search Bookmarks.html";
        var safe = new string(profileLabel.Select(c => c < 32 || "<>:\"/\\|?*".Contains(c) ? '-' : c).Take(120).ToArray());
        if (safe.Length > 0 && char.IsHighSurrogate(safe[^1])) safe = safe[..^1];
        return $"Search Bookmarks ({safe}).html";
    }

    public static int Write(Library library, string path)
    {
        var bytes = Utf8.GetBytes(library.ExportBookmarks());
        WriteAtomically(Path.GetFullPath(path), bytes, overwrite: true);
        return library.Bookmarks.Count;
    }

    public static string ReplacingDetail(int dropped)
    {
        const string recovery = "This replaces every bookmark and folder in the profile. Search will save a recovery copy first. " +
            "With folder sync on, the change also reaches your other devices.";
        return dropped switch
        {
            <= 0 => recovery,
            1 => recovery + "\n\n1 link in the file isn't a web address and won't be imported.",
            _ => recovery + $"\n\n{dropped:N0} links in the file aren't web addresses and won't be imported."
        };
    }

    private static void WriteAtomically(string path, byte[] contents, bool overwrite)
    {
        var temporary = Path.Combine(Path.GetDirectoryName(path)!, $".search-bookmarks-{Guid.NewGuid():N}.tmp");
        using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        {
            try
            {
                stream.Write(contents);
                stream.Flush(flushToDisk: true);
            }
            catch
            {
                stream.Dispose();
                File.Delete(temporary);
                throw;
            }
        }
        try { File.Move(temporary, path, overwrite); }
        finally { File.Delete(temporary); }
    }

    public static Import Read(string path, CancellationToken cancellation = default, Action<int, int>? progress = null)
    {
        cancellation.ThrowIfCancellationRequested();
        path = Path.TrimEndingDirectorySeparator(Path.GetFullPath(path));
        var roots = new List<BookmarkNode>();
        var remaining = ImportFile.SessionLimit;
        var dropped = 0;
        var found = false;
        void Parse(byte[] bytes)
        {
            cancellation.ThrowIfCancellationRequested();
            remaining -= bytes.Length;
            string html;
            try { html = Utf8.GetString(bytes); }
            catch (DecoderFallbackException) { html = Encoding.Latin1.GetString(bytes); }
            if (!html.Contains("<DL", StringComparison.OrdinalIgnoreCase)) return;
            found = true;
            roots.AddRange(Library.ParseBookmarksHtml(html, out var skipped, cancellation, progress));
            dropped += skipped;
        }

        var source = Path.GetFileNameWithoutExtension(path);
        if (Directory.Exists(path))
        {
            source = Path.GetFileName(path);
            if (!ImportFile.Regular(path, directory: true)) throw new InvalidDataException("Choose a local export folder.");
            var files = new List<string>();
            void Collect(string directory, bool root)
            {
                var options = new EnumerationOptions
                {
                    IgnoreInaccessible = true,
                    AttributesToSkip = FileAttributes.Hidden | FileAttributes.ReparsePoint | FileAttributes.System
                };
                foreach (var item in new DirectoryInfo(directory).EnumerateFileSystemInfos("*", options))
                {
                    cancellation.ThrowIfCancellationRequested();
                    if (item.Name.StartsWith('.')) continue;
                    if (item is DirectoryInfo)
                    {
                        if (root && ImportFile.Regular(item.FullName, directory: true)) Collect(item.FullName, false);
                    }
                    else if (item.Extension.ToLowerInvariant() is ".html" or ".htm")
                    {
                        if (files.Count >= 10000) throw new InvalidDataException("This export has too many files.");
                        files.Add(item.FullName);
                    }
                }
            }
            Collect(path, true);
            foreach (var file in files.OrderBy(name => name.Replace('\\', '/'), StringComparer.Ordinal))
            {
                cancellation.ThrowIfCancellationRequested();
                byte[] bytes;
                try { bytes = ImportFile.Read(file, remaining); }
                catch (Exception error) when (error is IOException or UnauthorizedAccessException) { continue; }
                Parse(bytes);
            }
        }
        else if (Path.GetExtension(path).Equals(".zip", StringComparison.OrdinalIgnoreCase))
        {
            // Safari localises filenames. Its history metadata identifies the source. Never
            // extract members to disk or import history or passwords as part of bookmarks.
            var data = ImportFile.Read(path, ImportFile.SessionLimit);
            using var zip = new ZipArchive(new MemoryStream(data, writable: false), ZipArchiveMode.Read);
            var metadataBudget = ImportFile.SessionLimit;
            if (zip.Entries.Count > 10000) throw new InvalidDataException("This export has too many files.");
            foreach (var member in zip.Entries.OrderBy(entry => entry.FullName, StringComparer.Ordinal))
            {
                cancellation.ThrowIfCancellationRequested();
                var parts = member.FullName.Replace('\\', '/').Split('/');
                if (parts.Length > 2 || parts.Any(part => part.Length == 0 || part.StartsWith('.') || part == "__MACOSX"))
                    continue;
                var extension = Path.GetExtension(member.Name).ToLowerInvariant();
                if (extension == ".json" && metadataBudget >= member.Length)
                {
                    metadataBudget -= (int)member.Length;
                    if (SafariMetadata(member)) source = "Safari";
                    continue;
                }
                if (extension is not (".html" or ".htm")) continue;
                if (member.Length < 0 || member.Length > remaining)
                    throw new InvalidDataException("The bookmarks in this export are too large.");
                using var input = member.Open();
                var bytes = new byte[member.Length];
                input.ReadExactly(bytes);
                if (input.ReadByte() != -1) throw new InvalidDataException("The bookmark export is damaged.");
                Parse(bytes);
            }
        }
        else Parse(ImportFile.Read(path, remaining));
        if (!found) throw new InvalidDataException("Choose a bookmarks HTML file or an export containing bookmarks.");
        cancellation.ThrowIfCancellationRequested();
        var count = roots.Sum(n => n.IsFolder ? n.Descendants().Count(row => row.Site != null) : 1);
        return new Import(roots, source, count, dropped);
    }

    private static bool SafariMetadata(ZipArchiveEntry entry)
    {
        try
        {
            using var stream = entry.Open();
            var bytes = new byte[entry.Length];
            stream.ReadExactly(bytes);
            using var json = JsonDocument.Parse(bytes);
            var top = json.RootElement;
            return ImportArc.Text(ImportArc.Get(top, "metadata"), "data_type") == "history" &&
                ImportArc.Get(top, "history").ValueKind == JsonValueKind.Array;
        }
        catch (Exception error) when (ImportFile.Unreadable(error)) { return false; }
    }

    public int Replace(Library library, Import incoming)
    {
        if (incoming.Roots.Count == 0) return 0;
        lock (ArchiveGate)
        {
            Preserve(library);
            library.AdoptBookmarks(incoming.Roots, incoming.Source);
            return library.Bookmarks.Count;
        }
    }

    public IReadOnlyList<Copy> Copies()
    {
        lock (ArchiveGate) return ListCopies();
    }

    private List<Copy> ListCopies()
    {
        var result = new List<Copy>();
        if (!Directory.Exists(directory)) return result;
        if (!ImportFile.Regular(directory, directory: true))
            throw new InvalidDataException("The bookmark backup folder was redirected.");
        foreach (var path in Directory.EnumerateFiles(directory, prefix + "*.json"))
        {
            var name = Path.GetFileName(path);
            if (!name.StartsWith(prefix, StringComparison.Ordinal) || !name.EndsWith(".json", StringComparison.Ordinal) ||
                name.Length <= prefix.Length + 5 || !ImportFile.Regular(path)) continue;
            var stamp = name.AsSpan(prefix.Length, name.Length - prefix.Length - 5);
            if (long.TryParse(stamp, NumberStyles.None, CultureInfo.InvariantCulture, out var value) &&
                value <= DateTimeOffset.MaxValue.ToUnixTimeMilliseconds())
                result.Add(new Copy(name, DateTimeOffset.FromUnixTimeMilliseconds(value)));
        }
        return result.OrderByDescending(c => c.SavedAt).ToList();
    }

    private void Preserve(Library library)
    {
        if (library.Bookmarks.Count == 0 && library.BookmarkFolders.Count == 0) return;
        var parent = Path.GetDirectoryName(directory)!;
        if (!ImportFile.Regular(parent, directory: true))
            throw new InvalidDataException("The profile data folder is unavailable.");
        Directory.CreateDirectory(directory);
        var copies = ListCopies();
        var stamp = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        if (copies.Count > 0) stamp = Math.Max(stamp, copies[0].SavedAt.ToUnixTimeMilliseconds() + 1);
        if (stamp > DateTimeOffset.MaxValue.ToUnixTimeMilliseconds())
            throw new InvalidDataException("Invalid bookmark backup timestamp.");
        var path = Path.Combine(directory, prefix + stamp.ToString(CultureInfo.InvariantCulture) + ".json");
        var data = JsonSerializer.SerializeToUtf8Bytes(new Snapshot(1, profile, library.Bookmarks,
            library.BookmarkFolders, library.LastBookmarkFolder, library.ExpandedBookmarkFolders, library.BookmarkImportSource));
        if (data.Length > ArchiveLimit) throw new InvalidDataException("The existing bookmarks are too large to back up.");
        WriteAtomically(path, data, overwrite: false);
        foreach (var old in copies.Skip(MaximumCopies - 1)) File.Delete(Path.Combine(directory, old.FileName));
    }

    public int Undo(Library library)
    {
        lock (ArchiveGate)
        {
            var latest = ListCopies().FirstOrDefault() ?? throw new InvalidDataException("No bookmark backups are available.");
            return Restore(library, latest);
        }
    }

    public int Restore(Library library, Copy copy)
    {
        lock (ArchiveGate)
        {
            if (!ListCopies().Contains(copy)) throw new InvalidDataException("This bookmark backup is no longer available.");
            // Read the selected copy first. Saving the current state may retire the oldest copy.
            var data = ImportFile.Read(Path.Combine(directory, copy.FileName), ArchiveLimit);
            Snapshot? saved;
            try { saved = JsonSerializer.Deserialize<Snapshot>(data); }
            catch (JsonException error) { throw new InvalidDataException("This bookmark backup is damaged.", error); }
            if (saved == null || saved.Version != 1 || saved.Profile != profile || saved.Sites == null ||
                saved.Folders == null || saved.Expanded == null || saved.LastFolder == null ||
                saved.Sites.Count + saved.Folders.Count == 0 ||
                saved.Sites.Any(site => site == null || site.Title == null || site.Folder == null ||
                    ImportArc.Page(site.Url) == null) ||
                saved.Folders.Any(f => f == null || string.IsNullOrEmpty(f.Path) || f.Before < 0 || f.Before > saved.Sites.Count))
                throw new InvalidDataException("This bookmark backup is invalid or belongs to another profile.");

            var roots = new Library { Bookmarks = saved.Sites, BookmarkFolders = saved.Folders }.BookmarkTree();
            Preserve(library);
            library.AdoptBookmarks(roots, saved.Source, saved.LastFolder, saved.Expanded);
            return library.Bookmarks.Count;
        }
    }

    public void Forget()
    {
        lock (ArchiveGate)
            foreach (var copy in ListCopies()) File.Delete(Path.Combine(directory, copy.FileName));
    }
}
