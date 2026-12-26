using System.Globalization;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("address.panelBeside")] public bool PanelBeside { get; set; }
    [JsonPropertyName("address.panelToolbar")] public bool PanelToolbar { get; set; }
    [JsonPropertyName("sidepanel.width")] public double SidePanelWidth { get; set; } = WebPanelSites.DefaultWidth;
}

public sealed partial class Library
{
    [JsonPropertyName("panel.ownSites")] public List<WebPanelSite> OwnPanelSites { get; set; } = [];
    [JsonPropertyName("panel.site")] public string? LastPanelSite { get; set; }
}

public sealed record WebPanelSite(string Name, string Url);

public static class WebPanelSites
{
    public const double DefaultWidth = 380;
    public static IReadOnlyList<WebPanelSite> Offered { get; } = Array.AsReadOnly<WebPanelSite>([
        new("Claude", "https://claude.ai/new"),
        new("ChatGPT", "https://chatgpt.com/"),
        new("Gemini", "https://gemini.google.com/app"),
        new("Perplexity", "https://www.perplexity.ai/")
    ]);

    public static bool Allowed(Uri? url) => url is { IsAbsoluteUri: true, Scheme: "http" or "https", Host.Length: > 0 };

    public static Uri? OpenAddress(string? text) =>
        Uri.TryCreate(text, UriKind.Absolute, out var url) && Allowed(url) ? Address.WithoutCredentials(url) : null;

    public static Uri? Target(string text) => Address.TryNavigate(text, out var url) && Allowed(url) ? url : null;

    public static string Editable(Uri? arrived) => Allowed(arrived) ? Address.WithoutCredentials(arrived!).AbsoluteUri : "";

    public static string Label(Uri? arrived) => Allowed(arrived)
        ? Address.Displayed(arrived!, siteOnly: true) + (arrived!.Scheme == "http" ? " (not secure)" : "") : "";

    public static bool SameSite(Uri? first, Uri? second) => Site(first) is { } site && site == Site(second);

    private static string? Site(Uri? url)
    {
        if (!Allowed(url)) return null;
        var host = url!.IdnHost.TrimEnd('.').ToLowerInvariant();
        return host.StartsWith("www.", StringComparison.Ordinal) ? host[4..] : host;
    }

    public static WebPanelSite? Keep(string? address, string? title, IEnumerable<WebPanelSite> own)
    {
        if (OpenAddress(address) is not { } url || Offered.Concat(own).Any(item => SameSite(OpenAddress(item?.Url), url)))
            return null;
        return new(Name(title, url), url.AbsoluteUri);
    }

    public static string Name(string? title, Uri url)
    {
        var clean = Address.Clean(new string((title ?? "").Select(c => char.IsControl(c) ? ' ' : c).ToArray()));
        var name = string.Join(' ', clean.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        if (name.Length == 0) name = Address.Displayed(url, siteOnly: true);
        var elements = StringInfo.ParseCombiningCharacters(name);
        return elements.Length > 40 ? name[..elements[39]] + "…" : name;
    }

    public static double KeptWidth(double width) => double.IsFinite(width) ? Math.Clamp(width, 300, 640) : DefaultWidth;

    public static double VisibleWidth(double width, double room) => room <= 0 ? KeptWidth(width) :
        Math.Min(Math.Min(KeptWidth(width), Math.Max(240, room - 320)), room * .7);
}
