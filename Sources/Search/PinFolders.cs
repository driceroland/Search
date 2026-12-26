namespace Search.Core;

public static class PinTree
{
    public const int MaxDepth = 5;

    // Keep the first occurrence of an ID. Walk up once per chain so a deepest-first import
    // cannot make the normalization quadratic or exhaust the call stack.
    public static void Normalize(Workspace space)
    {
        space.Groups = space.Groups.DistinctBy(group => group.Id).ToList();
        var groups = space.Groups.ToDictionary(group => group.Id);
        foreach (var group in space.Groups)
            if (group.ParentId is Guid id && (id == group.Id || !groups.TryGetValue(id, out var parent) ||
                parent.IsLive || group.PinFolder != parent.PinFolder)) group.ParentId = null;
        var depth = new Dictionary<Guid, int>();
        foreach (var start in space.Groups)
        {
            if (depth.ContainsKey(start.Id)) continue;
            var path = new Stack<TabGroup>();
            var seen = new HashSet<Guid>();
            var cursor = start;
            while (!depth.ContainsKey(cursor.Id) && seen.Add(cursor.Id))
            {
                path.Push(cursor);
                if (cursor.ParentId is not Guid parent) break;
                cursor = groups[parent];
            }
            if (cursor.ParentId != null && seen.Contains(cursor.Id))
            {
                cursor.ParentId = null;
                depth[cursor.Id] = 1;
            }
            while (path.TryPop(out var entry))
            {
                if (entry.PinFolder && entry.ParentId is Guid parent && depth[parent] >= MaxDepth)
                    entry.ParentId = groups[parent].ParentId;
                depth[entry.Id] = entry.ParentId is Guid p ? depth[p] + 1 : 1;
            }
        }
        foreach (var tab in space.Tabs)
            if (tab.GroupId is Guid id && (!groups.TryGetValue(id, out var group) || group.IsLive)) tab.GroupId = null;
    }

    public static IReadOnlyList<Guid> Ancestors(Workspace space, Guid id)
    {
        var result = new List<Guid>();
        var seen = new HashSet<Guid> { id };
        while (space.Groups.Find(group => group.Id == id)?.ParentId is Guid parent && seen.Add(parent))
        {
            result.Add(parent);
            id = parent;
        }
        return result;
    }

    public static HashSet<Guid> Subtree(Workspace space, Guid id)
    {
        var ids = new HashSet<Guid>();
        if (!space.Groups.Exists(group => group.Id == id)) return ids;
        var byParent = space.Groups.ToLookup(group => group.ParentId);
        var stack = new Stack<Guid>();
        stack.Push(id);
        while (stack.TryPop(out var current))
            if (ids.Add(current))
                foreach (var child in byParent[current]) stack.Push(child.Id);
        return ids;
    }

    public static int Depth(Workspace space, Guid id) => Ancestors(space, id).Count + 1;

    public static bool CanMake(Workspace space, Guid? parent) => parent is null ||
        space.Groups.Exists(folder => folder.PinFolder && !folder.IsLive && folder.Id == parent) && Depth(space, parent.Value) < MaxDepth;

    public static bool CanMove(Workspace space, Guid id, Guid? parent)
    {
        if (!space.Groups.Exists(group => group.Id == id && group.PinFolder)) return false;
        if (parent is null) return true;
        if (!CanMake(space, parent)) return false;
        var moving = Subtree(space, id);
        if (moving.Contains(parent.Value)) return false;
        var height = moving.Max(child => Depth(space, child)) - Depth(space, id) + 1;
        return Depth(space, parent.Value) + height <= MaxDepth;
    }

    public static bool Move(Workspace space, Guid id, Guid? parent, Guid? before = null)
    {
        if (id == before || !CanMove(space, id, parent)) return false;
        var folder = space.Groups.First(group => group.Id == id);
        var next = space.Groups.Find(group => group.Id == before && group.ParentId == parent && group.PinFolder);
        if (before != null && next is null) return false;
        space.Groups.Remove(folder);
        folder.ParentId = parent;
        space.Groups.Insert(next is null ? space.Groups.Count : space.Groups.IndexOf(next), folder);
        return true;
    }

    public static void Remove(Workspace space, TabGroup group)
    {
        if (!space.Groups.Remove(group)) return;
        foreach (var tab in space.Tabs.Where(tab => tab.GroupId == group.Id)) tab.GroupId = group.ParentId;
        foreach (var child in space.Groups.Where(child => child.ParentId == group.Id)) child.ParentId = group.ParentId;
    }

    public static IEnumerable<Tab> Ordered(Workspace space, IEnumerable<Tab> pins)
    {
        var children = space.Groups.Where(group => group.PinFolder).ToLookup(group => group.ParentId);
        var rows = pins.ToLookup(tab => tab.GroupId);
        var visited = new HashSet<Guid>();
        IEnumerable<Tab> Walk(Guid? parent)
        {
            foreach (var group in children[parent])
                if (visited.Add(group.Id))
                    foreach (var tab in Walk(group.Id)) yield return tab;
            foreach (var tab in rows[parent]) yield return tab;
        }
        foreach (var tab in Walk(null)) yield return tab;
        foreach (var orphan in rows.Where(row => row.Key is Guid key && !visited.Contains(key)))
            foreach (var tab in orphan) yield return tab;
    }
}

public sealed partial class Browser
{
    public IReadOnlyList<Tab> FolderPages(Guid group)
    {
        if (!prefs.PinFolderPeek || Space.Groups.Find(item => item.Id == group) is not { Collapsed: true, IsLive: false } folder ||
            folder.PinFolder && (!prefs.PinFolders || !prefs.ShowsPinRows)) return [];
        var visible = Space.Panes;
        return Space.Tabs.Where(tab => tab.GroupId == group && tab.Pinned == folder.PinFolder)
            .OrderByDescending(tab => visible.Contains(tab.Id) ? DateTimeOffset.MaxValue : tab.Looked ? tab.LastUsed : (DateTimeOffset?)null)
            .ToArray();
    }
}
