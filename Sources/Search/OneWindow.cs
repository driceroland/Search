using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("profiles.oneWindow")]
    public bool ProfilesInOneWindow { get; set; }
    public List<string> OneWindowProfileOrder { get; set; } = [];
}

public sealed partial class WindowSession
{
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public Guid? MergeId { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool Tucked { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public double? Left { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public double? Top { get; set; }

    // Recently closed windows store the front window and its hidden members in one entry.
    public List<WindowSession> MergedWindows { get; set; } = [];
}

public static class OneWindow
{
    public static IEnumerable<WindowSession> Members(WindowSession window)
    {
        yield return window;
        foreach (var member in window.MergedWindows)
            foreach (var record in Members(member))
                yield return record;
    }

    public static IReadOnlyList<WindowSession> Restore(IEnumerable<WindowSession> records, bool enabled,
        Func<string, string>? canonicalProfile = null)
    {
        canonicalProfile ??= profile => profile;
        var windows = records.SelectMany(Members).Select(window => Copy(window)).ToList();
        if (enabled)
            windows = windows.SelectMany(window => Separate(window, canonicalProfile)).ToList();

        foreach (var window in windows.Where(window => !enabled || window.PrivateWindow || window.MergeId == null))
        {
            window.MergeId = null;
            window.Tucked = false;
        }

        foreach (var group in windows.Where(window => window.MergeId != null).GroupBy(window => window.MergeId).ToArray())
        {
            var head = group.FirstOrDefault(window => !window.Tucked) ?? group.First();
            var profiles = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var member in group.OrderByDescending(window => window == head))
            {
                if (!profiles.Add(Profile(member, canonicalProfile)))
                    member.MergeId = null;
                member.Tucked = member.MergeId != null && member != head;
            }
            if (profiles.Count == 1) head.MergeId = null;
        }
        return windows;
    }

    private static WindowSession Copy(WindowSession window) => new()
    {
        Spaces = [.. window.Spaces],
        SpaceId = window.SpaceId,
        Width = window.Width,
        Height = window.Height,
        Left = window.Left,
        Top = window.Top,
        Maximized = window.Maximized,
        PrivateWindow = window.PrivateWindow,
        MovingTab = window.MovingTab,
        Pinless = window.Pinless,
        FreshOnReopen = window.FreshOnReopen,
        MergeId = window.MergeId,
        Tucked = window.Tucked
    };

    private static string Profile(WindowSession window, Func<string, string> canonicalProfile) =>
        canonicalProfile((window.Spaces.Find(space => space.Id == window.SpaceId) ?? window.Spaces.FirstOrDefault())?.Profile
            ?? "Default");

    private static IEnumerable<WindowSession> Separate(WindowSession window, Func<string, string> canonicalProfile)
    {
        if (window.PrivateWindow) return [window];
        var groups = window.Spaces.GroupBy(space => canonicalProfile(space.Profile), StringComparer.OrdinalIgnoreCase).ToArray();
        if (groups.Length < 2) return [window];

        var merge = window.MergeId ?? Guid.NewGuid();
        var profile = Profile(window, canonicalProfile);
        return groups.OrderByDescending(group => group.Key.Equals(profile, StringComparison.OrdinalIgnoreCase))
            .Select(group =>
            {
                var member = Copy(window);
                member.MergeId = merge;
                member.Tucked = window.Tucked || !group.Key.Equals(profile, StringComparison.OrdinalIgnoreCase);
                member.Spaces = group.ToList();
                if (!member.Spaces.Any(space => space.Id == member.SpaceId))
                    member.SpaceId = member.Spaces[0].Id;
                return member;
            });
    }
}
