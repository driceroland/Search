using System.Text.Json;
using static Search.Core.ImportArc;

namespace Search.Core;

public static class ImportSidebars
{
    public sealed record SpacesResult(int Spaces, int Pins, int Tabs, Workspace? FirstSpace);
    private static string NamedColour(string? name) => SpacePalette.Colour(name?.ToLowerInvariant() switch
    {
        "blue" or "sky" or "cyan" or "teal" => 1,
        "green" or "sage" or "mint" => 2,
        "orange" or "yellow" or "peach" or "amber" => 3,
        "red" or "pink" or "coral" or "rose" or "plum" => 4,
        "purple" or "violet" or "lavender" or "indigo" => 5,
        _ => 0
    });

    private static string Picture(string? raw, string name)
    {
        if (raw?.StartsWith("symbol:", StringComparison.Ordinal) == true) raw = raw[7..];
        return raw != null && Icons.ContainsKey(raw) ? raw : Symbol(raw, name);
    }

    private static IEnumerable<string> Keys(JsonElement item) => Array(item)
        .Where(value => value.ValueKind == JsonValueKind.String).Select(value => value.GetString()!);

    private sealed class Pins(Workspace space)
    {
        private readonly Dictionary<string, TabGroup> folders = new(StringComparer.Ordinal);
        private readonly HashSet<string> favorites = new(StringComparer.Ordinal);
        private readonly List<Tab> top = [];
        internal int Count => top.Count + space.Tabs.Count;
        internal void Add(Uri url, string title, bool tile, IEnumerable<(string Id, string Name)> path)
        {
            if (Count >= MaximumTabs || tile && !favorites.Add(url.AbsoluteUri)) return;
            var tab = new Tab
            {
                Url = url.AbsoluteUri, PinHome = url.AbsoluteUri, Title = title, PinTitle = title,
                Pinned = true, PinnedAsRow = !tile
            };
            if (tile) { top.Add(tab); return; }
            foreach (var (id, name) in path.Take(64))
            {
                if (!folders.TryGetValue(id, out var group))
                {
                    if (folders.Count >= MaximumTabs) break;
                    group = new TabGroup { Name = name, PinFolder = true, ParentId = tab.GroupId };
                    space.Groups.Add(group);
                    folders.Add(id, group);
                }
                tab.GroupId = group.Id;
            }
            space.Tabs.Add(tab);
        }

        internal void Finish()
        {
            space.Tabs.InsertRange(0, top);
            PinTree.Normalize(space);
        }
    }

