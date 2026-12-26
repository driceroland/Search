using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed record VeilShape(
    [property: JsonPropertyName("width")] double? Width = null,
    [property: JsonPropertyName("height")] double? Height = null,
    [property: JsonPropertyName("dx")] double? Dx = null,
    [property: JsonPropertyName("dy")] double? Dy = null)
{
    [JsonIgnore] public bool Moved => Dx != null || Dy != null;
    [JsonIgnore] public bool Resized => Width != null || Height != null;
    [JsonIgnore] public string Done => Moved ? Resized ? "Moved and resized" : "Moved" : "Resized";
    internal bool Valid => (Moved || Resized) && Width is not <= 0 && Height is not <= 0 &&
        new[] { Width, Height, Dx, Dy }.All(v => !v.HasValue || double.IsFinite(v.Value));

    public VeilShape Over(VeilShape? old) => new(Width ?? old?.Width, Height ?? old?.Height, Dx ?? old?.Dx, Dy ?? old?.Dy);
}

public sealed record Veil(
    [property: JsonPropertyName("selector")] string Selector,
    [property: JsonPropertyName("label")] string Label,
    [property: JsonPropertyName("note")] string? Note = null,
    [property: JsonPropertyName("date")] double Date = 0,
    [property: JsonPropertyName("print")] string? Print = null,
    [property: JsonPropertyName("family")] string? Family = null,
    [property: JsonPropertyName("shape")] VeilShape? Shape = null)
{
    // Match the stable DOM marker used by the macOS picker.
    [JsonIgnore] public string Key
    {
        get
        {
            uint hash = 2166136261;
            foreach (var b in Encoding.UTF8.GetBytes(Selector + "\n" + Print))
                hash = unchecked((hash ^ b) * 16777619);
            const string digits = "0123456789abcdefghijklmnopqrstuvwxyz";
            var result = "";
            do { result = digits[(int)(hash % 36)] + result; hash /= 36; } while (hash != 0);
            return "v" + result;
        }
    }

    [JsonIgnore] public string Target => Print == null ? Selector : $"[data-office-veiled~=\"{Key}\"]";

    [JsonIgnore] public string Rule
    {
        get
        {
            var rule = Shape == null ? Curtain.Rule(Target) : Curtain.ShapeRule(Target, Shape);
            if (Print == null) return rule;
            var guard = JsonSerializer.Serialize(new { k = Key, s = Selector, p = Print, f = Family ?? "" });
            return "/*office-guard " + guard.Replace("/", @"\/") + "*/\n" + rule;
        }
    }

    internal bool Valid => !string.IsNullOrWhiteSpace(Selector) && Label != null && double.IsFinite(Date) &&
        Selector.IndexOfAny(['{', '}', ';', '\r', '\n', '\0']) < 0 && !Selector.Contains("/*") && Shape?.Valid != false;
}

public sealed class Curtain
{
    private readonly Dictionary<string, List<Veil>> byHost = new(StringComparer.OrdinalIgnoreCase);
    public bool Dirty { get; private set; }

    public Curtain(Store? store = null)
    {
        if (store == null) return;
        foreach (var (site, veils) in store.Read("hidden", () => new Dictionary<string, List<Veil>>()))
            if (veils != null && Clean(site) is { } host)
                foreach (var veil in veils)
                    if (veil is { Valid: true }) Add(veil, host);
        Dirty = false;
    }

    public static string? Host(Uri? url) => SiteStyles.Host(url);
    private static string? Clean(string site) =>
        Uri.TryCreate("https://" + site + "/", UriKind.Absolute, out var url) &&
        url.UserInfo.Length == 0 && url.AbsolutePath == "/" && url.Query.Length == 0 && url.Fragment.Length == 0
            ? Host(url) : null;

