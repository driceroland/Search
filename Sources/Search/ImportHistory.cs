using System.Globalization;
using System.IO.Compression;
using System.Text.Json;

namespace Search.Core;

/// <summary>History from explicitly chosen browser databases and Search or Safari exports.</summary>
public static class ImportHistory
{
    public const string FileFilter =
        "Browser history files|History;*.db;*.sqlite;*.sqlite3;*.json;*.zip|" +
        "Search or Safari history|*.json;*.zip|Chromium, Firefox, Zen, Safari or Orion|History;*.db;*.sqlite;*.sqlite3";
    public const int BrowserLimit = 3000;
    private static readonly DateTimeOffset WindowsEpoch = new(1601, 1, 1, 0, 0, 0, TimeSpan.Zero);
    private static readonly DateTimeOffset AppleEpoch = new(2001, 1, 1, 0, 0, 0, TimeSpan.Zero);

    public static Visit[] Read(string path, DateTimeOffset? now = null, int limit = BrowserLimit,
        CancellationToken cancellation = default) => ReadMany([path], now, limit, cancellation);

    /// <summary>The native browser limit applies across selected profiles. Export files are imported in full.</summary>
    public static Visit[] ReadMany(IEnumerable<string> paths, DateTimeOffset? now = null, int limit = BrowserLimit,
        CancellationToken cancellation = default)
    {
        cancellation.ThrowIfCancellationRequested();
        var fallback = now ?? DateTimeOffset.UtcNow;
        limit = Math.Clamp(limit, 1, BrowserLimit);
        var browser = new List<Visit>();
        var exported = new List<Visit>();
        var remaining = HistoryExport.MaximumImportBytes;
        var seen = new HashSet<string>(OperatingSystem.IsWindows() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal);

        void Parse(byte[] bytes)
        {
            cancellation.ThrowIfCancellationRequested();
            remaining -= bytes.Length;
            exported.AddRange(HistoryExport.Parse(bytes, fallback));
        }

        foreach (var original in paths)
        {
            cancellation.ThrowIfCancellationRequested();
            var path = Path.GetFullPath(original);
            if (!seen.Add(path)) continue;
            if (Directory.Exists(path))
            {
                if (!ImportFile.Regular(path, directory: true)) throw new InvalidDataException("Choose a local export folder.");
                var found = false;
                var options = new EnumerationOptions
                {
                    RecurseSubdirectories = true, MaxRecursionDepth = 1, IgnoreInaccessible = true,
                    AttributesToSkip = FileAttributes.Hidden | FileAttributes.ReparsePoint | FileAttributes.System
                };
                foreach (var file in Directory.EnumerateFiles(path, "*.json", options).Order(StringComparer.Ordinal))
                {
                    cancellation.ThrowIfCancellationRequested();
                    if (!ExportMember(Path.GetRelativePath(path, file)) || !ImportFile.Regular(file)) continue;
                    byte[] data;
                    try { data = ImportFile.Read(file, remaining); }
                    catch (Exception error) when (error is IOException or UnauthorizedAccessException) { continue; }
                    try { Parse(data); found = true; }
                    catch (Exception error) when (error is JsonException or InvalidDataException) { }
                }
                if (!found) throw new InvalidDataException("This folder contains no Search or Safari history.");
            }
            else if (Path.GetExtension(path).Equals(".json", StringComparison.OrdinalIgnoreCase))
                Parse(ImportFile.Read(path, remaining));
            else if (Path.GetExtension(path).Equals(".zip", StringComparison.OrdinalIgnoreCase))
            {
                // Safari uses localised names for each profile. Identify history by JSON metadata,
                // read only those files and never extract the rest of the archive.
                var data = ImportFile.Read(path, HistoryExport.MaximumImportBytes);
                using var zip = new ZipArchive(new MemoryStream(data, writable: false), ZipArchiveMode.Read);
                if (zip.Entries.Count > 10000) throw new InvalidDataException("This export has too many files.");
                var found = false;
                foreach (var item in zip.Entries.OrderBy(entry => entry.FullName, StringComparer.Ordinal))
                {
                    cancellation.ThrowIfCancellationRequested();
                    if (!ExportMember(item.FullName)) continue;
                    if (item.Length < 0 || item.Length > remaining)
                        throw new InvalidDataException("The history export exceeds 64 MB.");
                    using var stream = item.Open();
                    var bytes = new byte[item.Length];
                    stream.ReadExactly(bytes);
                    if (stream.ReadByte() != -1) throw new InvalidDataException("The history export is damaged.");
                    try { Parse(bytes); found = true; }
                    catch (Exception error) when (error is JsonException or InvalidDataException) { }
                }
                if (!found) throw new InvalidDataException("This ZIP contains no Safari history.");
            }
            else
            {
                var rows = ImportFile.WithDatabase(path, db => Browser(db, fallback, limit, cancellation));
                browser.AddRange(rows);
                if (browser.Count > limit) browser = browser.OrderByDescending(row => row.At).Take(limit).ToList();
            }
        }
        cancellation.ThrowIfCancellationRequested();
        return exported.Concat(browser).OrderByDescending(visit => visit.At).ToArray();
    }

