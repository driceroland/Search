using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public static class HistoryExport
{
    public const int Version = 1;
    public const string DataType = "history";
    public const int MaximumImportBytes = 64 * 1024 * 1024;

    // Property order matches the sorted keys in Search's v1 JSON documents.
    public sealed record Entry(
        [property: JsonPropertyName("time_usec")] long TimeUsec,
        [property: JsonPropertyName("title")] string Title,
        [property: JsonPropertyName("url")] string Url,
        [property: JsonPropertyName("visits_count")] int VisitsCount);

    public static string FileName(string profile, bool several)
    {
        if (!several) return "Search History.json";
        var safe = new string(profile.Select(c => c < 32 || "<>:\"/\\|?*".Contains(c) ? '-' : c).Take(120).ToArray());
        if (safe.Length > 0 && char.IsHighSurrogate(safe[^1])) safe = safe[..^1];
        return $"Search History ({safe}).json";
    }

    public static long Microseconds(double seconds)
    {
        var micro = Math.Round(seconds * 1_000_000, MidpointRounding.AwayFromZero);
        return double.IsFinite(micro) ? (long)Math.Clamp(micro, -9.2e18, 9.2e18) : 0;
    }

    public static long Microseconds(DateTimeOffset date)
    {
        var ticks = (date - DateTimeOffset.UnixEpoch).Ticks;
        return (ticks + Math.Sign(ticks) * 5L) / 10;
    }

    public static Entry[] Entries(params IEnumerable<Visit>[] histories)
    {
        var pages = new Dictionary<string, Entry>(StringComparer.Ordinal);
        foreach (var history in histories)
        foreach (var visit in history)
        {
            if (History.Kept(visit.Url) is not { } link || visit.Title.Length == 0 && link.AbsolutePath == "/") continue;
            var url = link.AbsoluteUri;
            var title = visit.Title == visit.Url ? url : visit.Title;
            var entry = new Entry(Microseconds(visit.At), title, url, Math.Clamp(visit.Count, 0, History.MostVisits));
            if (pages.TryGetValue(visit.Key, out var previous))
            {
                var latest = entry.TimeUsec >= previous.TimeUsec;
                entry = new Entry(Math.Max(entry.TimeUsec, previous.TimeUsec),
                    latest && title.Length > 0 ? title : previous.Title, latest ? url : previous.Url,
                    Math.Max(previous.VisitsCount, entry.VisitsCount));
            }
            pages[visit.Key] = entry;
        }
        return pages.Values.OrderByDescending(item => item.TimeUsec).ThenBy(item => item.Url, StringComparer.Ordinal).ToArray();
    }

    private static readonly JsonSerializerOptions Options = new() { WriteIndented = true };

    public static byte[] Data(params IEnumerable<Visit>[] histories) => Encode(Entries(histories));

    private static byte[] Encode(Entry[] history) => JsonSerializer.SerializeToUtf8Bytes(
        new { history, metadata = new { data_type = DataType, version = Version } }, Options);

    public static int Write(string path, params IEnumerable<Visit>[] histories)
    {
        var entries = Entries(histories);
        var destination = Path.GetFullPath(path);
        var temp = Path.Combine(Path.GetDirectoryName(destination)!, $".search-history-{Guid.NewGuid():N}.tmp");
        using (var stream = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        {
            try
            {
                stream.Write(Encode(entries));
                stream.Flush(flushToDisk: true);
            }
            catch
            {
                stream.Dispose();
                File.Delete(temp);
                throw;
            }
        }
        try { File.Move(temp, destination, overwrite: true); }
        finally { File.Delete(temp); }
        return entries.Length;
    }

    public static Visit[] Read(string path, DateTimeOffset? now = null) =>
        Parse(ImportFile.Read(path, MaximumImportBytes), now);

    public static Visit[] Parse(ReadOnlyMemory<byte> data, DateTimeOffset? now = null)
    {
        if (data.Length > MaximumImportBytes) throw new InvalidDataException("This history file exceeds 64 MB.");
        if (data.Span.StartsWith(new byte[] { 0xEF, 0xBB, 0xBF })) data = data[3..];
        using var document = JsonDocument.Parse(data);
        var root = document.RootElement;
        if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("metadata", out var metadata) ||
            metadata.ValueKind != JsonValueKind.Object || Text(metadata, "data_type") != DataType ||
            !root.TryGetProperty("history", out var array) || array.ValueKind != JsonValueKind.Array)
            throw new InvalidDataException("Choose a Search or Safari history JSON file.");
        var visits = new List<Visit>();
        var fallback = now ?? DateTimeOffset.UtcNow;
        foreach (var entry in array.EnumerateArray())
        {
            if (entry.ValueKind != JsonValueKind.Object) throw new InvalidDataException("Invalid history entry.");
            if (entry.TryGetProperty("destination_url", out _) ||
                entry.TryGetProperty("latest_visit_was_load_failure", out var failed) && failed.ValueKind == JsonValueKind.True ||
                Text(entry, "url") is not { Length: > 0 } address || History.Kept(address) is not { } page) continue;
            var when = fallback;
            if (entry.TryGetProperty("time_usec", out var value) && value.ValueKind == JsonValueKind.Number &&
                value.TryGetDouble(out var micros) && micros > 0)
            {
                var maximum = (DateTimeOffset.MaxValue - DateTimeOffset.UnixEpoch).Ticks / 10;
                var stamp = value.TryGetInt64(out var exact) ? Math.Min(exact, maximum) :
                    micros >= maximum ? maximum : (long)Math.Round(micros);
                when = DateTimeOffset.UnixEpoch.AddTicks(stamp * 10);
            }
            var count = entry.TryGetProperty("visits_count", out var number) && number.ValueKind == JsonValueKind.Number &&
                number.TryGetDouble(out var n) ? (int)Math.Clamp(n, 1, History.MostVisits) : 1;
            var title = Text(entry, "title") ?? "";
            visits.Add(new Visit(title == address ? page.AbsoluteUri : title, page.AbsoluteUri, when, count));
        }
        return visits.ToArray();

        static string? Text(JsonElement item, string key) => item.TryGetProperty(key, out var field) &&
            field.ValueKind == JsonValueKind.String ? field.GetString() : null;
    }
}