    public static Sidebar Ardia(ReadOnlyMemory<byte> data, string? profile = null)
    {
        if (data.Length > MaximumInput) throw new InvalidDataException("This sidebar file is too large.");
        using var document = JsonDocument.Parse(data);
        var root = document.RootElement;
        var raw = Get(root, "profiles");
        if (raw.ValueKind != JsonValueKind.Object) throw new InvalidDataException("This file has no Ardia profiles.");
        var ids = Keys(Get(root, "profileOrder")).Concat(raw.EnumerateObject().Select(pair => pair.Name).Order(StringComparer.Ordinal))
            .Distinct().Where(id => Get(raw, id).ValueKind == JsonValueKind.Object).Take(MaximumSpaces);
        var tabs = Index(Array(Get(root, "tabs")), "id");
        var windows = Index(Array(Get(root, "windows")), "id");
        var groups = Index(Array(Get(root, "groups")), "id");
        var ordered = Keys(Get(root, "windowOrder")).Concat(windows.Keys.Order(StringComparer.Ordinal));
        if (Text(root, "focusedWindowId") is { } focus) ordered = ordered.Prepend(focus);
        var shown = ordered.Distinct().SelectMany(id => Keys(Get(windows.GetValueOrDefault(id), "tabIds")))
            .Distinct().Where(tabs.ContainsKey).ToLookup(id => Text(tabs[id], "profileId"));

        static List<(string, string)> Chain(string? id, Dictionary<string, JsonElement> groups)
        {
            var path = new List<(string, string)>();
            var seen = new HashSet<string>(StringComparer.Ordinal);
            while (id != null && path.Count < 64 && seen.Add(id) && groups.TryGetValue(id, out var group))
            {
                path.Add((id, Text(group, "name") ?? "Folder"));
                id = Text(group, "parentId");
            }
            path.Reverse();
            return path;
        }

        var owners = new Dictionary<string, (int Depth, string Id)>(StringComparer.Ordinal);
        foreach (var (id, group) in groups.OrderBy(pair => pair.Key, StringComparer.Ordinal))
        {
            if (Get(group, "pinned").ValueKind == JsonValueKind.False) continue;
            var depth = Chain(id, groups).Count;
            foreach (var tab in Keys(Get(group, "tabIds")))
                if (owners.GetValueOrDefault(tab).Depth < depth) owners[tab] = (depth, id);
        }

        var profiles = new Profiles();
        var spaces = new List<Workspace>();
        var total = 0;
        foreach (var id in ids)
        {
            var info = Get(raw, id);
            var dataId = Text(info, "dataId") ?? id;
            var key = dataId.Equals("default", StringComparison.OrdinalIgnoreCase) ? "Default" : "Profile " + dataId;
            if (profile != null && key != profile) continue;
            var name = Text(info, "name") ?? "Space";
            var space = new Workspace
            {
                Name = name, Color = NamedColour(Text(info, "color")), Icon = Picture(Text(info, "icon"), name),
                Profile = profiles.Get(key, Text(Get(raw, dataId), "name") ?? name)
            };
            var seen = new HashSet<string>(StringComparer.Ordinal);
            var pins = new Pins(space);
            void Take(JsonElement entry, string? group, Dictionary<string, JsonElement> source)
            {
                var pin = Get(entry, "pin");
                if (pin.ValueKind != JsonValueKind.Object && (group == null || !source.ContainsKey(group))) return;
                var unique = Text(entry, "pinKey") ?? Text(entry, "id");
                if (unique != null && !seen.Add(unique)) return;
                var url = Page(Text(entry, "pinnedUrl", 32768)) ?? Page(Text(entry, "url", 32768));
                if (url == null) return;
                pins.Add(url, Text(entry, "customTitle") ?? Text(entry, "title") ?? url.IdnHost,
                    Text(pin, "as") == "tile", Chain(group, source));
            }

            foreach (var token in shown[id])
            {
                if (total + pins.Count >= MaximumTabs) break;
                Take(tabs[token], owners.GetValueOrDefault(token).Id, groups);
            }
            var parked = Get(Get(root, "parkedPins"), id);
            if (pins.Count == 0 && parked.ValueKind == JsonValueKind.Object)
            {
                var saved = Index(Array(Get(parked, "groups")), "id");
                foreach (var entry in Array(Get(parked, "tabs")))
                {
                    if (total + pins.Count >= MaximumTabs) break;
                    Take(entry, Text(entry, "groupId"), saved);
                }
            }
            total += pins.Count;
            pins.Finish();
            spaces.Add(space);
        }
        return new(spaces, profiles.Names);
    }

    public const string YabFirst = "00000000-0000-0000-0000-000000000001";
    public const string YabShared = "00000000-0000-0000-0000-000000000A11";

