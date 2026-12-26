using System.Globalization;
using System.Net;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.Json.Serialization.Metadata;

namespace Search.Core;

public static class SpacesExport
{
    public const string Format = "search-spaces";
    public const int Version = 1;
    public const int Limit = 32 * 1024 * 1024;
    private const int FolderDepth = 64;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        TypeInfoResolver = new DefaultJsonTypeInfoResolver
        {
            Modifiers = { static info =>
            {
                var index = 0;
                foreach (var field in info.Properties.OrderBy(field => field.Name, StringComparer.Ordinal))
                    field.Order = index++;
            } }
        },
        WriteIndented = true,
    };

    public sealed record Bundle(IReadOnlyList<Profile> Profiles)
    {
        public string Format { get; init; } = SpacesExport.Format;
        public int Version { get; init; } = SpacesExport.Version;
        public string Exported { get; init; } = DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture);
    }

    public sealed record Profile(string Name, IReadOnlyList<Pin> EverySpace, IReadOnlyList<Space> Spaces);

    public sealed record Space(string Name)
    {
        public int Colour { get; init; }
        public string? Icon { get; init; }
        public SpaceGradient? Gradient { get; init; }
        public string? WindowsColour { get; init; }
        public IReadOnlyList<Pin> Pins { get; init; } = [];
        public IReadOnlyList<Folder> Folders { get; init; } = [];
        public IReadOnlyList<Tab> Tabs { get; init; } = [];
        public IReadOnlyList<Group> Groups { get; init; } = [];
    }

    public sealed record Pin(string Title, string Url, bool Listed = false, string? Folder = null);
    public sealed record Folder(string Id, string Name, string? Parent = null, int? Color = null,
        string? Feed = null, IReadOnlyList<Link>? Items = null);
    public sealed record Link(string Title, string Url);
    public sealed record Tab(string Title, string Url, string? Group = null);
    public sealed record Group(string Id, string Name);

    public static Bundle Gather(IEnumerable<WindowSession> windows, Func<string, Library> library)
    {
        var profiles = windows.Where(window => !window.PrivateWindow).SelectMany(window => window.Spaces)
            .GroupBy(space => space.Profile).ToArray();
        var output = new List<Profile>(profiles.Length);
        foreach (var profile in profiles)
        {
            var data = library(profile.Key);
            var shared = data.SharedPins.Select(pin => SafeUrl(pin.Url) is { } url ? pin with { Url = url } : null)
                .OfType<Pin>().ToArray();
            var name = data.ProfileLabel ?? (profile.Key == "Default" ? "Personal" : profile.First().Name);
            var spaces = profile.GroupBy(space => space.Id)
                .Select(rows => GatherSpace(rows.First(), rows))
                .ToArray();
            output.Add(new Profile(name, shared, spaces));
        }
        return new Bundle(output);
    }

    private static Space GatherSpace(Workspace workspace, IEnumerable<Workspace> rows)
    {
        // A shared pin's definition is already in Every Space. Its live tab may be several
        // pages away from home, including while its definition is changing in another window.
        var tabRows = rows.SelectMany(row => row.Tabs)
            .Where(tab => !tab.Private && tab.SharedPinUrl == null).ToArray();
        var groups = rows.SelectMany(row => row.Groups).DistinctBy(group => group.Id).ToDictionary(group => group.Id);
        var usedFolders = GroupAncestors(groups, tabRows.Where(tab => tab.Pinned).Select(tab => tab.GroupId)
            .Concat(groups.Values.Where(group => group.PinFolder).Select(group => (Guid?)group.Id)));
        var pinned = new List<Pin>();
        var open = new List<Tab>();
        var usedGroups = new HashSet<Guid>();
        var seen = new HashSet<Guid>();
        foreach (var tab in tabRows)
        {
            if (SafeUrl(tab.Pinned ? tab.PinHome ?? tab.Url : tab.Url, allowFile: true) is not { } address ||
                !seen.Add(tab.Id))
                continue;
            if (tab.Pinned)
            {
                var folder = tab.GroupId is Guid id && usedFolders.Contains(id) ? id.ToString() : null;
                var name = string.IsNullOrWhiteSpace(tab.Name) ? tab.PinTitle ?? tab.Title ?? Address.Display(address) : tab.Name.Trim();
                pinned.Add(new Pin(name, address, tab.PinnedAsRow || folder is not null, folder));
            }
            else
            {
                string? group = null;
                if (tab.GroupId is Guid id && groups.ContainsKey(id))
                {
                    usedGroups.Add(id);
                    group = id.ToString();
                }
                open.Add(new Tab(tab.Label, address, group));
            }
        }
        var colour = SpacePalette.Index(workspace.Color);
        return new Space(workspace.Name)
        {
            Colour = colour, Icon = workspace.Icon, Gradient = workspace.Gradient,
            WindowsColour = colour == 0 && workspace.Color.Length != 0 ? workspace.Color : null,
            Pins = pinned, Tabs = open,
            Folders = groups.Values.Where(group => usedFolders.Contains(group.Id)).Select(group =>
                new Folder(group.Id.ToString(), group.Name,
                    group.ParentId is Guid parent && usedFolders.Contains(parent) ? parent.ToString() : null, group.FolderColour,
                    SafeUrl(group.FeedUrl), group.IsLive ? (group.Items ?? []).Select(item =>
                        SafeUrl(item.Link) is { } link ? new Link(item.Title, link) : null).OfType<Link>().ToArray() : null)).ToArray(),
            Groups = groups.Values.Where(group => usedGroups.Contains(group.Id))
                .Select(group => new Group(group.Id.ToString(), group.Name)).ToArray(),
        };
    }

    private static HashSet<Guid> GroupAncestors(Dictionary<Guid, TabGroup> groups, IEnumerable<Guid?> roots)
    {
        var known = new HashSet<Guid>();
        foreach (var root in roots)
            for (var id = root; id is Guid next && groups.TryGetValue(next, out var group) && known.Add(next); id = group.ParentId)
            {
                // Including ancestors keeps a pin's whole folder path.
            }
        return known;
    }

    public static byte[] Json(Bundle bundle)
    {
        var bytes = JsonSerializer.SerializeToUtf8Bytes(bundle, JsonOptions);
        if (bytes.Length > Limit) throw new InvalidDataException("This Search spaces file is larger than 32 MiB.");
        return bytes;
    }

    public static Bundle Read(ReadOnlyMemory<byte> data)
    {
        if (data.Length > Limit) throw new InvalidDataException("This Search spaces file is larger than 32 MiB.");
        if (data.Span.StartsWith(Encoding.UTF8.Preamble)) data = data[Encoding.UTF8.Preamble.Length..];
        using var document = JsonDocument.Parse(data);
        var root = document.RootElement;
        if (Text(root, "format") != Format || Integer(root, "version") != Version ||
            ImportArc.Get(root, "profiles").ValueKind != JsonValueKind.Array)
            throw new InvalidDataException("Choose a Search v1 spaces file.");
        var profiles = Items(root, "profiles").Select(profile => new Profile(Text(profile, "name") ?? "Personal",
            ReadPins(profile, "everySpace"), Items(profile, "spaces").Select(ReadSpace).ToArray())).ToArray();
        var bundle = new Bundle(profiles);
        return DateTimeOffset.TryParse(Text(root, "exported"), CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var time)
            ? bundle with { Exported = time.UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture) } : bundle;
    }

    private static Space ReadSpace(JsonElement source) => new(Text(source, "name") ?? "Space")
    {
        Colour = Integer(source, "colour") ?? 0, Icon = Text(source, "icon"),
        WindowsColour = OKLab.Parse(Text(source, "windowsColour"))?.Hex(), Gradient = ReadGradient(ImportArc.Get(source, "gradient")),
        Pins = ReadPins(source, "pins"),
        Folders = Items(source, "folders").Select(ReadFolder).OfType<Folder>().DistinctBy(folder => folder.Id).ToArray(),
        Tabs = Items(source, "tabs").Select(item => ReadLink(item) is { } link
            ? new Tab(link.Title, link.Url, Text(item, "group")) : null).OfType<Tab>().ToArray(),
        Groups = Items(source, "groups").Select(item => Text(item, "id") is { } id
            ? new Group(id, Text(item, "name") ?? "Group") : null).OfType<Group>().DistinctBy(group => group.Id).ToArray(),
    };

    private static Pin[] ReadPins(JsonElement source, string key) =>
        Items(source, key).Select(item => ReadLink(item) is { } link
            ? new Pin(link.Title, link.Url, ImportArc.Get(item, "listed").ValueKind == JsonValueKind.True, Text(item, "folder"))
            : null).OfType<Pin>().ToArray();

    private static Folder? ReadFolder(JsonElement item) => Text(item, "id") is { } id
        ? new Folder(id, Text(item, "name") ?? "Folder", Text(item, "parent"), Integer(item, "color"),
            SafeUrl(Text(item, "feed", 32768)), ImportArc.Get(item, "items").ValueKind == JsonValueKind.Array
                ? Items(item, "items").Select(ReadLink).OfType<Link>().ToArray() : null)
        : null;

    private static Link? ReadLink(JsonElement item) =>
        SafeUrl(Text(item, "url", 32768), allowFile: true) is { } url
            ? new Link(Text(item, "title") ?? new Uri(url).Host, url) : null;

    private static SpaceGradient? ReadGradient(JsonElement source)
    {
        var colours = Items(source, "colours").Where(value => value.ValueKind == JsonValueKind.String)
            .Select(value => value.GetString()!);
        var angle = ImportArc.Get(source, "angle");
        var grain = ImportArc.Get(source, "grain").ValueKind == JsonValueKind.True;
        return SpaceGradient.From(colours, angle.ValueKind == JsonValueKind.Number && angle.TryGetDouble(out var number) ? number : 135, grain);
    }

    private static IEnumerable<JsonElement> Items(JsonElement source, string key) => ImportArc.Array(ImportArc.Get(source, key));
    private static string? Text(JsonElement source, string key, int limit = 300) => ImportArc.Text(source, key, limit);
    private static int? Integer(JsonElement source, string key) =>
        ImportArc.Get(source, key) is { ValueKind: JsonValueKind.Number } number && number.TryGetInt32(out var value) ? value : null;

    private static string? SafeUrl(string? source, bool allowFile = false)
    {
        if (ImportArc.Page(source) is { } web) return web.AbsoluteUri;
        return allowFile && Uri.TryCreate(source, UriKind.Absolute, out var local) && local.IsFile ? local.AbsoluteUri : null;
    }

    internal static IEnumerable<(Folder Folder, string Parent)> FolderOrder(Space space)
    {
        var folders = space.Folders.DistinctBy(folder => folder.Id).ToDictionary(folder => folder.Id);
        var children = folders.Values.ToLookup(folder => folder.Parent is { } parent && folders.ContainsKey(parent) ? parent : "");
        return Walk(parent: "", depth: 0);

        IEnumerable<(Folder, string)> Walk(string parent, int depth)
        {
            if (depth >= FolderDepth) yield break;
            foreach (var folder in children[parent])
            {
                yield return (folder, parent);
                foreach (var inner in Walk(folder.Id, depth + 1)) yield return inner;
            }
        }
    }

    public static string Html(Bundle bundle)
    {
        var output = new StringBuilder("""
            <!DOCTYPE NETSCAPE-Bookmark-file-1>
            <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
            <TITLE>Bookmarks</TITLE>
            <H1>Spaces</H1>
            <DL><p>
            """).Append('\n');
        var multiple = bundle.Profiles.Count > 1;
        foreach (var profile in bundle.Profiles.Where(profile => profile.EverySpace.Count > 0))
            WriteFolder(1, multiple ? $"Every Space ({profile.Name})" : "Every Space", () =>
            {
                foreach (var pin in profile.EverySpace) WriteLink(2, pin.Title, pin.Url);
            });
        foreach (var space in bundle.Profiles.SelectMany(profile => profile.Spaces))
            WriteFolder(1, space.Name, () => WriteSpace(space));
        return output.Append("</DL><p>\n").ToString();

        void WriteSpace(Space space)
        {
            var children = FolderOrder(space).ToLookup(entry => entry.Parent, entry => entry.Folder);
            var known = space.Folders.Select(folder => folder.Id).ToHashSet(StringComparer.Ordinal);
            var rows = space.Pins.Where(pin => pin.Listed)
                .ToLookup(pin => pin.Folder is { } id && known.Contains(id) ? id : "");
            foreach (var pin in space.Pins.Where(pin => !pin.Listed)) WriteLink(2, pin.Title, pin.Url);
            WriteRows("", 2);
            if (space.Tabs.Count == 0) return;
            var groups = space.Groups.DistinctBy(group => group.Id).ToDictionary(group => group.Id);
            var tabs = space.Tabs.ToLookup(tab => tab.Group is { } id && groups.ContainsKey(id) ? id : "");
            WriteFolder(2, "Open Tabs", () =>
            {
                foreach (var group in groups.Values)
                    WriteFolder(3, group.Name, () =>
                    {
                        foreach (var tab in tabs[group.Id]) WriteLink(4, tab.Title, tab.Url);
                    });
                foreach (var tab in tabs[""]) WriteLink(3, tab.Title, tab.Url);
            });

            void WriteRows(string parent, int depth)
            {
                foreach (var child in children[parent])
                    WriteFolder(depth, child.Name, () =>
                    {
                        WriteRows(child.Id, depth + 1);
                        foreach (var item in child.Items ?? []) WriteLink(depth + 1, item.Title, item.Url);
                    });
                foreach (var pin in rows[parent]) WriteLink(depth, pin.Title, pin.Url);
            }
        }

        void Line(int depth, string line) => output.Append(' ', depth * 4).Append(line).Append('\n');

        void WriteLink(int depth, string title, string input)
        {
            if (SafeUrl(input, allowFile: true) is { } url)
                Line(depth, $"<DT><A HREF=\"{WebUtility.HtmlEncode(url)}\">{WebUtility.HtmlEncode(title.Length == 0 ? url : title)}</A>");
        }

        void WriteFolder(int depth, string title, Action contents)
        {
            Line(depth, $"<DT><H3>{WebUtility.HtmlEncode(title)}</H3>");
            Line(depth, "<DL><p>");
            contents();
            Line(depth, "</DL><p>");
        }
    }
}
