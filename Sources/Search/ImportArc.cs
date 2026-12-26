using System.Globalization;
using System.Text.Json;

namespace Search.Core;

public static partial class ImportArc
{
    internal const int MaximumSpaces = 200;
    internal const int MaximumTabs = 5000;
    public const int MaximumInput = 32 * 1024 * 1024;

    public static string Symbol(string? emoji, string name, string? arcIcon = null, string? zenIcon = null)
    {
        if (arcIcon != null && ArcIcons.TryGetValue(arcIcon, out var fromArc)) return fromArc;
        if (zenIcon != null && ZenIcons.TryGetValue(zenIcon, out var fromZen)) return fromZen;
        if (emoji != null && EmojiIcons.TryGetValue(emoji.Replace("\ufe0f", ""), out var fromEmoji)) return fromEmoji;
        var terms = System.Text.RegularExpressions.Regex.Split(name.ToLowerInvariant(), @"[^\p{L}\p{N}]+");
        foreach (var (symbol, words) in NameIcons)
            if (words.Any(key => terms.Any(term => term == key || key.Length >= 4 &&
                term.StartsWith(key, StringComparison.Ordinal)))) return symbol;
        return "briefcase";
    }

    public static IReadOnlyList<Workspace> Read(ReadOnlyMemory<byte> data, string? profile = null) =>
        Sidebar(data, profile).Spaces;

    public static ImportSidebars.Sidebar ReadFile(string path, string? profile = null)
    {
        var full = Path.GetFullPath(path);
        var names = new Dictionary<string, string>(StringComparer.Ordinal);
        if (Path.GetFileName(full).Equals("StorableSidebar.json", StringComparison.OrdinalIgnoreCase))
        {
            using var state = ImportFile.OptionalJson(Path.Combine(Path.GetDirectoryName(full)!, "User Data", "Local State"), 16 << 20);
            var cache = Get(Get(state?.RootElement ?? default, "profile"), "info_cache");
            if (cache.ValueKind == JsonValueKind.Object)
                foreach (var item in cache.EnumerateObject())
                    if (Text(item.Value, "name", 60) is { } name) names[item.Name] = name;
        }
        return Sidebar(ImportFile.Read(full), profile, names);
    }

    private static ImportSidebars.Sidebar Sidebar(ReadOnlyMemory<byte> data, string? wanted,
        Dictionary<string, string>? names = null)
    {
        if (data.Length > MaximumInput) throw new InvalidDataException("This sidebar file is too large.");
        using var json = JsonDocument.Parse(data);
        var main = Array(Get(Get(json.RootElement, "sidebar"), "containers"))
            .FirstOrDefault(container => Get(container, "spaces").ValueKind == JsonValueKind.Array);
        if (main.ValueKind != JsonValueKind.Object)
            throw new InvalidDataException("The file doesn't contain an Arc sidebar.");

        var items = Index(Array(Get(main, "items")), "id");
        var profiles = new ImportSidebars.Profiles();
        var favorites = new Dictionary<string, List<Tab>>(StringComparer.Ordinal);
        var visited = new HashSet<string>(StringComparer.Ordinal);
        var spaces = new List<Workspace>();
        var total = 0;
        foreach (var source in Array(Get(main, "spaces")).Where(value => value.ValueKind == JsonValueKind.Object).Take(MaximumSpaces))
        {
            var profile = Profile(Get(source, "profile"));
            if (wanted != null && wanted != profile) continue;
            var workspace = new Workspace { Name = Text(source, "title") ?? "Space",
                Profile = profiles.Get(profile, names?.GetValueOrDefault(profile) ?? profile) };
            var icon = Get(Get(source, "customInfo"), "iconType");
            workspace.Icon = Symbol(Text(icon, "emoji_v2"), workspace.Name, arcIcon: Text(icon, "icon"));
            var pinned = Container(source, "newContainerIDs") ?? Container(source, "containerIDs");
            if (pinned != null) ReadItems(workspace, items, pinned, null, visited, 0, ref total);
            PinTree.Normalize(workspace);
            spaces.Add(workspace);
        }
        var top = Array(Get(main, "topAppsContainerIDs")).ToArray();
        for (var index = 0; index + 1 < top.Length; index++)
        {
            if (top[index].ValueKind != JsonValueKind.Object || top[index + 1].ValueKind != JsonValueKind.String) continue;
            var profile = Profile(top[index]);
            if (wanted != null && wanted != profile) continue;
            var target = profiles.Get(profile, names?.GetValueOrDefault(profile) ?? profile);
            if (!favorites.TryGetValue(target, out var pins)) favorites[target] = pins = [];
            foreach (var entry in Array(Get(items.GetValueOrDefault(top[index + 1].GetString()!), "childrenIds")))
            {
                if (pins.Count + total >= MaximumTabs) break;
                if (entry.ValueKind == JsonValueKind.String && entry.GetString() is { } id && visited.Add(id) &&
                    ArcTab(items.GetValueOrDefault(id), pinned: true, favorite: true) is { } pin) pins.Add(pin);
            }
        }
        foreach (var workspace in spaces)
        {
            if (!favorites.TryGetValue(workspace.Profile, out var pins)) continue;
            var tiles = pins.DistinctBy(tab => tab.Url).Take(MaximumTabs - total).Select(pin => new Tab
            {
                Url = pin.Url, Name = pin.Name, Title = pin.Title, PinHome = pin.Url, PinTitle = pin.Title, Pinned = true
            }).ToArray();
            workspace.Tabs.InsertRange(0, tiles);
            total += tiles.Length;
        }
        return new(spaces, profiles.Names);
    }