    public static Sidebar Yab(string path, string? profile = null, bool? everySpace = null)
    {
        var file = Path.GetFullPath(path);
        var root = Path.GetDirectoryName(file)!;
        if (!ImportFile.Regular(file) || Path.GetFileName(file).ToLowerInvariant() is not ("spaces.json" or "session.json"))
            throw new InvalidDataException("Choose Yab's spaces.json or session.json file.");
        using var settings = ImportFile.OptionalJson(Path.Combine(root, "settings.json"));
        var shared = everySpace ?? Get(settings?.RootElement ?? default, "pins.everySpace").ValueKind == JsonValueKind.True;
        using var list = ImportFile.OptionalJson(Path.Combine(root, "spaces.json"));
        var rows = Array(list?.RootElement ?? default).Where(raw => raw.ValueKind == JsonValueKind.Object)
            .Take(MaximumSpaces).ToArray();
        if (rows.Length == 0)
        {
            if (!ImportFile.Regular(Path.Combine(root, "session.json")))
                throw new InvalidDataException("This folder has no Yab session.");
            rows = [JsonSerializer.SerializeToElement(new { id = YabFirst, name = "Personal" })];
        }

        static bool ValidId(string id) => id.Length is > 0 and <= 100 && id.All(ch => char.IsAsciiLetterOrDigit(ch) || ch == '-');
        string? Physical(string id, string kind)
        {
            if (!ValidId(id)) return null;
            using var receipt = ImportFile.OptionalJson(Path.Combine(root, "ChromiumProfiles", id + "-" + kind + ".json"));
            var value = Text(receipt?.RootElement ?? default, "physical")?.ToUpperInvariant();
            return value != null && ValidId(value) ? value : null;
        }
        string OwnFolder(string id)
        {
            if (!ValidId(id)) return "Default";
            foreach (var key in new[] { Physical(id, "named"), id })
                if (key != null && ImportFile.Regular(Path.Combine(root, "Chromium", "space-" + key), directory: true))
                    return "space-" + key;
            return "Default";
        }
        static IEnumerable<(string Id, string Name)> PathOf(JsonElement entry)
        {
            if (Text(entry, "folder") is not { } last) yield break;
            foreach (var step in Array(Get(entry, "folderPath")))
                if (Text(step, "id") is { } id) yield return (id, Text(step, "name") ?? "Folder");
            yield return (last, Text(entry, "folderName") ?? "Folder");
        }
        JsonDocument? Session(string id) => ImportFile.OptionalJson(Path.Combine(root, id == YabFirst ? "session.json" : $"session-{id}.json"));
        var sharedFolder = "space-" + (Physical(YabFirst, "shared") ?? YabFirst);
        using var common = shared ? Session(YabShared) : null;
        var profiles = new Profiles();
        var spaces = new List<Workspace>();
        var total = 0;
        var seen = new HashSet<string>(StringComparer.Ordinal);
        foreach (var raw in rows)
        {
            if (Text(raw, "id")?.ToUpperInvariant() is not { } id || !ValidId(id) || !seen.Add(id)) continue;
            var own = Get(raw, "ownSignIns").ValueKind == JsonValueKind.True;
            var parent = Text(raw, "signInWith")?.ToUpperInvariant() ?? id;
            var key = own ? OwnFolder(parent) : "Default";
            if (profile != null && profile != key && !(key == "Default" && profile == sharedFolder)) continue;
            var name = Text(raw, "name") ?? "Space";
            var signer = rows.FirstOrDefault(row => string.Equals(Text(row, "id"), parent, StringComparison.OrdinalIgnoreCase));
            var space = new Workspace
            {
                Name = name, Icon = Picture(Text(raw, "icon"), name), Color = NamedColour(Text(Get(raw, "paint"), "swatch")),
                Profile = profiles.Get(key, Text(signer, "name") ?? name)
            };
            var pins = new Pins(space);
            using var local = Session(id);
            if (local == null && id == YabFirst && list == null)
                throw new InvalidDataException("The Yab session is unreadable.");
            var share = shared && !own;
            void Take(JsonElement session, bool fromShared)
            {
                foreach (var tab in Array(Get(session, "tabs")))
                {
                    if (total + pins.Count >= MaximumTabs) break;
                    var tile = Text(tab, "pin") != null;
                    if (tile ? fromShared != share : fromShared || !ImportGeckoTabs.Flag(tab, "kept")) continue;
                    var home = Page(Text(tab, "home", 32768));
                    var url = home ?? Page(Text(tab, "url", 32768));
                    if (url == null) continue;
                    var title = Text(tab, "name") ?? (home != null ? Text(tab, "homeTitle") : null)
                        ?? Text(tab, "title") ?? url.IdnHost;
                    pins.Add(url, title, tile, PathOf(tab));
                }
            }
            if (share) Take(common?.RootElement ?? default, true);
            Take(local?.RootElement ?? default, false);
            total += pins.Count;
            pins.Finish();
            spaces.Add(space);
        }
        return new(spaces, profiles.Names);
    }

