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

    public static IReadOnlyList<Workspace> Read(ReadOnlyMemory<byte> data)
    {
        if (data.Length > MaximumInput) throw new InvalidDataException("This sidebar file is too large.");
        using var json = JsonDocument.Parse(data);
        var main = Array(Get(Get(json.RootElement, "sidebar"), "containers"))
            .FirstOrDefault(container => Get(container, "spaces").ValueKind == JsonValueKind.Array);
        if (main.ValueKind != JsonValueKind.Object)
            throw new InvalidDataException("The file doesn't contain an Arc sidebar.");

        var items = Index(Array(Get(main, "items")), "id");
        var profiles = new Dictionary<string, string>(StringComparer.Ordinal) { ["Default"] = "Default" };
        var favorites = new Dictionary<string, List<Tab>>(StringComparer.Ordinal);
        var top = Array(Get(main, "topAppsContainerIDs")).ToArray();
        for (var index = 0; index + 1 < top.Length; index++)
        {
            if (top[index].ValueKind != JsonValueKind.Object || top[index + 1].ValueKind != JsonValueKind.String) continue;
            var profile = Profile(top[index]);
            if (favorites.ContainsKey(profile)) continue;
            favorites[profile] = Array(Get(items.GetValueOrDefault(top[index + 1].GetString()!), "childrenIds"))
                .Where(id => id.ValueKind == JsonValueKind.String).Take(100)
                .Select(id => ArcTab(items.GetValueOrDefault(id.GetString()!), pinned: true, favorite: true))
                .OfType<Tab>().DistinctBy(tab => tab.Url).ToList();
        }

        var spaces = new List<Workspace>();
        var total = 0;
        foreach (var source in Array(Get(main, "spaces")).Take(MaximumSpaces))
        {
            var profile = Profile(Get(source, "profile"));
            if (!profiles.TryGetValue(profile, out var target))
                profiles[profile] = target = "Profile-" + Guid.NewGuid().ToString("N");
            var workspace = new Workspace { Name = Text(source, "title") ?? "Space", Profile = target };
            var icon = Get(Get(source, "customInfo"), "iconType");
            workspace.Icon = Symbol(Text(icon, "emoji_v2"), workspace.Name, arcIcon: Text(icon, "icon"));
            if (favorites.TryGetValue(profile, out var pins))
                foreach (var pin in pins.Take(MaximumTabs - total))
                {
                    workspace.Tabs.Add(new Tab { Url = pin.Url, Name = pin.Name, Title = pin.Title, Pinned = true });
                    total++;
                }

            var pinned = Container(source, "newContainerIDs") ?? Container(source, "containerIDs");
            if (pinned is not null)
                ReadItems(workspace, items, pinned, null, new HashSet<string>(StringComparer.Ordinal), 0, ref total);
            spaces.Add(workspace);
        }
        foreach (var space in spaces) PinTree.Normalize(space);
        return spaces;
    }

    private static void ReadItems(Workspace space, Dictionary<string, JsonElement> items, string id, Guid? parent,
        HashSet<string> visited, int depth, ref int count)
    {
        if (depth >= 64) return;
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
        var title = Text(tab, "savedTitle") ?? label ?? url.IdnHost;
        return new Tab { Url = url.AbsoluteUri, Title = title, Name = label == title ? null : label,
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
        if (value.ValueKind != JsonValueKind.String || value.GetString() is not { } text) return null;
        text = Address.Clean(text).Trim();
        return text.Length == 0 ? null : text[..Math.Min(text.Length, limit)];
    }

    public static Uri? Page(string? input)
    {
        if (!Uri.TryCreate(input, UriKind.Absolute, out var url) || url.Scheme is not ("http" or "https")) return null;
        return Address.WithoutCredentials(url);
    }
}
