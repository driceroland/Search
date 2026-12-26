using System.Globalization;
using System.Text;
using System.Text.Json.Serialization;

namespace Search.Core;

public enum TileProblem { Empty, TooLong, Scheme, NotAddress, Credentials, Full, Already }

public static partial class TileAddress
{

    public static string Describe(TileProblem problem) => problem switch
    {
        TileProblem.Empty => "Type the site’s address.",
        TileProblem.TooLong => "That address is too long for a tile.",
        TileProblem.Scheme => "Only a website’s address, http or https, can be a tile.",
        TileProblem.Credentials => "An address with a name or password in it can’t be a tile.",
        TileProblem.Full => $"There’s room for {HomeTiles.Most} tiles.",
        TileProblem.Already => "That site is a tile already.",
        _ => "That isn’t a website’s address."
    };

    public static TileProblem? Read(string typed, out Uri url)
    {
        url = null!;
        var text = typed.Trim();
        if (text.Length == 0) return TileProblem.Empty;
        if (Encoding.UTF8.GetByteCount(text) > Most) return TileProblem.TooLong;
        if (Uri.TryCreate(text, UriKind.Absolute, out var exact) && exact.Scheme is "http" or "https" &&
            Check(exact) is { } problem) return problem;
        if (Address.TryNavigate(text, out url)) return Check(url);
        var colon = text.IndexOf(':');
        if (colon > 0 && Uri.CheckSchemeName(text[..colon]) &&
            !text[..colon].Equals("http", StringComparison.OrdinalIgnoreCase) &&
            !text[..colon].Equals("https", StringComparison.OrdinalIgnoreCase))
        {
            var rest = text.AsSpan(colon + 1);
            var port = 0;
            while (port < rest.Length && char.IsAsciiDigit(rest[port])) port++;
            if (port == 0 || port < rest.Length && !"/?#".Contains(rest[port])) return TileProblem.Scheme;
        }
        return TileProblem.NotAddress;
    }

    public static TileProblem? Check(Uri url)
    {
        if (!url.IsAbsoluteUri || url.Scheme is not ("http" or "https")) return TileProblem.Scheme;
        if (url.UserInfo.Length != 0 || url.GetLeftPart(UriPartial.Authority).Contains('@')) return TileProblem.Credentials;
        if (url.Host.Length == 0) return TileProblem.NotAddress;
        if (Encoding.UTF8.GetByteCount(url.AbsoluteUri) > Most) return TileProblem.TooLong;
        return null;
    }

    public static string Shown(Uri url)
    {
        var host = url.IdnHost;
        if (host.StartsWith("www.", StringComparison.OrdinalIgnoreCase) && host.Count(c => c == '.') > 1)
            host = host[4..];
        if (url.HostNameType == UriHostNameType.IPv6) host = "[" + host.Trim('[', ']') + "]";
        return (InternationalDomain.Displayed(host) ?? host) + (url.IsDefaultPort ? "" : ":" + url.Port);
    }
}

public static partial class TileName
{

    public static string Clean(string text)
    {
        var output = new StringBuilder();
        var space = false;
        foreach (var character in text)
        {
            if (character is '\u200e' or '\u200f' or >= '\u202a' and <= '\u202e' or >= '\u2066' and <= '\u2069') continue;
            if (char.IsControl(character) || char.IsWhiteSpace(character)) { space = true; continue; }
            if (space && output.Length > 0) output.Append(' ');
            space = false;
            output.Append(character);
        }
        var name = output.ToString();
        if (name.Length <= Most) return name;
        var characters = StringInfo.ParseCombiningCharacters(name);
        return characters.Length <= Most ? name : name[..characters[Most]];
    }
}

public static partial class HomeTiles
{

    public static bool Showing(bool enabled, bool blank, bool launching, bool inline, string typed) =>
        enabled && !inline && typed.Length == 0 && (blank || launching);

    public static bool Editable(Preferences prefs, bool isPrivate) => prefs.HomeTiles && !isPrivate;

