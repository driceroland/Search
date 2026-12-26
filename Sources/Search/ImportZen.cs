using System.Buffers.Binary;
using System.Text.Json;
using static Search.Core.ImportArc;

namespace Search.Core;

public static class ImportZen
{
    private const int UnpackedLimit = 160 * 1024 * 1024;

    public static IReadOnlyList<Workspace> Read(ReadOnlyMemory<byte> file)
    {
        if (file.Length > MaximumInput) throw new InvalidDataException("This session file is too large.");
        var data = file.Span.StartsWith("mozLz40\0"u8) ? Decode(file.Span) : file;
        using var json = JsonDocument.Parse(data);
        var root = json.RootElement;
        var spaces = new Dictionary<string, Workspace>(StringComparer.Ordinal);
        foreach (var (id, source) in Index(Array(Get(root, "spaces")).Take(MaximumSpaces), "uuid"))
        {
            var name = Text(source, "name") ?? "Space";
            var icon = Text(source, "icon")?.Trim();
            var picture = icon?.EndsWith(".svg", StringComparison.Ordinal) == true
                ? icon[(icon.LastIndexOf('/') + 1)..^4] : null;
            spaces.Add(id, new Workspace { Name = name, Color = Colors(source),
                Icon = Symbol(picture == null && icon?.Length <= 16 ? icon : null, name, zenIcon: picture) });
        }
        if (spaces.Count == 0) throw new InvalidDataException("The file doesn't contain Zen workspaces.");

        var folders = Index(Array(Get(root, "folders")), "id");
        var groups = Index(Array(Get(root, "groups")), "id");
        var essentials = new List<Tab>();
        var lookup = new Dictionary<(Workspace, string), TabGroup>();
        var firstSpace = spaces.Values.First();
        var count = 0;
        foreach (var raw in Array(Get(root, "tabs")))
        {
            if (count >= MaximumTabs) break;
            if (Flag(raw, "zenIsGlance") || Flag(raw, "zenIsEmpty") || Text(raw, "zenLiveFolderItemId") is not null)
                continue;
            var history = Array(Get(raw, "entries")).ToArray();
            var index = Get(raw, "index");
            var selected = index.ValueKind == JsonValueKind.Number && index.TryGetInt32(out var step) ? step : history.Length;
            var page = history.Length > 0 ? history[Math.Clamp(selected, 1, history.Length) - 1] : default;
            var essential = Flag(raw, "zenEssential");
            var pinned = essential || Flag(raw, "pinned");
            var pinnedPage = pinned ? Get(Get(raw, "_zenPinnedInitialState"), "entry") : default;
            if ((Page(Text(pinnedPage, "url", 32768)) ?? Page(Text(page, "url", 32768))) is not { } address)
                continue;
            var tab = new Tab
            {
                Url = address.AbsoluteUri, Title = Text(pinnedPage, "title") ?? Text(page, "title") ?? address.IdnHost,
                Name = Text(raw, "zenStaticLabel"), Pinned = pinned, PinnedAsRow = pinned && !essential
            };
            if (essential)
            {
                if (essentials.Count < 100 && !essentials.Any(other => other.Url == tab.Url)) { essentials.Add(tab); count++; }
                continue;
            }
            var owner = Text(raw, "zenWorkspace") ?? Text(Get(raw, "attributes"), "zen-workspace-id");
            var space = owner is not null && spaces.TryGetValue(owner, out var current) ? current : firstSpace;
            var groupId = Text(raw, "groupId");
            if (pinned)
            {
                var chain = new Stack<(string Id, string Name)>();
                var seen = new HashSet<string>(StringComparer.Ordinal);
                var live = false;
                for (var id = groupId; id is not null && seen.Count < 64 && seen.Add(id) && folders.TryGetValue(id, out var folder);
                    id = Text(folder, "parentId"))
                {
                    live |= Flag(folder, "isLiveFolder");
                    if (!Flag(folder, "splitViewGroup")) chain.Push((id, Text(folder, "name") ?? "Folder"));
                }
                if (live) continue;
                foreach (var entry in chain)
                    tab.GroupId = Group(space, entry.Id, entry.Name, tab.GroupId, collapsed: false);
            }
            else if (groupId is not null && groups.TryGetValue(groupId, out var group) && !Flag(group, "splitView"))
                tab.GroupId = Group(space, groupId, Text(group, "name") ?? "Group", null, Flag(group, "collapsed"));
            space.Tabs.Add(tab);
            count++;
        }

        foreach (var space in spaces.Values)
        {
            var pins = essentials.Take(MaximumTabs - count)
                .Select(tab => new Tab { Url = tab.Url, Title = tab.Title, Name = tab.Name, Pinned = true }).ToArray();
            space.Tabs.InsertRange(0, pins);
            count += pins.Length;
        }
        return spaces.Values.ToList();

        Guid Group(Workspace space, string id, string name, Guid? parent, bool collapsed)
        {
            if (!lookup.TryGetValue((space, id), out var group))
            {
                group = new TabGroup { Name = name, ParentId = parent, Collapsed = collapsed };
                lookup.Add((space, id), group);
                space.Groups.Add(group);
            }
            return group.Id;
        }
    }