    /// <summary>Dia's plain SQLite sidebar export. The Windows importer cannot access a macOS keychain.</summary>
    public static Sidebar Dia(string path) => ImportFile.WithDatabase(path, database =>
    {
        var spaces = database.Rows("SELECT id, title, theme FROM spaces ORDER BY creation_date, id LIMIT 200");
        var nodes = database.Rows("""
            SELECT id, kind, entity_id, parent_id, space_id FROM nodes
            WHERE deleted_at IS NULL ORDER BY "order", id LIMIT 200000
            """);
        var groups = database.Rows("SELECT id, title FROM tab_groups LIMIT 200000")
            .Where(item => item["id"] != null).DistinctBy(item => item["id"]).ToDictionary(item => item["id"]!);
        var panes = database.Rows("""
            SELECT p.id AS id, p.custom_title AS custom, w.url AS url, w.title AS title
            FROM content_panes p JOIN web_contents w ON w.content_pane_id = p.id LIMIT 200000
            """).Where(item => item["id"] != null).DistinctBy(item => item["id"]).ToDictionary(item => item["id"]!);
        var children = nodes.Where(item => item["parent_id"] != null).ToLookup(item => item["parent_id"]);
        var roots = nodes.ToLookup(item => (item["space_id"], item["kind"]));
        var seen = new HashSet<string>(StringComparer.Ordinal);
        var result = new List<Workspace>();
        var total = 0;
        foreach (var row in spaces)
        {
            if (row["id"] is not { } spaceId) continue;
            var name = Named(row["title"]) ?? "Space";
            var space = new Workspace { Name = name, Color = NamedColour(row["theme"]), Icon = Symbol(null, name) };
            var pins = new Pins(space);
            var trail = new List<(string, string)>();
            void Visit(ImportFile.Database.Fields node, bool favorite, int depth)
            {
                if (depth >= 64 || total >= MaximumTabs || node["id"] is not { } id || !seen.Add(id)) return;
                var entity = node["entity_id"] ?? "";
                switch (node["kind"])
                {
                    case "tab":
                        foreach (var child in children[id]) Visit(child, favorite, depth + 1);
                        break;
                    case "group":
                        var title = Named(groups.GetValueOrDefault(entity)?["title"]) ?? "Folder";
                        trail.Add((id, title));
                        foreach (var child in children[id]) Visit(child, favorite, depth + 1);
                        trail.RemoveAt(trail.Count - 1);
                        break;
                    case "content_pane":
                        if (!panes.TryGetValue(entity, out var pane) || Page(pane["url"]) is not { } address) return;
                        pins.Add(address, Named(pane["custom"]) ?? Named(pane["title"]) ?? address.IdnHost, favorite, trail);
                        total++;
                        break;
                }
            }
            foreach (var kind in new[] { "pinned_container", "favorites" })
                foreach (var root in roots[(spaceId, kind)])
                    if (root["id"] is { } id)
                        foreach (var child in children[id]) Visit(child, kind == "favorites", 0);
            pins.Finish();
            result.Add(space);
        }
        return new Sidebar(result);
    });

    public sealed record Sidebar(IReadOnlyList<Workspace> Spaces, IReadOnlyDictionary<string, string>? ProfileNames = null);

    internal sealed class Profiles
    {
        private readonly Dictionary<string, string> keys = new(StringComparer.Ordinal) { ["Default"] = "Default" };
        public Dictionary<string, string> Names { get; } = new(StringComparer.Ordinal);

        public string Get(string key, string name)
        {
            if (keys.TryGetValue(key, out var existing)) return existing;
            var profile = "Profile-" + Guid.NewGuid().ToString("N");
            Names[profile] = name;
            return keys[key] = profile;
        }
    }