    public static string Label(Bookmark tile) => tile.Unnamed && Uri.TryCreate(tile.Url, UriKind.Absolute, out var url)
        ? TileAddress.Shown(url) : TileName.Clean(tile.Title);

    public static string Letter(string label)
    {
        var characters = StringInfo.GetTextElementEnumerator(label);
        while (characters.MoveNext())
        {
            var character = characters.GetTextElement();
            if (Rune.TryGetRuneAt(character, 0, out var first) && (Rune.IsLetter(first) || Rune.IsNumber(first)))
                return character.ToUpperInvariant();
        }
        return "·";
    }

    public static Tab? MatchingPin(Uri url, IEnumerable<Tab> pins)
    {
        var destination = url.AbsoluteUri.TrimEnd('/');
        var visible = pins.Where(tab => tab.IsPin && !tab.Private && !tab.PutDown).ToArray();
        bool Matches(string? address) => Uri.TryCreate(address, UriKind.Absolute, out var page) &&
            page.AbsoluteUri.TrimEnd('/') == destination;
        return visible.FirstOrDefault(tab => Matches(tab.SharedPinUrl ?? tab.PinHome)) ??
            visible.FirstOrDefault(tab => Matches(tab.Url));
    }

    public readonly record struct Row(int First, int Count, double Width);

    public static IReadOnlyList<Row> Rows(IReadOnlyList<double> widths, double width)
    {
        var lines = new List<Row>();
        var start = 0;
        var used = 0d;
        for (var index = 0; index < widths.Count; index++)
        {
            var chip = widths[index];
            if (index > start && used + Gap + chip > width)
            {
                lines.Add(new Row(start, index - start, used));
                start = index;
            }
            used = index == start ? chip : used + Gap + chip;
        }
        if (widths.Count > start) lines.Add(new Row(start, widths.Count - start, used));
        return lines;
    }

    public static double Height(IReadOnlyList<double> widths, double width) => Height(Rows(widths, width).Count);

    public static double Height(int rows)
    {
        return rows == 0 ? 0 : rows * ChipHeight + (rows - 1) * Gap;
    }
}

public sealed partial class Library
{
    // At most twelve 32x32 Pbgra32 thumbnails (48 KiB decoded) per profile.
    // Keep pixels rather than untrusted image containers or network responses.
    public const int TileIconSide = 32;
    public const int TileIconBytes = TileIconSide * TileIconSide * 4;
    private readonly Dictionary<string, byte[]> savedTileIcons = new(StringComparer.Ordinal);

    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public Dictionary<string, string>? HomeTileIcons
    {
        get
        {
            PruneTileIcons();
            return savedTileIcons.Count == 0 ? null : savedTileIcons.ToDictionary(
                item => item.Key, item => Convert.ToBase64String(item.Value), StringComparer.Ordinal);
        }
        set
        {
            savedTileIcons.Clear();
            if (value == null) return;
            // JSON fields can arrive before Bookmarks. Only consult the tree
            // after loading, when an icon is read or the library is saved.
            foreach (var (url, encoded) in value.Take(HomeTiles.Most))
            {
                if (url.Length > TileAddress.Most || encoded?.Length != 4 * ((TileIconBytes + 2) / 3)) continue;
                var pixels = new byte[TileIconBytes];
                if (Convert.TryFromBase64String(encoded, pixels, out var length) && length == TileIconBytes)
                    savedTileIcons[url] = pixels;
            }
        }
    }

    public bool IsHomeTile(Uri page) => TileAddress.Check(page) == null &&
        Tiles().Any(item => new Uri(item.Url).AbsoluteUri == page.AbsoluteUri);

    public void PruneTileIcons()
    {
        if (savedTileIcons.Count == 0) return;
        var addresses = Tiles().Select(item => new Uri(item.Url).AbsoluteUri).ToHashSet(StringComparer.Ordinal);
        foreach (var old in savedTileIcons.Keys.Where(key => !addresses.Contains(key)).ToArray()) savedTileIcons.Remove(old);
    }

