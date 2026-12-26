namespace Search.Core;

/// <summary>Page layout scale, independent of transient pinch magnification.</summary>
public static class PageZoom
{
    public const double Epsilon = .004;
    public const double MinimumDefault = .50;
    public const double MaximumDefault = 3;

    // Earlier Windows preferences allowed 25–500% and free-form percentages.
    // Keep an existing value until the user actually changes that setting.
    private static double Configured(double value) => double.IsFinite(value) && value > 0
        ? Math.Clamp(value, .25, 5) : 1;

    public static double Default(Preferences prefs) => Configured(prefs.DefaultZoom);

    public static double Limit(double value, bool pdf = false) => !double.IsFinite(value) ? 1 :
        pdf ? Math.Clamp(value, .2, 6) : Math.Clamp(value, .4, 3);

    public static double StepDefault(double current, int direction)
    {
        if (direction == 0) return 1;
        var steps = Math.Round(Configured(current) * 20, 6);
        var next = direction > 0 ? Math.Floor(steps) + 1 : Math.Ceiling(steps) - 1;
        return Math.Clamp(next / 20, MinimumDefault, MaximumDefault);
    }

    public static string Percent(double value) => $"{Math.Round(value * 100, MidpointRounding.AwayFromZero)}%";

    public static string ActualSizeTitle(Preferences prefs)
    {
        var percent = Percent(Default(prefs));
        return percent == "100%" ? "Actual Size" : $"Actual Size ({percent})";
    }

    // Swift's zoom.<host> is per exact host. Routing rules (www stripping,
    // inherited subdomains) deliberately do not apply here.
    public static string? Host(Uri? url) => url is { IsAbsoluteUri: true, Scheme: "http" or "https" } &&
        url.IdnHost.Length != 0 ? url.IdnHost.ToLowerInvariant() : null;

    public static bool IsPdf(Uri url, string? contentType) => string.IsNullOrWhiteSpace(contentType)
        ? url.AbsolutePath.EndsWith(".pdf", StringComparison.OrdinalIgnoreCase)
        : contentType.Split(';', 2)[0].Trim().Equals("application/pdf", StringComparison.OrdinalIgnoreCase);

    public static double ForPage(Preferences prefs, Uri? url, SitePreferences? legacy = null, bool pdf = false)
    {
        if (pdf) return 1;
        if (Host(url) is not { } host) return Default(prefs);
        if (prefs.PageZoomByHost.TryGetValue(host, out var saved)) return Configured(saved);
        return legacy?.Zoom is { } value ? Configured(value) : Default(prefs);
    }

    public static bool Remember(Preferences prefs, Uri? url, double value, bool isPrivate, bool pdf,
        SitePreferences? legacy = null)
    {
        if (isPrivate || pdf || !double.IsFinite(value) || Host(url) is not { } host) return false;
        // A reset must also erase the pre-upgrade fallback for this profile.
        var changed = legacy?.Zoom != null;
        if (changed) legacy!.Zoom = null;
        if (Math.Abs(value - Default(prefs)) < .01) return prefs.PageZoomByHost.Remove(host) || changed;
        value = Limit(value);
        if (prefs.PageZoomByHost.TryGetValue(host, out var existing) && existing == value) return changed;
        prefs.PageZoomByHost[host] = value;
        return true;
    }

    // Consume every old tab, including sleeping ones, before the tab can move
    // to another site. A previously profile-local choice stays profile-local.
    public static void Migrate(WindowSession session, Preferences prefs, Func<string, Library> library)
    {
        var seen = new HashSet<(string Profile, string Host)>();
        var saved = session.Spaces.SelectMany(space => space.Tabs.Where(tab => tab.LegacyZoom.HasValue)
            .Select(tab => (space.Profile, Tab: tab))).OrderByDescending(entry => entry.Tab.LastUsed);
        foreach (var (profile, tab) in saved)
        {
            var old = tab.LegacyZoom;
            tab.LegacyZoom = null;
            if (session.PrivateWindow || tab.Private || old is not { } value || !double.IsFinite(value) || value <= 0 ||
                !Uri.TryCreate(tab.Url, UriKind.Absolute, out var url) || Host(url) is not { } host ||
                IsPdf(url, null) || prefs.PageZoomByHost.ContainsKey(host) || !seen.Add((profile, host)) ||
                Math.Abs(value - Default(prefs)) < .01) continue;
            library(profile).Site(url).Zoom ??= Configured(value);
        }
    }
}
