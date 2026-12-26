namespace Search.Core;

public static partial class Player
{
    public static bool HasRoom(Preferences prefs) =>
        prefs.ShowsPlayer && prefs.Layout == TabLayout.Sidebar && !prefs.IconColumn;

    public static bool LeftLongEnough(DateTimeOffset touched, DateTimeOffset? heard, DateTimeOffset now,
        TimeSpan wait, bool memoryPressure = false) =>
        now - touched >= wait && (memoryPressure || heard == null ||
            now - heard >= (wait > TimeSpan.FromHours(2) ? wait : TimeSpan.FromHours(2)));
}

public sealed class PlayerHolds
{
    private readonly Dictionary<Guid, int> counts = [];

    public void Begin(Guid id) => counts[id] = counts.GetValueOrDefault(id) + 1;
    public void End(Guid id)
    {
        if (counts.GetValueOrDefault(id) <= 1) counts.Remove(id);
        else counts[id]--;
    }

    public bool Held(Guid id) => counts.ContainsKey(id);
}

/// Playback and pauses are local to the live window. A saved session contains neither.
public sealed class PlayerStack
{
    private readonly List<Guid> sounding = [];
    private readonly HashSet<Guid> paused = [];
    private readonly HashSet<Guid> pictured = [];
    public PlayerHolds Holds { get; } = new();

    public bool IsPaused(Guid id) => paused.Contains(id);
    public bool IsPictured(Guid id) => pictured.Contains(id);

    public void Heard(Guid id, bool playing)
    {
        if (playing)
        {
            paused.Remove(id);
            if (sounding.Count > 0 && sounding[^1] == id) return;
            sounding.Remove(id);
            sounding.Add(id);
        }
        else if (!IsPaused(id)) sounding.Remove(id);
    }

    public void Pause(Guid id)
    {
        if (sounding.Contains(id)) paused.Add(id);
    }

    public void PutAway(Guid id)
    {
        if (paused.Remove(id)) sounding.Remove(id);
    }

    public void Picture(Guid id, bool showing)
    {
        if (showing) pictured.Add(id);
        else pictured.Remove(id);
    }

    public void Forget(Guid id)
    {
        paused.Remove(id);
        pictured.Remove(id);
        sounding.Remove(id);
    }

    public IReadOnlyList<Tab> Rows(Preferences prefs, IEnumerable<Workspace> spaces, Workspace active, bool isPrivate,
        bool includeActive = false)
    {
        if (sounding.Count == 0 || !Player.HasRoom(prefs)) return [];
        var shown = active.Panes;
        var available = spaces.Where(space => space.Profile == active.Profile)
            .SelectMany(space => space.Tabs)
            .Where(tab => tab.Private == isPrivate && (includeActive || !shown.Contains(tab.Id)))
            .DistinctBy(tab => tab.Id).ToDictionary(tab => tab.Id);
        var rows = new List<Tab>();
        for (var index = sounding.Count - 1; index >= 0; index--)
        {
            var id = sounding[index];
            if (!Holds.Held(id) && !pictured.Contains(id) && available.TryGetValue(id, out var tab))
                rows.Add(tab);
        }
        return rows;
    }
}
