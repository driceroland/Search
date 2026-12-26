using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("tabs.mirror")] public bool MirrorsTabs { get; set; }
    [JsonPropertyName("tabs.livePages")] public bool MovesLivePages { get; set; }
}

public sealed partial class Tab
{
    [JsonPropertyName("twinID"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public Guid? TwinId { get; set; }

    [JsonPropertyName("livePinID"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public Guid? LivePinId { get; set; }

    [JsonIgnore] internal bool KeepsTwinLocal { get; set; }
    [JsonIgnore] public bool CanHaveTwin => !KeepsTwinLocal && !Private && !IsPin && Url != Address.Blank &&
        Uri.TryCreate(Url, UriKind.Absolute, out var address) && Address.IsWebContent(address);
}

public sealed partial class Browser
{
    public void ForgetTwinSelection(Tab tab)
    {
        Switcher.Forget(tab.Id);
        Selection.Remove(tab.Id);
    }
}

public sealed partial class Workspace
{
    [JsonPropertyName("defaultTwinSpace"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public bool DefaultTwinSpace { get; set; }
}

public sealed class Twins
{
    public readonly record struct Key(Guid Space, string Profile);
    public sealed record Page(Guid Id, string Url, string? Title, string? Name, Guid? Group);
    public sealed record Group(Guid Id, string Name, int? Colour, Guid? Parent)
    {
        public static Group From(TabGroup group) => new(group.Id, group.Name, group.FolderColour, group.ParentId);
        public TabGroup InWindow(bool collapsed) => new()
        {
            Id = Id, Name = Name, FolderColour = Colour, ParentId = Parent, Collapsed = collapsed
        };
    }
    public sealed record Row(Page[] Pages, Group[] Groups);
    public readonly record struct Place(int Index, bool Existing);
    public sealed record Arrangement(Place[] Order, int[] Removed);

    private sealed class State
    {
        public Row Row { get; set; } = new([], []);
        public HashSet<Guid> Known { get; } = [];
        public HashSet<Guid> SharedGroups { get; } = [];
    }

    private readonly Dictionary<Key, State> rows = [];

    public void Retain(IReadOnlySet<Key> keys)
    {
        foreach (var key in rows.Keys.Where(key => !keys.Contains(key)).ToArray()) rows.Remove(key);
    }

    public static Row Read(Workspace space)
    {
        var tabs = space.Tabs.Where(tab => tab.CanHaveTwin).ToArray();
        var pages = new List<Page>(tabs.Length);
        var ids = new HashSet<Guid>();
        foreach (var tab in tabs)
        {
            tab.TwinId ??= Guid.NewGuid();
            if (ids.Add(tab.TwinId.Value)) pages.Add(new(tab.TwinId.Value, tab.Url, tab.Title, tab.Name, tab.GroupId));
        }
        var used = pages.Select(page => page.Group).ToHashSet();
        var groups = space.Groups.Where(group => !group.PinFolder && used.Contains(group.Id)).Select(Group.From).ToArray();
        return new(pages.ToArray(), groups);
    }

    // A joining window contributes its own pages. Changes from a window that has
    // joined are compared with what that window last held, including live URLs.
    public void Publish(Key key, Row current, Row? previous)
    {
        if (!rows.TryGetValue(key, out var state)) rows[key] = state = new();
        var existing = state.Row.Pages.ToDictionary(page => page.Id);
        var observed = current.Pages.ToDictionary(page => page.Id);
        var before = previous?.Pages.ToDictionary(page => page.Id) ?? [];
        foreach (var page in current.Pages)
        {
            if (existing.TryGetValue(page.Id, out var shared))
            {
                if (!before.TryGetValue(page.Id, out var old)) continue;
                var navigated = page.Url != old.Url;
                existing[page.Id] = shared with
                {
                    Url = navigated ? page.Url : shared.Url,
                    Title = navigated || page.Url == shared.Url && page.Title != old.Title ? page.Title : shared.Title,
                    Name = page.Name != old.Name ? page.Name : shared.Name,
                    Group = page.Group != old.Group ? page.Group : shared.Group
                };
            }
            else if (!state.Known.Contains(page.Id)) existing.Add(page.Id, page);
        }
        foreach (var id in before.Keys.Where(id => !observed.ContainsKey(id))) existing.Remove(id);

        var order = state.Row.Pages.Select(page => page.Id).Where(existing.ContainsKey).ToList();
        var currentOrder = current.Pages.Select(page => page.Id).Where(existing.ContainsKey).ToArray();
        if (previous != null && !previous.Pages.Select(page => page.Id).SequenceEqual(current.Pages.Select(page => page.Id)))
        {
            // Keep pages another window added this turn in the row as well.
            var local = currentOrder.ToHashSet();
            var slots = order.Select((id, index) => (id, index)).Where(slot => local.Contains(slot.id)).ToArray();
            for (var i = 0; i < slots.Length; i++) order[slots[i].index] = currentOrder[i];
            for (var i = slots.Length; i < currentOrder.Length; i++) order.Add(currentOrder[i]);
        }
        else order.AddRange(currentOrder.Except(order));
        var pages = order.Select(id => existing[id]).ToArray();
        state.Known.UnionWith(order);

        var oldGroups = previous?.Groups.ToDictionary(group => group.Id) ?? [];
        var groupDefs = state.Row.Groups.ToDictionary(group => group.Id);
        foreach (var group in current.Groups)
            if (!groupDefs.ContainsKey(group.Id) || oldGroups.TryGetValue(group.Id, out var old) && group != old)
                groupDefs[group.Id] = group;
        var used = pages.Select(page => page.Group).OfType<Guid>().ToHashSet();
        var groupOrder = state.Row.Groups.Select(group => group.Id);
        if (previous != null && !previous.Groups.Select(group => group.Id).SequenceEqual(current.Groups.Select(group => group.Id)))
            groupOrder = current.Groups.Select(group => group.Id).Concat(groupOrder);
        var groups = groupOrder.Concat(current.Groups.Select(group => group.Id)).Distinct()
            .Where(used.Contains).Select(id => groupDefs[id]).ToArray();
        state.SharedGroups.UnionWith(groups.Select(group => group.Id));
        state.Row = new(pages, groups);
    }

    public static Arrangement Plan(IReadOnlyList<Guid?> current, IReadOnlyList<Guid> shared, IReadOnlySet<Guid> known)
    {
        var positions = new Dictionary<Guid, int>();
        for (var i = 0; i < shared.Count; i++) positions.TryAdd(shared[i], i);
        var held = new Dictionary<int, int>();
        var local = new Dictionary<int, List<Place>>();
        var removed = new List<int>();
        var last = -1;
        for (var i = 0; i < current.Count; i++)
        {
            if (current[i] is Guid id && positions.TryGetValue(id, out var at))
            {
                if (held.TryAdd(at, i)) last = at;
                else removed.Add(i);
            }
            else if (current[i] is Guid gone && known.Contains(gone)) removed.Add(i);
            else
            {
                if (!local.TryGetValue(last, out var places)) local[last] = places = [];
                places.Add(new(i, true));
            }
        }
        var order = new List<Place>(local.GetValueOrDefault(-1) ?? []);
        for (var at = 0; at < shared.Count; at++)
        {
            if (positions[shared[at]] != at) continue;
            order.Add(held.TryGetValue(at, out var index) ? new(index, true) : new(at, false));
            order.AddRange(local.GetValueOrDefault(at) ?? []);
        }
        return new(order.ToArray(), removed.ToArray());
    }

    public bool Apply(Key key, Workspace space, Func<Tab, Page, bool> follow, Func<Tab, bool> canRemove, Action<Tab> remove)
    {
        if (!rows.TryGetValue(key, out var state) || state.Known.Count == 0) return false;
        var shared = state.Row.Pages.ToDictionary(page => page.Id);
        var old = space.Tabs.ToArray();
        var pinned = old.Where(tab => tab.IsPin);
        var loose = old.Where(tab => !tab.IsPin).ToArray();
        var ids = loose.Select(tab => tab.CanHaveTwin ? tab.TwinId : null).ToArray();
        var plan = Plan(ids, state.Row.Pages.Select(page => page.Id).ToArray(), state.Known);
        var changed = false;
        foreach (var index in plan.Removed)
        {
            if (canRemove(loose[index])) continue;
            loose[index].KeepsTwinLocal = true;
            loose[index].TwinId = ids[index] = null;
            changed = true;
        }
        if (changed) plan = Plan(ids, state.Row.Pages.Select(page => page.Id).ToArray(), state.Known);
        var tabs = pinned.ToList();
        foreach (var place in plan.Order)
        {
            if (!place.Existing)
            {
                var page = state.Row.Pages[place.Index];
                tabs.Add(new Tab
                {
                    TwinId = page.Id, Url = page.Url, Title = page.Title, Name = page.Name, GroupId = page.Group,
                    LastUsed = DateTimeOffset.MinValue
                });
                continue;
            }
            var tab = loose[place.Index];
            if (ids[place.Index] is Guid id && shared.TryGetValue(id, out var twin))
            {
                changed |= tab.Name != twin.Name || tab.GroupId != twin.Group;
                tab.Name = twin.Name;
                tab.GroupId = twin.Group;
                changed |= follow(tab, twin);
            }
            tabs.Add(tab);
        }

        if (!old.SequenceEqual(tabs))
        {
            foreach (var index in plan.Removed) remove(loose[index]);
            space.Tabs = tabs;
            var kept = tabs.Select(tab => tab.Id).ToHashSet();
            space.Splits.RemoveAll(split => split.Any(id => !kept.Contains(id)));
            space.SplitWidths = space.SavedSplitWidths(kept);
            if (space.ActiveId is Guid active && !kept.Contains(active))
            {
                var index = Array.FindIndex(old, tab => tab.Id == active);
                var neighbours = old.Skip(index + 1).Concat(old.Take(Math.Max(0, index)).Reverse());
                space.ActiveId = neighbours.FirstOrDefault(tab => !tab.IsPin && kept.Contains(tab.Id))?.Id;
                if (space.ActiveId == null)
                {
                    var blank = new Tab();
                    space.Tabs.Add(blank);
                    space.ActiveId = blank.Id;
                }
            }
            changed = true;
        }

        var sharedGroups = state.Row.Groups.ToDictionary(group => group.Id);
        var localGroups = tabs.Select(tab => tab.GroupId).OfType<Guid>().ToHashSet();
        var ours = space.Groups.DistinctBy(group => group.Id).ToDictionary(group => group.Id);
        var groups = state.Row.Groups.Select(group => ours.TryGetValue(group.Id, out var local) && Group.From(local) == group
                ? local : group.InWindow(local?.Collapsed ?? false))
            .Concat(space.Groups.Where(group => !sharedGroups.ContainsKey(group.Id) &&
                (group.PinFolder || !state.SharedGroups.Contains(group.Id) || localGroups.Contains(group.Id)))).ToList();
        if (!space.Groups.SequenceEqual(groups))
        {
            space.Groups = groups;
            changed = true;
        }
        return changed;
    }
}
