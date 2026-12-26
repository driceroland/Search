using System.Text.Json.Serialization;

namespace Search.Core;

public sealed class ClosedWindows
{
    public sealed record Entry(Guid Id, string Profile, DateTimeOffset At, int TabCount, WindowSession Session);
    public const int Limit = 25;
    public List<Entry> Entries { get; init; } = [];
    [JsonIgnore] public bool Dirty { get; private set; }
    [JsonIgnore] public bool PurgeBackup { get; private set; }

    public void Remember(WindowSession window, string profile, DateTimeOffset? at = null)
    {
        if (window.PrivateWindow) return;
        var snapshot = window.Snapshot();
        var count = OneWindow.Members(snapshot).SelectMany(member => member.Spaces).Sum(space => space.Tabs.Count);
        if (count == 0) return;
        Entries.Insert(0, new(Guid.NewGuid(), profile, at ?? DateTimeOffset.UtcNow, count, snapshot));
        if (Entries.Count > Limit) Entries.RemoveRange(Limit, Entries.Count - Limit);
        Dirty = true;
    }

    public IEnumerable<Entry> All(string profile) =>
        Entries.Where(item => item.Profile == profile).OrderByDescending(item => item.At);

    public WindowSession? Take(Guid id, string profile)
    {
        var entry = Entries.Find(item => item.Id == id && item.Profile == profile);
        if (entry == null) return null;
        Entries.Remove(entry);
        Dirty = true;
        return entry.Session;
    }

    public void Forget(string profile, DateTimeOffset since)
    {
        Entries.RemoveAll(item => item.At >= since &&
            (item.Profile == profile || OneWindow.Members(item.Session).Any(member => member.Spaces.Any(space => space.Profile == profile))));
        Dirty = PurgeBackup = true;
    }

    public void Clear()
    {
        Entries.Clear();
        Dirty = PurgeBackup = true;
    }

    public void Saved() => Dirty = PurgeBackup = false;
}
