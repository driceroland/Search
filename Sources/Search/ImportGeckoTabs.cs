using System.Text.Json;
using static Search.Core.ImportArc;

namespace Search.Core;

/// <summary>Zen's sidebar and session store may be in different files. Join them by workspace ID.</summary>
internal sealed class ImportGeckoTabs
{
    internal const int MaximumOpen = 300;
    private readonly Dictionary<string, Workspace> spaces = new(StringComparer.Ordinal);
    private readonly Dictionary<(Workspace, string), TabGroup> folders = [];
    private readonly Dictionary<string, Tab> essentials = new(StringComparer.Ordinal);
    private int pinCount;
    private int unnamed;

    internal int SpaceCount => spaces.Count;
    internal int OpenCount { get; private set; }

    internal static bool Flag(JsonElement source, string key)
    {
        var value = Get(source, key);
        return value.ValueKind == JsonValueKind.True || value.ValueKind == JsonValueKind.String && value.GetString() == "true" ||
            value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out var number) && number != 0;
    }

    internal static JsonElement[] Windows(JsonElement store)
    {
        static bool Normal(JsonElement window) => window.ValueKind == JsonValueKind.Object &&
            !Flag(window, "isPopup") && !Flag(window, "isPrivate") && !Flag(window, "isTaskbarTab");
        var windows = Array(Get(store, "windows")).Where(Normal).ToArray();
        if (windows.Any(window => Array(Get(window, "tabs")).Any())) return windows;
        return Array(Get(store, "_closedWindows")).Where(Normal).Take(1).ToArray();
    }

    internal void AddSpaces(JsonElement list)
    {
        foreach (var (id, raw) in Index(Array(list).Where(item => item.ValueKind == JsonValueKind.Object).Take(MaximumSpaces), "uuid"))
        {
            if (spaces.Count >= MaximumSpaces) break;
            if (!spaces.ContainsKey(id)) spaces.Add(id, ImportZen.Space(raw));
        }
    }

    internal void AddWindow(JsonElement window, bool pins = true, bool open = true)
    {
        if (spaces.Count == 0) return;
        var first = spaces.Values.First();
        var folderInfo = Index(Array(Get(window, "folders")), "id");
        var groupInfo = Index(Array(Get(window, "groups")), "id");
        var groups = new Dictionary<(Workspace, string), TabGroup>();
        foreach (var raw in Array(Get(window, "tabs")))
        {
            if ((!pins || pinCount >= MaximumTabs) && (!open || OpenCount >= MaximumOpen)) break;
            var essential = Flag(raw, "zenEssential");
            var pinned = essential || Flag(raw, "pinned");
            if (pinned ? !pins || pinCount >= MaximumTabs : !open || OpenCount >= MaximumOpen) continue;
            if (Flag(raw, "zenIsGlance") || Flag(raw, "zenIsEmpty") || Flag(raw, "isPrivate") ||
                Text(raw, "zenLiveFolderItemId") != null) continue;
            var entries = Array(Get(raw, "entries")).Where(item => item.ValueKind == JsonValueKind.Object).ToArray();
            var index = Get(raw, "index");
            var selected = index.ValueKind == JsonValueKind.Number && index.TryGetInt32(out var step) ? step : entries.Length;
            var page = entries.Length == 0 ? default : entries[Math.Clamp(selected, 1, entries.Length) - 1];
            var initial = pinned ? Get(Get(raw, "_zenPinnedInitialState"), "entry") : default;
            if ((Page(Text(initial, "url", 32768)) ?? Page(Text(page, "url", 32768))) is not { } address) continue;
            var title = Text(initial, "title") ?? Text(page, "title") ?? address.IdnHost;
            var tab = new Tab
            {
                Url = address.AbsoluteUri, Name = Text(raw, "zenStaticLabel"), Title = title,
                Pinned = pinned, PinnedAsRow = pinned && !essential,
                PinHome = pinned ? address.AbsoluteUri : null, PinTitle = pinned ? title : null
            };
            if (essential)
            {
                if (essentials.TryAdd(tab.Url, tab)) pinCount++;
                continue;
            }
            var owner = Text(raw, "zenWorkspace") ?? Text(Get(raw, "attributes"), "zen-workspace-id");
            var space = owner != null && spaces.TryGetValue(owner, out var current) ? current : first;
            var groupId = Text(raw, "groupId");
            if (pinned)
            {
                var chain = new Stack<(string Id, string Name, bool Collapsed)>();
                var seen = new HashSet<string>(StringComparer.Ordinal);
                var live = false;
                for (var id = groupId; id != null && seen.Count < 64 && seen.Add(id) && folderInfo.TryGetValue(id, out var folder);
                    id = Text(folder, "parentId"))
                {
                    if (Flag(folder, "isLiveFolder")) { live = true; break; }
                    if (!Flag(folder, "splitViewGroup"))
                        chain.Push((id, Text(folder, "name") ?? "Folder", Flag(folder, "collapsed")));
                }
                if (live) continue;
                foreach (var entry in chain)
                {
                    if (!folders.TryGetValue((space, entry.Id), out var known))
                    {
                        known = new TabGroup { Name = entry.Name, ParentId = tab.GroupId, Collapsed = entry.Collapsed, PinFolder = true };
                        space.Groups.Add(known);
                        folders.Add((space, entry.Id), known);
                    }
                    tab.GroupId = known.Id;
                }
                pinCount++;
            }
            else
            {
                if (groupId != null && groupInfo.TryGetValue(groupId, out var group) && !Flag(group, "splitView"))
                {
                    if (!groups.TryGetValue((space, groupId), out var known))
                    {
                        known = new TabGroup { Name = Text(group, "name") ?? $"Group {++unnamed}", Collapsed = Flag(group, "collapsed") };
                        groups.Add((space, groupId), known);
                        space.Groups.Add(known);
                    }
                    tab.GroupId = known.Id;
                }
                OpenCount++;
            }
            space.Tabs.Add(tab);
        }
    }

    internal IReadOnlyList<Workspace> Finish()
    {
        if (spaces.Count == 0) throw new InvalidDataException("This profile doesn't contain readable Zen workspaces.");
        var room = MaximumTabs - pinCount + essentials.Count;
        foreach (var space in spaces.Values)
        {
            var pins = essentials.Values.Take(room).Select(tab => new Tab
            {
                Url = tab.Url, Title = tab.Title, Name = tab.Name, PinHome = tab.Url, PinTitle = tab.Title, Pinned = true
            }).ToArray();
            space.Tabs.InsertRange(0, pins);
            room -= pins.Length;
            PinTree.Normalize(space);
        }
        return spaces.Values.ToList();
    }
}
