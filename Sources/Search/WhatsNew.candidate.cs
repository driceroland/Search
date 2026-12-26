// Generated from Sources/Search/WhatsNew.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class WhatsNew
{
    public record struct Toggle(string title, string detail, string since, Func<Preferences, bool> get, Action<Preferences, bool> set, bool lead = false, string? settingsID = null)
    {
        public string title { get; init; } = title;
        public string detail { get; init; } = detail;
        public string since { get; init; } = since;
        public Func<Preferences, bool> get { get; init; } = get;
        public Action<Preferences, bool> set { get; init; } = set;
    }

    public record struct Release(string version, long? changes, long? fixes, List<string> settings, List<string> lines, List<Highlight> highlights)
    {
        public string version { get; init; } = version;
    }

    public record struct Highlight(string symbol, string title, string text)
    {
        public string symbol { get; init; } = symbol;
        public string title { get; init; } = title;
        public string text { get; init; } = text;
    }

    public static (List<Toggle> leading, List<Toggle> own, List<Toggle> earlier) rows(Release @for, Preferences prefs)
    {
        return (toggles.filter((__swiftArg1_0) => ((__swiftArg1_0.lead && (!__swiftArg1_0.get)(prefs)) && __swiftArg1_0.shown(prefs))), toggles.filter((__swiftArg2_0) => (((!__swiftArg2_0.lead) && (__swiftArg2_0.since == @for.version)) && __swiftArg2_0.shown(prefs))), toggles.filter((__swiftArg3_0) => ((((!__swiftArg3_0.lead) && older(__swiftArg3_0.since, than: @for.version)) && (!__swiftArg3_0.get)(prefs)) && __swiftArg3_0.shown(prefs))));
    }

    public static Release? current
    {
        get
        {
            return releases.first((__swiftArg4_0) => (__swiftArg4_0.version == Updater.version));
        }
    }

    public static Release? latest
    {
        get
        {
            return latest(@for: Updater.version);
        }
    }

    public static Release? latest(string @for)
    {
        return (releases.first((__swiftArg5_0) => (!older)(@for, than: __swiftArg5_0.version)) ?? releases.first);
    }

    public static string summary(Release release)
    {
        var parts = new[] { release.changes.map((__swiftArg6_0) => $"{(__swiftArg6_0)} new {(((__swiftArg6_0 == 1) ? "feature or change" : "features and changes"))}"), release.fixes.map((__swiftArg7_0) => $"{(__swiftArg7_0)} {(((__swiftArg7_0 == 1) ? "fix" : "fixes"))}") }.compactMap((__swiftArg8_0) => __swiftArg8_0);
        if (!((!parts.isEmpty)))
        {
            return $"What's new in {(release.version)}";
        }
        return (parts.joined(separator: ", ") + $" in {(release.version)}");
    }

    public static List<SettingsItem> items(Release release)
    {
        return release.settings.compactMap((id) => SettingsIndex.items.first((__swiftArg9_0) => (__swiftArg9_0.id == id)));
    }

    public static readonly string worthSeenKey = "whatsnew.worth.seen";

    public static readonly string dotKey = "whatsnew.dot";

    public static void opened(UserDefaults store = Store.settings)
    {
        store.removeObject(forKey: dotKey);
    }

    private static readonly string seenKey = "whatsnew.seen";

    public static void showAgain(Browser @in)
    {
        if (!((current != null)))
        {
            return;
        }
        @in.newsShowing = true;
    }

    public record struct Notes(string version, string date, string headline, List<string> @new, List<string> better, List<string> @fixed)
    {
        public string version { get; init; } = version;
        public string date { get; init; } = date;
        public string headline { get; init; } = headline;
        public List<string> @new { get; init; } = @new;
        public List<string> better { get; init; } = better;
        public List<string> @fixed { get; init; } = @fixed;
    }
}

internal record struct WhatsNewCard(WhatsNew.Release release, Action close, Action settings, Action<Uri> open, OptInForm.Phase optInStart, string optInEmail = "", bool? optInForced = null) : View
{
    public WhatsNew.Release release { get; init; } = release;
    public Action close { get; init; } = close;
    public Action settings { get; init; } = settings;
    public Preferences prefs = Shared.prefs;

    public static readonly string title = "Search is up to date";

    public static readonly string stopLabel = "Don't show this after updates";

    private bool? offering;

    private bool showsOptIn
    {
        get
        {
            return (((optInForced ?? (offering ?? OptIn.cardOffers()))) && (((optInForced != null) || reach.online)));
        }
    }
}

internal record struct HighlightList(List<WhatsNew.Highlight> highlights) : View
{
    public List<WhatsNew.Highlight> highlights { get; init; } = highlights;
}

internal record struct ReleaseNotesPanel(Action close) : View
{
    public Action close { get; init; } = close;
}
