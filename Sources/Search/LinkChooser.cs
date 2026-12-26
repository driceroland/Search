using System.Text.Json.Serialization;

namespace Search.Core;

/// <summary>What the external link chooser lists, remembers and waits for.</summary>
public static partial class LinkChooser
{
    public sealed record Row(Guid Space, string Name, string Symbol, string? Tint, string Profile, string ProfileId, int? Digit);
    public sealed record Choice(
        [property: JsonPropertyName("site")] string Site,
        [property: JsonPropertyName("space")] Guid Space);
    public sealed record Request(Uri Url, string? Sender, int? Pid);

    public static bool ShouldAsk(Uri url, Preferences prefs, IEnumerable<Workspace> spaces) =>
        prefs.AsksSpaceForLinks && prefs.UsesSpaces && url.IsAbsoluteUri && url.Scheme is "http" or "https" &&
        spaces.DistinctBy(space => space.Id).Skip(1).Any();

    // Profiles follow their first occurrence in the Spaces menu. Multiple windows
    // can show one space, which still gets a single digit in the chooser.
    public static List<Row> Rows(IEnumerable<Workspace> spaces, Func<string, string?> profileLabel)
    {
        var rows = new List<Row>();
        foreach (var group in spaces.DistinctBy(item => item.Id).GroupBy(item => item.Profile))
        {
            var profile = profileLabel(group.Key) ?? (group.Key == "Default" ? "Personal" : group.First().Name);
            foreach (var space in group)
            {
                var tint = space.Gradient?.Drawn is { Length: >= 2 } stops ? stops[0].Hex() : space.Color;
                rows.Add(new Row(space.Id, space.Name, space.Icon ?? (space == group.First() ? "house" : "briefcase"),
                    string.IsNullOrEmpty(tint) ? null : tint, profile, group.Key, rows.Count < 10 ? (rows.Count + 1) % 10 : null));
            }
        }
        return rows;
    }

    // Windows virtual keys, independent of the character the current layout types.
    public static int? Digit(int virtualKey) => virtualKey switch
    {
        >= 0x30 and <= 0x39 => virtualKey - 0x30,
        >= 0x60 and <= 0x69 => virtualKey - 0x60,
        _ => null
    };

    public static Row? RowForDigit(int digit, IEnumerable<Row> rows) => rows.FirstOrDefault(row => row.Digit == digit);

    public static int Preselected(string? site, IReadOnlyList<Row> rows, IEnumerable<Choice> memory, Guid? front)
    {
        var last = memory.FirstOrDefault(choice => choice.Site == site)?.Space;
        var fallback = 0;
        for (var index = 0; index < rows.Count; index++)
        {
            if (rows[index].Space == last) return index;
            if (rows[index].Space == front) fallback = index;
        }
        return fallback;
    }

    public static List<Choice> Remembered(IEnumerable<Choice> memory, string site, Guid space) =>
        memory.Where(choice => choice.Site != site).Prepend(new Choice(site, space)).Take(MemorySize).ToList();

    public static List<Choice> Pruned(IEnumerable<Choice> memory, IEnumerable<Guid> known)
    {
        var ids = known.ToHashSet();
        return memory.Where(choice => ids.Contains(choice.Space)).ToList();
    }

    public static List<Choice> Cleared(IEnumerable<Choice> memory, IEnumerable<Guid> spaces)
    {
        var ids = spaces.ToHashSet();
        return memory.Where(choice => !ids.Contains(choice.Space)).ToList();
    }

    public static string Title(string? sender) => sender == null ? "Open a link" : $"Open a link from {sender}";

    public sealed class Queue
    {
        private readonly Queue<Request> waiting = new();
        public Request? Current => waiting.TryPeek(out var item) ? item : null;
        public int Behind => Math.Max(waiting.Count - 1, 0);
        public void Add(Uri url, string? sender = null, int? pid = null) => waiting.Enqueue(new(url, sender, pid));
        public void FinishCurrent() => waiting.TryDequeue(out _);
    }
}
