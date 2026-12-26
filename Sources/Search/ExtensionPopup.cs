using System.Text.Json;

namespace Search.Core;

public sealed partial record ExtensionEntry(string Name, string? Popup, string? Panel, string? Options)
{
    public bool Pinned { get; set; }
    public bool Enabled { get; set; } = true;
    public string? ActionTitle { get; init; }
    public PopupSize? Size { get; set; }

    public static ExtensionEntry Read(string title, string manifest)
    {
        using var doc = JsonDocument.Parse(manifest, new JsonDocumentOptions
        {
            AllowTrailingCommas = true, CommentHandling = JsonCommentHandling.Skip, MaxDepth = 64
        });
        var root = doc.RootElement;
        string? Value(string name, string? key = null)
        {
            if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty(name, out var item)) return null;
            if (key != null && (item.ValueKind != JsonValueKind.Object || !item.TryGetProperty(key, out item))) return null;
            return item.ValueKind == JsonValueKind.String ? item.GetString() : null;
        }
        var popup = Value("action", "default_popup") ?? Value("browser_action", "default_popup")
            ?? Value("page_action", "default_popup");
        var panel = Value("side_panel", "default_path") ?? Value("sidebar_action", "default_panel");
        var actionTitle = Value("action", "default_title") ?? Value("browser_action", "default_title")
            ?? Value("page_action", "default_title");
        return new ExtensionEntry(Address.Clean(title), popup, panel, Value("options_ui", "page") ?? Value("options_page"))
        {
            ActionTitle = actionTitle != null ? Address.Clean(actionTitle) : null,
            SiteAccess = ExtensionSiteAccess.Read(root)
        };
    }

    public static Uri? Page(string id, string? path)
    {
        if (id.Length != 32 || id.Any(c => c is < 'a' or > 'p') || string.IsNullOrWhiteSpace(path) ||
            path.Length > 4096 || path.Any(c => char.IsControl(c) || c == '\\') ||
            path.StartsWith("//", StringComparison.Ordinal)) return null;
        var file = Uri.UnescapeDataString(path.Split('?', '#')[0]);
        if (file.Trim('/').Length == 0 || file.Contains(':') || file.Contains('\\') || file.Contains("//") ||
            file.Split('/').Any(piece => piece == ".." || piece.Any(char.IsControl))) return null;
        var root = new Uri("chrome-extension://" + id + "/");
        return Uri.TryCreate(root, path, out var page) && Owns(id, page) ? page : null;
    }

    public static bool Owns(string id, Uri page) => page is
        { IsAbsoluteUri: true, Scheme: "chrome-extension", UserInfo.Length: 0, IsDefaultPort: true } && page.Host == id;
}

public sealed record PopupSize(double Width, double Height)
{
    public static PopupSize? Bounded(double width, double height) =>
        !double.IsFinite(width) || !double.IsFinite(height) ? null :
            new PopupSize(Math.Clamp(Math.Ceiling(width), 25, 800), Math.Clamp(Math.Ceiling(height), 25, 600));
}
