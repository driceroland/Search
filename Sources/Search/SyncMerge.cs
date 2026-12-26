using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed record SyncEntry(
    [property: JsonPropertyName("v"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string? Value,
    [property: JsonPropertyName("t"), JsonRequired] double Stamp,
    [property: JsonPropertyName("d"), JsonRequired] string Author);

public sealed record SyncFile(
    [property: JsonRequired] int Format,
    [property: JsonRequired] string Device,
    string? Name,
    [property: JsonRequired] string Scope,
    [property: JsonRequired] double Written,
    [property: JsonRequired] Dictionary<string, SyncEntry> Items);

public static class SyncMerge
{
    public const int Format = 1;
    public const int Limit = 32 * 1024 * 1024;
    public const double TombstoneLife = 365 * 24 * 60 * 60;
    private static readonly string[] WholeKinds = ["bm:", "kids:", "pin:", "order:pins:", "title:pin:", "space:", "pinfolder:"];

    internal static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
    };

    public static bool Wins(SyncEntry candidate, SyncEntry held)
    {
        if (candidate.Stamp != held.Stamp) return candidate.Stamp > held.Stamp;
        var author = string.CompareOrdinal(candidate.Author, held.Author);
        if (author != 0) return author > 0;
        if (candidate.Value is null) return held.Value is not null;
        return held.Value is not null && string.CompareOrdinal(candidate.Value, held.Value) > 0;
    }

    public static Dictionary<string, SyncEntry> Merge(IEnumerable<IReadOnlyDictionary<string, SyncEntry>> maps)
    {
        var result = new Dictionary<string, SyncEntry>(StringComparer.Ordinal);
        foreach (var map in maps)
            foreach (var (key, entry) in map)
                if (!result.TryGetValue(key, out var held) || Wins(entry, held)) result[key] = entry;
        return result;
    }

    public static Dictionary<string, SyncEntry> Pass(IReadOnlyDictionary<string, string> current,
        IReadOnlyDictionary<string, SyncEntry>? baseline, IEnumerable<IReadOnlyDictionary<string, SyncEntry>> peers,
        string device, double now, Func<string, string, bool> understood)
    {
        var theirs = Merge(peers);
        var mine = baseline == null
            ? new Dictionary<string, SyncEntry>(StringComparer.Ordinal)
            : new Dictionary<string, SyncEntry>(baseline, StringComparer.Ordinal);
        var lastStamp = mine.Values.Select(entry => entry.Stamp).DefaultIfEmpty().Max();
        var joining = baseline == null && theirs.Count > 0;
        var stamp = joining ? 0 : Math.Max(now, Math.Max(lastStamp + .001, Math.BitIncrement(lastStamp)));
        foreach (var (key, value) in current)
        {
            if (joining && theirs.ContainsKey(key)) continue;
            if (mine.TryGetValue(key, out var held) &&
                (held.Value != null && (Equivalent(value, held.Value) || !understood(key, held.Value)))) continue;
            mine[key] = new(value, stamp, device);
        }

        if (baseline != null)
        {
            var lost = WholeKinds.Where(kind => !current.Keys.Any(key => key.StartsWith(kind, StringComparison.Ordinal)) &&
                baseline.Count(pair => pair.Value.Value != null && pair.Key.StartsWith(kind, StringComparison.Ordinal)) >= 5)
                .ToHashSet(StringComparer.Ordinal);
            if (lost.Contains("pin:")) lost.Add("infolder:");
            if (lost.Contains("pinfolder:")) lost.Add("pinfolders:");
            foreach (var (key, held) in baseline)
                if (held.Value != null && !current.ContainsKey(key) && understood(key, held.Value) &&
                    !lost.Any(kind => key.StartsWith(kind, StringComparison.Ordinal)))
                    mine[key] = new(null, stamp, device);
        }

        var result = Merge([mine, theirs]);
        foreach (var (key, entry) in result.ToArray())
            if (entry.Value == null && entry.Stamp < now - TombstoneLife)
                result.Remove(key);
        return result;
    }

    public static Dictionary<string, string> Live(IReadOnlyDictionary<string, SyncEntry> entries) =>
        entries.Where(pair => pair.Value.Value != null).ToDictionary(pair => pair.Key, pair => pair.Value.Value!, StringComparer.Ordinal);

    public static string Text<T>(T value) => JsonSerializer.Serialize(value, Json);

    internal static bool Equivalent(string first, string second)
    {
        if (first == second) return true;
        try { return JsonNode.DeepEquals(JsonNode.Parse(first), JsonNode.Parse(second)); }
        catch (JsonException) { return false; }
    }

    public static T? Value<T>(string? text) where T : class
    {
        if (text == null) return null;
        try { return JsonSerializer.Deserialize<T>(text, Json); }
        catch (JsonException) { return null; }
    }

    public static SyncFile? Decode(ReadOnlySpan<byte> data, string scope)
    {
        if (data.Length == 0 || data.Length >= Limit) return null;
        try
        {
            var file = JsonSerializer.Deserialize<SyncFile>(data, Json);
            if (file == null || file.Format != Format || file.Scope != scope ||
                !Guid.TryParse(file.Device, out _) || !ValidStamp(file.Written) || file.Items == null)
                return null;
            return file with { Items = ValidEntries(file.Items) };
        }
        catch (JsonException) { return null; }
    }

    internal static Dictionary<string, SyncEntry> ValidEntries(Dictionary<string, SyncEntry> entries) =>
        entries.Where(pair => pair.Value is { } entry && ValidStamp(entry.Stamp) &&
            !string.IsNullOrEmpty(entry.Author)).ToDictionary(pair => pair.Key, pair => pair.Value, StringComparer.Ordinal);

    private static bool ValidStamp(double stamp) => double.IsFinite(stamp) && stamp >= 0 &&
        stamp <= DateTimeOffset.MaxValue.ToUnixTimeSeconds();

    public static byte[] Encode(SyncFile file) => JsonSerializer.SerializeToUtf8Bytes(
        file with { Items = file.Items.OrderBy(pair => pair.Key, StringComparer.Ordinal).ToDictionary() }, Json);

    public static bool Same(IReadOnlyDictionary<string, SyncEntry> first, IReadOnlyDictionary<string, SyncEntry> second) =>
        first.Count == second.Count && first.All(pair => second.TryGetValue(pair.Key, out var value) && pair.Value == value);

    internal static IReadOnlyList<Guid> Order(IEnumerable<Guid> ids, string? text, IEnumerable<Guid> fallback)
    {
        var present = ids.ToHashSet();
        var order = Value<string[]>(text) ?? [];
        return order.Select(id => Guid.TryParse(id, out var parsed) ? parsed : Guid.Empty)
            .Concat(fallback).Concat(present.Order()).Where(present.Remove).ToArray();
    }

    internal static string Id(Guid id) => id.ToString("D").ToUpperInvariant();
    internal static string OrderText(IEnumerable<Guid> ids) => Text(ids.Select(Id).ToArray());
}
