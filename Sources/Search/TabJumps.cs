namespace Search.Core;

/// <summary>A bounded, per-window trail. Only explicitly visiting a different row branches the trail.</summary>
public sealed partial class TabJumps
{
    private readonly List<Guid> trail = [];
    public IReadOnlyList<Guid> Trail => trail;
    public int Index { get; private set; } = -1;

    public void Visit(Guid id)
    {
        if (Index >= 0 && trail[Index] == id) return;
        trail.RemoveRange(Index + 1, trail.Count - Index - 1);
        trail.Remove(id);
        trail.Add(id);
        if (trail.Count > Limit) trail.RemoveAt(0);
        Index = trail.Count - 1;
    }

    public Guid? Step(bool back, Func<Guid, bool> usable)
    {
        var direction = back ? -1 : 1;
        for (var i = Index + direction; i >= 0 && i < trail.Count; i += direction)
        {
            if (!usable(trail[i])) continue;
            Index = i;
            return trail[i];
        }
        return null;
    }
}

public sealed partial class Browser
{
    private readonly TabJumps visited = new();

    public void VisitActiveRow()
    {
        var id = Space.Panes.FirstOrDefault();
        if (id != Guid.Empty) visited.Visit(id);
        Switcher.Visit(id == Guid.Empty ? null : id);
    }

    public Tab? VisitedTab(bool back)
    {
        VisitActiveRow();
        var hidden = Space.Splits.SelectMany(split => split.Skip(1)).ToHashSet();
        var rows = Space.Tabs.Where(tab => !hidden.Contains(tab.Id)).ToDictionary(tab => tab.Id);
        if (visited.Step(back, rows.ContainsKey) is not { } id) return null;
        var panes = Space.Splits.Find(split => split.FirstOrDefault() == id);
        return panes == null ? rows[id] : Space.Tabs.Where(tab => panes.Contains(tab.Id)).MaxBy(tab => tab.LastUsed);
    }

    public readonly record struct NumberTarget(Guid Id, Tab Page, bool Folded = false);

    public IReadOnlyList<NumberTarget> NumberedTabs(Func<Tab, bool>? asleep = null)
    {
        var hidden = Space.Splits.SelectMany(split => split.Skip(1)).ToHashSet();
        var list = TabKeyOrder().Where(tab => tab.SharedPinUrl == null && !hidden.Contains(tab.Id)).ToArray();
        var targets = list.Where(tab => tab.IsPin && prefs.CountsForTabKeys(tab))
            .Select(tab => new NumberTarget(tab.Id, tab)).ToList();
        var groups = Space.Groups.Where(group => !group.PinFolder).DistinctBy(group => group.Id).ToArray();
        var ids = groups.Select(group => group.Id).ToHashSet();
        var grouped = list.Where(tab => !tab.IsPin && tab.GroupId.HasValue && ids.Contains(tab.GroupId.Value))
            .ToLookup(tab => tab.GroupId!.Value);
        bool HoldsPage(Tab tab) => Space.Panes.Contains(tab.Id) ||
            !tab.PutDown && !tab.Waiting && asleep?.Invoke(tab) != true;
        foreach (var group in groups)
        {
            var members = grouped[group.Id];
            if (!group.Collapsed)
                targets.AddRange(members.Where(HoldsPage).Select(tab => new NumberTarget(tab.Id, tab)));
            else if (members.Any(HoldsPage))
            {
                var current = members.FirstOrDefault(tab => Space.Panes.Contains(tab.Id)) ?? members.MaxBy(tab => tab.LastUsed)!;
                targets.Add(new(group.Id, current, true));
            }
        }
        targets.AddRange(list.Where(tab => !tab.IsPin && (!tab.GroupId.HasValue || !ids.Contains(tab.GroupId.Value)))
            .Select(tab => new NumberTarget(tab.Id, tab)));
        return targets;
    }

    public static int NumberIndex(int number, int count) =>
        number is >= 1 and <= 9 && count > 0 ? number == 9 ? count - 1 : number <= count ? number - 1 : -1 : -1;
}