    private static bool ExportMember(string name)
    {
        var parts = name.Replace('\\', '/').Split('/');
        return parts.Length <= 2 && parts.All(p => p.Length != 0 && !p.StartsWith('.') && p != "__MACOSX") &&
            Path.GetExtension(parts[^1]).Equals(".json", StringComparison.OrdinalIgnoreCase);
    }

    private static IReadOnlyList<Visit> Browser(ImportFile.Database db, DateTimeOffset fallback, int limit,
        CancellationToken cancellation)
    {
        var tables = db.Rows("""
            SELECT lower(name) AS name FROM sqlite_master WHERE type = 'table'
            AND lower(name) IN ('urls', 'moz_places', 'history_items', 'history_visits')
            """).Select(row => row["name"]).ToHashSet();
        string query;
        Func<ImportFile.Database.Fields, DateTimeOffset> when;
        if (tables.Contains("urls"))
        {
            query = $"""
                SELECT url AS url, title AS title, visit_count AS visit_count, last_visit_time AS last_visit_time
                FROM urls WHERE hidden = 0 AND visit_count > 0 ORDER BY last_visit_time DESC LIMIT {limit}
                """;
            when = row => Microseconds(row.Integer("last_visit_time"), WindowsEpoch, fallback);
        }
        else if (tables.Contains("moz_places"))
        {
            query = $"""
                SELECT url AS url, title AS title, visit_count AS visit_count, last_visit_date AS last_visit_time
                FROM moz_places WHERE hidden = 0 AND visit_count > 0 AND last_visit_date IS NOT NULL
                ORDER BY last_visit_date DESC LIMIT {limit}
                """;
            when = row => Microseconds(row.Integer("last_visit_time"), DateTimeOffset.UnixEpoch, fallback);
        }
        else if (tables.Contains("history_items"))
        {
            // SQLite returns the accompanying title from the row that supplied MAX(visit_time).
            // Orion mixes numeric seconds and written dates, so order its candidates after conversion.
            query = tables.Contains("history_visits") ? $"""
                SELECT i.url AS url, v.title AS title, i.visit_count AS visit_count, MAX(v.visit_time) AS last_visit_time
                FROM history_items i JOIN history_visits v ON v.history_item = i.id
                GROUP BY i.id ORDER BY last_visit_time DESC LIMIT {limit}
                """ : $"""
                SELECT URL AS url, TITLE AS title, VISIT_COUNT AS visit_count, LAST_VISIT_TIME AS last_visit_time
                FROM history_items ORDER BY ID DESC LIMIT {limit * 4}
                """;
            when = row => WebKitDate(row["last_visit_time"]) ?? DateTimeOffset.MinValue;
        }
        else throw new InvalidDataException("Choose a browser History file, places.sqlite or History.db.");

        var output = new List<Visit>();
        foreach (var row in db.Rows(query))
        {
            cancellation.ThrowIfCancellationRequested();
            if (ImportArc.Page(row["url"]) is not { } address) continue;
            var title = row["title"] ?? "";
            if (title == row["url"]) title = address.AbsoluteUri;
            var count = (int)Math.Clamp(row.Integer("visit_count"), 1, History.MostVisits);
            output.Add(new Visit(title, address.AbsoluteUri, when(row), count));
        }
        return output.OrderByDescending(item => item.At).Take(limit).ToArray();
    }

    private static DateTimeOffset Microseconds(long value, DateTimeOffset epoch, DateTimeOffset fallback)
    {
        if (value <= 0) return fallback;
        var maximum = (DateTimeOffset.MaxValue - epoch).Ticks / 10;
        return epoch.AddTicks(Math.Min(value, maximum) * 10);
    }

    public static DateTimeOffset? WebKitDate(string? written)
    {
        if (double.TryParse(written, NumberStyles.Float, CultureInfo.InvariantCulture, out var seconds))
        {
            if (!double.IsFinite(seconds) || seconds <= 0) return null;
            return seconds >= (DateTimeOffset.MaxValue - AppleEpoch).TotalSeconds
                ? DateTimeOffset.MaxValue : AppleEpoch.AddSeconds(seconds);
        }
        return DateTimeOffset.TryParseExact(written,
            ["yyyy-MM-dd'T'HH:mm:ss.FFFFFFFK", "yyyy-MM-dd HH:mm:ss.FFFFFFFK"], CultureInfo.InvariantCulture,
            DateTimeStyles.AllowWhiteSpaces | DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal,
            out var parsed) ? parsed : null;
    }
}