    // Selectors from older Windows builds are still owned by their profile.
    // Show them first so undo starts with recent picks.
    public IReadOnlyList<Veil> Veils(string? host, Library? profile = null)
    {
        if (host == null) return [];
        var saved = byHost.GetValueOrDefault(host) ?? [];
        if (profile == null) return saved;
        var old = profile.Sites.Where(s => s.Value.Hidden.Count > 0 && Clean(s.Key) == host)
            .SelectMany(s => s.Value.Hidden).Select(s => new Veil(s, s)).Where(v => v.Valid)
            .Where(v => !saved.Any(s => s.Selector == v.Selector)).DistinctBy(v => v.Selector);
        return [.. old, .. saved];
    }

    private bool Add(Veil veil, string host)
    {
        var list = byHost.GetValueOrDefault(host) ?? [];
        if (list.Any(v => v.Selector == veil.Selector)) return false;
        list.Add(veil);
        byHost[host] = list;
        return Dirty = true;
    }

    public bool Hide(Veil veil, string site)
        => veil.Valid && veil.Shape == null && Clean(site) is { } host && Add(veil, host);

    public static List<Veil>? Reshaped(Veil veil, IReadOnlyList<Veil> list)
    {
        if (!veil.Valid || veil.Shape == null) return null;
        var old = list.FirstOrDefault(v => v.Selector == veil.Selector);
        if (old is { Shape: null }) return null;
        var shape = veil.Shape.Over(old?.Shape);
        return [.. list.Where(v => v.Selector != veil.Selector),
            veil with { Shape = shape, Label = shape.Done + " · " + veil.Label }];
    }

    public bool Shape(Veil veil, string site)
    {
        if (Clean(site) is not { } host || Reshaped(veil, byHost.GetValueOrDefault(host) ?? []) is not { } next)
            return false;
        byHost[host] = next;
        return Dirty = true;
    }

    public void Restore(string host, Veil? veil = null, Library? profile = null)
    {
        bool Match(string selector) => veil == null || selector == veil.Selector;
        if (byHost.TryGetValue(host, out var list))
        {
            if (list.RemoveAll(row => Match(row.Selector)) != 0) Dirty = true;
            if (list.Count == 0) byHost.Remove(host);
        }
        if (profile == null) return;
        foreach (var (name, site) in profile.Sites)
            if (site.Hidden.Count > 0 && Clean(name) == host) site.Hidden.RemoveAll(Match);
    }

    public Veil? Undo(string host, Library? profile = null)
    {
        var last = Veils(host, profile).LastOrDefault();
        if (last != null) Restore(host, last, profile);
        return last;
    }

    public string Css(string? host, Library? profile = null, string? without = null) =>
        string.Join("\n", Veils(host, profile).Where(v => v.Selector != without).Select(v => v.Rule));

    public Dictionary<string, string> Sheets(Library profile) => byHost.Keys
        .Concat(profile.Sites.Where(s => s.Value.Hidden.Count > 0).Select(s => Clean(s.Key)).OfType<string>())
        .Distinct().ToDictionary(host => host, host => Css(host, profile));

    public void Write(Store store)
    {
        if (!Dirty) return;
        store.Write("hidden", byHost);
        Dirty = false;
    }

    private static string Strong(string selector) =>
        $":is({selector}):not(#office-veiled):not(#office-veiled):not(#office-veiled)";

    public static string Rule(string selector) => Strong(selector) + " { display: none !important; }";

    public static string ShapeRule(string selector, VeilShape shape)
    {
        static string Px(double value) => FormattableString.Invariant($"{Math.Round(value, MidpointRounding.AwayFromZero):0}px");
        var parts = new List<string>();
        if (shape.Resized) parts.Add("box-sizing: border-box");
        if (shape.Width is { } width)
            parts.AddRange(["width: " + Px(width), "max-width: none", "min-width: 0", "flex: none"]);
        if (shape.Height is { } height)
            parts.AddRange(["height: " + Px(height), "max-height: none", "min-height: 0"]);
        if (shape.Moved) parts.Add($"translate: {Px(shape.Dx ?? 0)} {Px(shape.Dy ?? 0)}");
        return Strong(selector) + " { " + string.Join(" !important; ", parts) + " !important; }";
    }
}