    public static SpacesResult BrowserSpaces(Sidebar source, WindowSession destination, IEnumerable<Workspace> otherSpaces,
        Func<string, Library> library, Preferences prefs)
    {
        var current = destination.Spaces.Find(space => space.Id == destination.SpaceId);
        var single = source.Spaces.Count == 1 && source.Spaces[0].Profile == "Default" && !prefs.UsesSpaces ? current : null;
        if (single != null && single.Name == "Personal" && single.Icon == null && single.Color.Length == 0 && single.Gradient == null)
        {
            var first = source.Spaces[0];
            single.Name = first.Name;
            single.Icon = first.Icon;
            single.Color = first.Color;
            single.Gradient = first.Gradient;
        }
        var bySource = new Dictionary<SpacesExport.Space, Workspace>(ReferenceEqualityComparer.Instance);
        var profiles = new List<SpacesExport.Profile>();
        foreach (var key in source.Spaces.Select(space => space.Profile).Prepend("Default").Distinct())
        {
            var targets = new List<SpacesExport.Space>();
            foreach (var space in source.Spaces.Where(space => space.Profile == key))
            {
                var folders = prefs.ListPins && prefs.PinFolders;
                bool AsPin(Tab tab) => tab.Pinned && (!tab.PinnedAsRow || prefs.ListPins && (tab.GroupId == null || folders));
                var target = new SpacesExport.Space(single?.Name ?? space.Name)
                {
                    Icon = space.Icon, WindowsColour = space.Color, Gradient = space.Gradient,
                    Pins = space.Tabs.Where(AsPin).Select(tab => new SpacesExport.Pin(tab.Title ?? tab.Label,
                        tab.Url, tab.PinnedAsRow, tab.GroupId?.ToString())).ToList(),
                    Tabs = space.Tabs.Where(tab => !AsPin(tab)).Select(tab =>
                        new SpacesExport.Tab(tab.Title ?? tab.Label, tab.Url, tab.GroupId?.ToString())).ToList(),
                    Folders = space.Groups.Where(group => folders && group.PinFolder).Select(group =>
                        new SpacesExport.Folder(group.Id.ToString(), group.Name, group.ParentId?.ToString(), group.FolderColour)).ToList(),
                    Groups = space.Groups.Where(group => !folders || !group.PinFolder).Select(group =>
                        new SpacesExport.Group(group.Id.ToString(), group.Name)).ToList()
                };
                bySource.Add(target, space);
                targets.Add(target);
            }
            profiles.Add(new SpacesExport.Profile(source.ProfileNames?.GetValueOrDefault(key) ?? key, [], targets));
        }
        return SearchSpaces(new SpacesExport.Bundle(profiles), destination, otherSpaces, library, false, bySource);
    }