    private static bool Flag(JsonElement source, string key)
    {
        var value = Get(source, key);
        return value.ValueKind == JsonValueKind.True ||
            value.ValueKind == JsonValueKind.String && value.GetString() == "true" ||
            value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out var number) && number != 0;
    }

    private static string Colors(JsonElement space)
    {
        var entries = Array(Get(Get(space, "theme"), "gradientColors")).Take(20)
            .OrderByDescending(entry => Flag(entry, "isPrimary")).Select(entry => Get(entry, "c"));
        return string.Join(", ", entries.Select(color =>
        {
            if (color.ValueKind == JsonValueKind.String && color.GetString() is { Length: 7 } hex &&
                hex[0] == '#' && hex.Skip(1).All(char.IsAsciiHexDigit)) return hex;
            var bytes = Array(color).Take(3).Select(item => item.ValueKind == JsonValueKind.Number && item.TryGetByte(out var number)
                ? (byte?)number : null).ToArray();
            return bytes.Length == 3 && bytes.All(value => value.HasValue) ? $"#{bytes[0]:X2}{bytes[1]:X2}{bytes[2]:X2}" : null;
        }).OfType<string>().Take(2));
    }

    private static byte[] Decode(ReadOnlySpan<byte> file)
    {
        if (file.Length <= 12) throw Malformed();
        var size = BinaryPrimitives.ReadUInt32LittleEndian(file[8..12]);
        if (size == 0 || size > UnpackedLimit) throw Malformed();
        var output = new byte[size];
        var position = 12;
        var written = 0;
        while (position < file.Length)
        {
            var token = file[position++];
            var literal = Length(file, ref position, token >> 4);
            if (literal > file.Length - position || literal > output.Length - written) throw Malformed();
            file.Slice(position, literal).CopyTo(output.AsSpan(written));
            position += literal;
            written += literal;
            if (position == file.Length) break;
            if (position > file.Length - 2) throw Malformed();
            var distance = BinaryPrimitives.ReadUInt16LittleEndian(file.Slice(position, 2));
            position += 2;
            var count = Length(file, ref position, token & 15) + 4;
            if (distance == 0 || distance > written || count > output.Length - written) throw Malformed();
            for (var i = 0; i < count; i++, written++)
                output[written] = output[written - distance];
        }
        return written == output.Length ? output : throw Malformed();
    }

    private static int Length(ReadOnlySpan<byte> input, ref int position, int length)
    {
        if (length != 15) return length;
        byte next;
        do
        {
            if (position == input.Length || length > UnpackedLimit) throw Malformed();
            next = input[position++];
            length += next;
        } while (next == 255);
        return length;
    }

    private static InvalidDataException Malformed() => new("The Zen session couldn't be decoded.");
}