    public byte[]? TileIcon(Uri page) => page.IsAbsoluteUri && savedTileIcons.TryGetValue(page.AbsoluteUri, out var pixels) && IsHomeTile(page)
        ? pixels.ToArray() : null;

    public bool RememberTileIcon(Uri page, ReadOnlySpan<byte> pixels, bool isPrivate)
    {
        if (isPrivate || pixels.Length != TileIconBytes || !IsHomeTile(page)) return false;
        if (savedTileIcons.TryGetValue(page.AbsoluteUri, out var before) && pixels.SequenceEqual(before)) return false;
        if (savedTileIcons.Count >= HomeTiles.Most) PruneTileIcons();
        savedTileIcons[page.AbsoluteUri] = pixels.ToArray();
        return true;
    }

    public IReadOnlyList<Bookmark> Tiles() =>
        HomeGrid.Sites(this, HomeTiles.Most, url => TileAddress.Check(url) == null);

    public bool CanAddTile(string page)
    {
        if (TileAddress.Read(page, out var url) != null) return false;
        var tiles = Tiles();
        return tiles.Count < HomeTiles.Most && tiles.All(item => new Uri(item.Url).AbsoluteUri != url.AbsoluteUri);
    }

    // Tiles and bookmarks share the same profile tree. An ordinary bookmark
    // elsewhere can be a tile too. Only duplicates in Home are refused.
    public TileProblem? SaveTile(string name, string typed, Bookmark? original = null)
    {
        var unchanged = original != null && Uri.TryCreate(original.Url, UriKind.Absolute, out var previous) &&
            TileAddress.Check(previous) == null && Address.Editable(previous) == typed;
        if (TileAddress.Read(unchanged ? original!.Url : typed, out var url) is { } problem) return problem;
        var tiles = Tiles();
        if (original == null && tiles.Count >= HomeTiles.Most) return TileProblem.Full;
        if (original != null && !tiles.Any(item => ReferenceEquals(item, original))) return TileProblem.NotAddress;
        if (tiles.Any(item => !ReferenceEquals(item, original) && new Uri(item.Url).AbsoluteUri == url.AbsoluteUri))
            return TileProblem.Already;

        var root = Root();
        var folder = HomeGrid.Folder(root.Items) ?? NewFolder(root, "Home");
        if (folder == null) return TileProblem.NotAddress;
        var title = TileName.Clean(name);
        var site = new Bookmark(title.Length == 0 ? TileAddress.Shown(url) : title,
            unchanged ? original!.Url : url.AbsoluteUri, folder.Path);
        var row = BookmarkNode.Page(site);
        if (original == null)
        {
            var after = tiles.Count == 0 ? -1 : folder.Items.FindLastIndex(item => ReferenceEquals(item.Site, tiles[^1]));
            folder.Items.Insert(after < 0 ? folder.Items.Count : after + 1, row);
        }
        else
        {
            if (FindSite(folder, original) is not { } target) return TileProblem.NotAddress;
            folder.Items[folder.Items.IndexOf(target)] = row;
        }
        Keep(root.Items);
        PruneTileIcons();
        return null;
    }

    public bool RemoveTile(Bookmark tile)
    {
        if (!Tiles().Any(item => ReferenceEquals(item, tile)) || !RemoveBookmark(tile)) return false;
        PruneTileIcons();
        return true;
    }

    public bool MoveTile(Bookmark tile, int place)
    {
        var tiles = Tiles();
        if (!tiles.Any(item => ReferenceEquals(item, tile))) return false;
        var target = tiles[Math.Clamp(place, 0, tiles.Count - 1)];
        if (ReferenceEquals(target, tile)) return false;
        var root = Root();
        if (HomeGrid.Folder(root.Items) is not { } folder || FindSite(folder, tile) is not { } row ||
            FindSite(folder, target) is not { } destination) return false;
        var index = folder.Items.IndexOf(destination);
        Transfer(row, folder, folder, index + (index > folder.Items.IndexOf(row) ? 1 : 0));
        Keep(root.Items);
        return true;
    }
}
