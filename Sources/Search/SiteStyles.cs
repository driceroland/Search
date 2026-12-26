using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("sites.styles")] public bool SitesStyles { get; set; } = true;
    [JsonPropertyName("sitestyle.width")] public double StyleWidth { get; set; }
    [JsonPropertyName("sitestyle.height")] public double StyleHeight { get; set; }
}

public readonly record struct StylePanelSize(double Width, double Height)
{
    public static readonly StylePanelSize First = new(420, 220);
    public static readonly StylePanelSize Least = new(340, 120);
    public static StylePanelSize Kept(Preferences prefs) =>
        prefs.StyleWidth > 0 && prefs.StyleHeight > 0 && double.IsFinite(prefs.StyleWidth) && double.IsFinite(prefs.StyleHeight)
            ? new(Math.Max(Least.Width, prefs.StyleWidth), Math.Max(Least.Height, prefs.StyleHeight)) : First;

    public StylePanelSize Pulled(double dx, double dy, double roomWidth, double roomHeight)
    {
        var maxWidth = roomWidth > 0 ? Math.Max(Least.Width, roomWidth - 28) : 1200;
        var maxHeight = roomHeight > 0 ? Math.Max(Least.Height, roomHeight - 210) : 900;
        return new(Math.Clamp(Width - dx, Least.Width, maxWidth), Math.Clamp(Height + dy, Least.Height, maxHeight));
    }

    public void Keep(Preferences prefs) => (prefs.StyleWidth, prefs.StyleHeight) = (Width, Height);
}

public sealed class SiteStyles
{
    public const int Limit = 256 * 1024;
    private readonly Dictionary<string, string> written = new(StringComparer.OrdinalIgnoreCase);
    public bool On { get; set; }
    public bool Dirty { get; private set; }

    public SiteStyles(Store store)
    {
        foreach (var (host, text) in store.Read("styles", () => new Dictionary<string, string>()))
            if (!string.IsNullOrWhiteSpace(text) && Valid(text) && CleanHost(host) is { } key) written[key] = text;
    }

    public static bool Valid(string text) => Encoding.UTF8.GetByteCount(text) <= Limit;
    public static string? Host(Uri? url)
    {
        if (url is not { IsAbsoluteUri: true, Scheme: "http" or "https" }) return null;
        var host = url.Host.ToLowerInvariant();
        if (url.HostNameType == UriHostNameType.Dns) host = url.IdnHost.ToLowerInvariant();
        if (host.StartsWith("www.", StringComparison.Ordinal)) host = host[4..];
        return host.Length == 0 ? null : host;
    }

    private static string? CleanHost(string host) =>
        Uri.TryCreate("https://" + host + "/", UriKind.Absolute, out var address) &&
        address.UserInfo.Length == 0 && address.AbsolutePath == "/" && address.Query.Length == 0 && address.Fragment.Length == 0
            ? Host(address) : null;

    // Pre-port Windows builds kept individual sheets on each profile's site
    // preferences. Keep them within their profile until explicitly edited.
    public Dictionary<string, string> All(Library? profile = null)
    {
        var result = new Dictionary<string, string>(written, StringComparer.OrdinalIgnoreCase);
        if (profile != null)
            foreach (var (site, options) in profile.Sites)
                if (!string.IsNullOrWhiteSpace(options.Css) && Valid(options.Css) && CleanHost(site) is { } host)
                    result.TryAdd(host, options.Css);
        return result;
    }

    public string Written(string host, Library? profile = null) => All(profile).GetValueOrDefault(host) ?? "";
    public string? Css(string? host, Library? profile = null) => On && host != null ? All(profile).GetValueOrDefault(host) : null;

    public bool Set(string site, string text, Library? profile = null)
    {
        if (!Valid(text) || CleanHost(site) is not { } host) return false;
        if (profile != null)
            foreach (var (name, options) in profile.Sites)
                if (!string.IsNullOrEmpty(options.Css) && CleanHost(name) == host) options.Css = "";
        if (string.IsNullOrWhiteSpace(text)) written.Remove(host);
        else written[host] = text;
        Dirty = true;
        return true;
    }

    public void Write(Store store)
    {
        if (!Dirty) return;
        store.Write("styles", written);
        Dirty = false;
    }

    // Only assign text to a style element we own. A page may already have an
    // unrelated element (including a script) with the same id.
    public string DocumentStart(Library profile) => On && All(profile) is { Count: > 0 } styles
        ? Apply(styles) : "";

    public string Live(string host, Library profile) => Apply(new Dictionary<string, string>
    {
        [host] = Css(host, profile) ?? ""
    });

    private static string Apply(Dictionary<string, string> styles) => $$"""
        (() => {
          if (window !== top || (location.protocol !== 'https:' && location.protocol !== 'http:')) return;
          const host = location.hostname.toLowerCase().replace(/^www\./, '');
          const styles = JSON.parse({{JsonSerializer.Serialize(JsonSerializer.Serialize(styles))}});
          if (!Object.hasOwn(styles, host)) return;
          const css = styles[host];
          const apply = () => {
            const root = document.documentElement;
            if (!root) return false;
            let sheet = document.querySelector('style[data-search-site-style]');
            if (!sheet) {
              if (!css) return true;
              sheet = document.createElement('style');
              sheet.setAttribute('data-search-site-style', '');
              if (!document.getElementById('office-style')) sheet.id = 'office-style';
            }
            sheet.textContent = css;
            root.appendChild(sheet);
            if (document.readyState === 'loading') {
              document.addEventListener('DOMContentLoaded', () => {
                if (sheet.isConnected) document.documentElement.appendChild(sheet);
              }, { once: true });
            }
            return true;
          };
          if (!apply()) {
            const observer = new MutationObserver(() => { if (apply()) observer.disconnect(); });
            observer.observe(document, { childList: true });
          }
        })();
        """;
}