    public static SpacesResult SearchSpaces(SpacesExport.Bundle bundle, WindowSession destination,
        IEnumerable<Workspace> otherSpaces, Func<string, Library> library, bool showSharedPins,
        IReadOnlyDictionary<SpacesExport.Space, Workspace>? sources = null)
    {
        var oldHome = destination.Spaces.FirstOrDefault();
        var currentProfile = destination.Spaces.FirstOrDefault(space => space.Id == destination.SpaceId)?.Profile ?? "Default";
        var workspaces = destination.Spaces.Concat(otherSpaces).DistinctBy(space => (space.Profile, space.Id)).ToList();
        var labels = workspaces.GroupBy(space => space.Profile)
            .Select(profile => (Id: profile.Key, Name: library(profile.Key).ProfileLabel ??
                (profile.Key == "Default" ? "Personal" : profile.First().Name)))
            .Where(profile => profile.Id != currentProfile)
            .DistinctBy(profile => profile.Name, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(profile => profile.Name, profile => profile.Id, StringComparer.OrdinalIgnoreCase);
        var byName = workspaces.ToLookup(space => space.Profile).ToDictionary(group => group.Key, group =>
            group.DistinctBy(space => space.Name, StringComparer.OrdinalIgnoreCase)
                .ToDictionary(space => space.Name, StringComparer.OrdinalIgnoreCase));
        var targets = new HashSet<Workspace>();
        Workspace? first = null;
        var totalSpaces = 0;
        var totalPins = 0;
        var totalTabs = 0;
        for (var index = 0; index < bundle.Profiles.Count; index++)
        {
            var profile = bundle.Profiles[index];
            if (index != 0 && profile.Spaces.Count == 0) continue;
            var id = index == 0 ? currentProfile : ProfileFor(profile.Name);
            if (index != 0) library(id).ProfileLabel ??= profile.Name;
            if (!byName.TryGetValue(id, out var named))
                byName[id] = named = new Dictionary<string, Workspace>(StringComparer.OrdinalIgnoreCase);

            var shared = profile.EverySpace.Select(SafePin).OfType<SpacesExport.Pin>()
                .Select(pin => pin with { Folder = null, Listed = false }).ToArray();
            if (index == 0 && showSharedPins)
            {
                totalPins += MergeShared(library(id).SharedPins, shared);
                shared = [];
            }

            foreach (var space in profile.Spaces)
            {
                if (!named.TryGetValue(space.Name, out var target))
                {
                    named[space.Name] = target = new Workspace
                    {
                        Name = space.Name, Profile = id, Icon = space.Icon, Gradient = space.Gradient,
                        Color = space.WindowsColour ?? SpacePalette.Colour(space.Colour),
                    };
                    destination.Spaces.Add(target);
                    totalSpaces++;
                }
                targets.Add(target);
                first ??= target;
                var (pins, tabs) = MergeWorkspace(space, target, shared, sources?.GetValueOrDefault(space));
                totalPins += pins;
                totalTabs += tabs;
            }
        }

        if (oldHome is not null && oldHome.Profile == currentProfile && !targets.Contains(oldHome) &&
            targets.Any(space => space.Profile == currentProfile && destination.Spaces.Contains(space)) &&
            IsUntouchedHome(oldHome))
        {
            destination.Spaces.Remove(oldHome);
            if (destination.SpaceId == oldHome.Id)
                destination.SpaceId = destination.Spaces.First(space => space.Profile == currentProfile).Id;
        }

        return new(totalSpaces, totalPins, totalTabs, first);

        string ProfileFor(string label)
        {
            if (!labels.TryGetValue(label, out var id))
                labels[label] = id = "Profile-" + Guid.NewGuid().ToString("N");
            return id;
        }
    }

    private static bool IsUntouchedHome(Workspace space) =>
        space.Name == "Personal" && space.Color.Length == 0 && space.Icon is null && space.Gradient is null &&
        space.Groups.Count == 0 && space.LandHere.Count == 0 &&
        space.Tabs.All(tab => !tab.Private && !tab.Pinned && tab.SharedPinUrl is null &&
            (tab.Url == Address.Blank || Address.IsInternal(tab.Url)));

    private static (int Pins, int Tabs) MergeWorkspace(SpacesExport.Space source, Workspace target, SpacesExport.Pin[] carriedPins,
        Workspace? original)
    {
        var labels = original?.Tabs.Where(tab => tab.Name != null).DistinctBy(tab => tab.Url)
            .ToDictionary(tab => tab.Url, tab => tab.Name);
        var collapsed = original?.Groups.Where(group => group.Collapsed).Select(group => group.Id.ToString()).ToHashSet();
        var existingPins = target.Tabs.Where(tab => tab.Pinned && !tab.Private)
            .Select(tab => ImportArc.Page(tab.PinHome ?? tab.Url)).OfType<Uri>().ToArray();
        var pinAddresses = existingPins.Select(url => url.AbsoluteUri).ToHashSet(StringComparer.Ordinal);
        var tabAddresses = target.Tabs.Where(tab => !tab.Private)
            .Select(tab => ImportArc.Page(tab.Url)?.AbsoluteUri).OfType<string>().ToHashSet(StringComparer.Ordinal);
        var existing = target.Groups.Select(group => group.Id).ToHashSet();
        var existingFolders = PinFolders(target);
        var folders = new Dictionary<string, TabGroup>(StringComparer.Ordinal);
        var pins = 0;
        var tabs = 0;

        foreach (var (folder, parent) in SpacesExport.FolderOrder(source))
        {
            var parentId = folders.GetValueOrDefault(parent)?.Id;
            var matching = target.Groups.FirstOrDefault(group => existingFolders.Contains(group.Id) && !group.IsLive &&
                group.ParentId == parentId && group.Name.Equals(folder.Name, StringComparison.OrdinalIgnoreCase));
            if (matching is null)
            {
                matching = new TabGroup { Name = folder.Name, ParentId = parentId, PinFolder = true, FolderColour = folder.Color,
                    Collapsed = collapsed?.Contains(folder.Id) == true };
                target.Groups.Add(matching);
                existingFolders.Add(matching.Id);
            }
            folders[folder.Id] = matching;
            foreach (var item in folder.Items ?? [])
                AddPin(new SpacesExport.Pin(item.Title, item.Url, true, folder.Id));
        }
        foreach (var pin in carriedPins.Concat(source.Pins)) AddPin(pin);
        RemoveEmptyNewFolders(target, existing, folders.Values);

        var groupNames = source.Groups.DistinctBy(group => group.Id).ToDictionary(group => group.Id, group => group.Name);
        var namedGroups = target.Groups.Where(group => !existingFolders.Contains(group.Id) && group.ParentId is null)
            .DistinctBy(group => group.Name, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(group => group.Name, StringComparer.OrdinalIgnoreCase);
        foreach (var page in source.Tabs)
        {
            if (ImportArc.Page(page.Url) is not { } address || !tabAddresses.Add(address.AbsoluteUri)) continue;
            Guid? group = null;
            if (page.Group is { } key && groupNames.TryGetValue(key, out var name))
            {
                if (!namedGroups.TryGetValue(name, out var known))
                {
                    known = new TabGroup { Name = name, Collapsed = collapsed?.Contains(key) == true };
                    namedGroups[name] = known;
                    target.Groups.Add(known);
                }
                group = known.Id;
            }
            target.Tabs.Add(new Tab { Title = Label(page.Title, address), Url = address.AbsoluteUri, GroupId = group,
                Name = labels?.GetValueOrDefault(address.AbsoluteUri) });
            tabs++;
        }
        PinTree.Normalize(target);
        return (pins, tabs);

        void AddPin(SpacesExport.Pin item)
        {
            if (ImportArc.Page(item.Url) is not { } address || existingPins.Any(pin => SamePin(pin, address)) ||
                !pinAddresses.Add(address.AbsoluteUri)) return;
            var folderId = item.Listed && item.Folder is { } key ? folders.GetValueOrDefault(key)?.Id : null;
            target.Tabs.Add(new Tab
            {
                Title = Label(item.Title, address), PinTitle = Label(item.Title, address), PinHome = address.AbsoluteUri, Url = address.AbsoluteUri,
                Pinned = true, PinnedAsRow = item.Listed, GroupId = folderId, Name = labels?.GetValueOrDefault(address.AbsoluteUri),
            });
            tabAddresses.Add(address.AbsoluteUri);
            pins++;
        }
    }

    private static HashSet<Guid> PinFolders(Workspace target)
    {
        var groups = target.Groups.DistinctBy(group => group.Id).ToDictionary(group => group.Id);
        var folders = groups.Values.Where(group => group.PinFolder).Select(group => group.Id).ToHashSet();
        foreach (var tab in target.Tabs.Where(tab => tab.Pinned))
            AppendPath(tab.GroupId, groups, folders);
        return folders;
    }

    private static void RemoveEmptyNewFolders(Workspace target, HashSet<Guid> existing, IEnumerable<TabGroup> added)
    {
        var groups = target.Groups.DistinctBy(group => group.Id).ToDictionary(group => group.Id);
        var used = new HashSet<Guid>();
        foreach (var tab in target.Tabs)
            AppendPath(tab.GroupId, groups, used);
        var empty = added.Where(group => !existing.Contains(group.Id) && !used.Contains(group.Id)).Select(group => group.Id).ToHashSet();
        target.Groups.RemoveAll(group => empty.Contains(group.Id));
    }

    private static void AppendPath(Guid? start, Dictionary<Guid, TabGroup> groups, HashSet<Guid> used)
    {
        for (var id = start; id is Guid next && groups.TryGetValue(next, out var group) && used.Add(next); id = group.ParentId)
        {
            // Existing and imported rows can reference nested folders.
        }
    }

    private static int MergeShared(List<SpacesExport.Pin> destination, IEnumerable<SpacesExport.Pin> imported)
    {
        var existing = destination.Select(pin => ImportArc.Page(pin.Url)).OfType<Uri>().ToArray();
        var addresses = destination.Select(pin => pin.Url).ToHashSet(StringComparer.Ordinal);
        var added = 0;
        foreach (var item in imported)
        {
            if (ImportArc.Page(item.Url) is not { } address || existing.Any(pin => SamePin(pin, address)) ||
                !addresses.Add(address.AbsoluteUri)) continue;
            destination.Add(item);
            added++;
        }
        return added;
    }

    private static SpacesExport.Pin? SafePin(SpacesExport.Pin pin) =>
        ImportArc.Page(pin.Url) is { } address ? pin with { Url = address.AbsoluteUri, Title = Label(pin.Title, address) } : null;

    internal static bool SamePin(Uri left, Uri right)
    {
        static string Site(Uri url) => url.IdnHost.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? url.IdnHost[4..] : url.IdnHost;
        if (!Site(left).Equals(Site(right), StringComparison.OrdinalIgnoreCase) ||
            (left.IsDefaultPort ? -1 : left.Port) != (right.IsDefaultPort ? -1 : right.Port)) return false;
        var a = left.AbsolutePath.TrimEnd('/') + "/";
        var b = right.AbsolutePath.TrimEnd('/') + "/";
        return a.StartsWith(b, StringComparison.OrdinalIgnoreCase) || b.StartsWith(a, StringComparison.OrdinalIgnoreCase);
    }

    private static string Label(string title, Uri address) => title.Length == 0 ? address.IdnHost : title;
}