    private static void ReadItems(Workspace space, Dictionary<string, JsonElement> items, string id, Guid? parent,
        HashSet<string> visited, int depth, ref int count)
    {
        if (depth >= 64 || depth == 0 && !visited.Add(id)) return;
        foreach (var child in Array(Get(items.GetValueOrDefault(id), "childrenIds")))
        {
            if (count >= MaximumTabs) break;
            if (child.ValueKind != JsonValueKind.String || child.GetString() is not { } key || !visited.Add(key) ||
                !items.TryGetValue(key, out var item)) continue;
            if (ArcTab(item, pinned: true, favorite: false) is { } tab)
            {
                tab.GroupId = parent;
                space.Tabs.Add(tab);
                count++;
            }
            else if (Get(Get(item, "data"), "list").ValueKind != JsonValueKind.Undefined)
            {
                var folder = new TabGroup { Name = Text(item, "title") ?? "Folder", ParentId = parent, PinFolder = true };
                var before = count;
                ReadItems(space, items, key, folder.Id, visited, depth + 1, ref count);
                if (before != count) space.Groups.Add(folder);
            }
        }
    }

    private static Tab? ArcTab(JsonElement item, bool pinned, bool favorite)
    {
        var tab = Get(Get(item, "data"), "tab");
        if (Page(Text(tab, "savedURL", 32768)) is not { } url) return null;
        var label = Text(item, "title");
        var saved = Text(tab, "savedTitle");
        var title = saved ?? label ?? url.IdnHost;
        return new Tab { Url = url.AbsoluteUri, Title = title, PinTitle = title, Name = label == saved ? null : label,
            Pinned = pinned, PinHome = pinned ? url.AbsoluteUri : null, PinnedAsRow = pinned && !favorite };
    }

    private static string Profile(JsonElement value)
    {
        var custom = Get(value, "custom");
        return Text(Get(custom, "_0"), "directoryBasename") ?? Text(custom, "directoryBasename") ?? "Default";
    }

    private static string? Container(JsonElement space, string property)
    {
        var entries = Array(Get(space, property)).ToArray();
        for (var index = 0; index + 1 < entries.Length; index++)
        {
            var label = entries[index];
            if (entries[index + 1].ValueKind == JsonValueKind.String && (label.ValueKind == JsonValueKind.String &&
                label.GetString() == "pinned" || Get(label, "pinned").ValueKind != JsonValueKind.Undefined))
                return entries[index + 1].GetString();
        }
        return null;
    }

    internal static Dictionary<string, JsonElement> Index(IEnumerable<JsonElement> items, string key) =>
        items.Take(MaximumTabs * 4).Where(item => Text(item, key) is not null)
            .DistinctBy(item => Text(item, key)).ToDictionary(item => Text(item, key)!, StringComparer.Ordinal);

    internal static JsonElement Get(JsonElement source, string key) =>
        source.ValueKind == JsonValueKind.Object && source.TryGetProperty(key, out var result) ? result : default;

    internal static IEnumerable<JsonElement> Array(JsonElement value) =>
        value.ValueKind == JsonValueKind.Array ? value.EnumerateArray() : [];

    internal static string? Text(JsonElement source, string key, int limit = 300)
    {
        var value = Get(source, key);
        return value.ValueKind == JsonValueKind.String ? Named(value.GetString(), limit) : null;
    }

    internal static string? Named(string? text, int limit = 300)
    {
        if (text == null) return null;
        text = Address.Clean(text).Trim();
        if (text.Length == 0) return null;
        if (text.Length <= limit) return text;
        if (limit > 300) return null;
        var chars = StringInfo.ParseCombiningCharacters(text);
        return chars.Length <= limit ? text : text[..chars[limit]];
    }

    public static Uri? Page(string? input)
    {
        if (input is not { Length: > 0 and <= 32768 } || input.Any(char.IsControl) ||
            !Uri.TryCreate(input, UriKind.Absolute, out var url) || url.Scheme is not ("http" or "https") || url.Host.Length == 0)
            return null;
        // Uri defers internationalised hostname validation until IdnHost is first accessed.
        try { return url.IdnHost.Length == 0 ? null : Address.WithoutCredentials(url); }
        catch (UriFormatException) { return null; }
    }
}
