// Generated from Sources/Search/Settings.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SettingsPanel(string? asked = null, string? found = null, Guid? tabID = null, WhatsNew.Release? news = null) : View
{
    public Browser browser;

    public Preferences prefs;

    private Keyword? draft;

    private Page page = (Page.named((Store.settings.@string(forKey: "settings.page") ?? "")) ?? Page.general);

    private Page? whiteAt;

    private string query = "";

    private bool finding;

    private string? lit;

    private List<string>? worth;

    public enum Page
    {
        general,
        appearance,
        themes,
        tabs,
        browsing,
        spaces,
        signIns,
        passwords,
        privacy,
        ai,
        extensions,
        keyboard,
        about,
        whatsNew,
    }

    public static class PageRawValues
    {
        public static string RawValue(Page value) => value switch
        {
            Page.general => "general",
            Page.appearance => "appearance",
            Page.themes => "themes",
            Page.tabs => "tabs",
            Page.browsing => "browsing",
            Page.spaces => "spaces",
            Page.signIns => "signIns",
            Page.passwords => "passwords",
            Page.privacy => "privacy",
            Page.ai => "ai",
            Page.extensions => "extensions",
            Page.keyboard => "keyboard",
            Page.about => "about",
            Page.whatsNew => "whatsNew",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    private static readonly double rail = 196;

    private static readonly double column = OwnPageMetrics.settingsColumn;

    private static readonly double width = 720;

    private static readonly double height = 540;

    public static readonly double textInset = 52;

    public static readonly double listInset = (textInset - 14);

    private string? scrollKey
    {
        get
        {
            if (!(asTab && (tabID is { } __swiftOptional1) && (!searching)))
            {
                return null;
            }
            return SettingsPanel.scrollKey(tab: __swiftOptional1, page: page);
        }
    }

    public static string scrollKey(Guid tab, Page page)
    {
        return $"{(tab.uuidString)}/{(page.rawValue)}";
    }

    private void sawNews()
    {
        if ((worth == null))
        {
            var ids = WhatsNew.worthALook(prefs);
            worth = ids;
            WhatsNew.sawWorth(ids);
        }
        if (!(newsDot))
        {
            return;
        }
        WhatsNew.opened();
        newsDot = false;
    }

    private List<SettingsItem> hits
    {
        get
        {
            return SettingsIndex.drawnOnce(SettingsIndex.find(query), prefs);
        }
    }

    private struct RowSpots : PreferenceKey
    {
        public static readonly Dictionary<Page, Anchor<CGRect>> defaultValue = new Dictionary<Page, Anchor<CGRect>> {  };

        public static void reduce(Dictionary<Page, Anchor<CGRect>> value, Func<Dictionary<Page, Anchor<CGRect>>> nextValue)
        {
            value.merge(nextValue(), (__swiftArg2_0, __swiftArg2_1) => __swiftArg2_1);
        }
    }

    private Animation? slide
    {
        get
        {
            return Motion.glide;
        }
    }

    private struct FindField : View
    {
        public FindField() { }

        public string text;

        private string typed = "";

        private Task<void, Never>? pending;
    }

    private record struct PageRow(Page page, bool on, bool under, long? count, bool dot, Action act) : View
    {
        public Page page { get; init; } = page;
        public bool on { get; init; } = on;
        public bool under { get; init; } = under;
        public long? count { get; init; } = count;
        public Action act { get; init; } = act;
        private bool hovering = false;
    }

    private View groups(Page of)
    {
        return new ForEach(SettingsIndex.groups(of: of).filter((__swiftArg4_0) => (!SettingsIndex.items)(@in: __swiftArg4_0.id).isEmpty), (group) => new GroupBlock(title: group.title, icon: group.icon, () => new Card(() => rows(SettingsIndex.items(@in: group.id).filter(shown), searched: false))));
    }

    private View earlierChoices(List<Retired.Switch> switches)
    {
        return new EarlierChoices(switches: switches, prefs: prefs, lit: lit);
    }

    private void go(SettingsItem? to)
    {
        if (!((to is { } __swiftOptional7)))
        {
            return;
        }
        page = __swiftOptional7.page;
        if (__swiftOptional7.advanced)
        {
            advancedOpen.insert(__swiftOptional7.page);
        }
        lit = (__swiftOptional7.findOnly ? null : ((__swiftOptional7.within ?? __swiftOptional7.id)));
    }

    private bool shown(SettingsItem item)
    {
        return (SettingsIndex.applies(item, prefs) || SettingsIndex.staysDimmed.contains(item.id));
    }

    private bool arcHere
    {
        get
        {
            return FileManager.@default.fileExists(atPath: Arc.@file.path);
        }
    }

    private string? draftProblem
    {
        get
        {
            if (!((draft is { } __swiftOptional11)))
            {
                return null;
            }
            return Keyword.problem(word: __swiftOptional11.keyword, template: __swiftOptional11.template, among: prefs.keywords.filter((__swiftArg12_0) => (__swiftArg12_0.id != __swiftOptional11.id)));
        }
    }

    private void setUpLikeArc()
    {
        var changed = withAnimation(Motion.glide)(() => likeArc.setUp(prefs));
        browser.announce(LikeArc.said(changed));
    }
}

private struct ProfileDownloads : View
{
    public ProfileDownloads() { }

    public Preferences prefs;

    private Profile personal
    {
        get
        {
            return profiles.profile(Profile.personalID);
        }
    }

    private string place(Profile of, Uri? own)
    {
        if ((own is { } __swiftOptional21))
        {
            return shortPath(__swiftOptional21);
        }
        return (of.isPersonal ? shortPath(prefs.downloads) : $"{(shortPath(prefs.downloads))}, as {(personal.name)}");
    }
}

internal record struct EarlierChoices(List<Retired.Switch> switches, string? lit = null) : View
{
    public List<Retired.Switch> switches { get; init; } = switches;
    public Preferences prefs;
}

private record struct ExternalLinkDestination(bool usesSpaces) : View
{
    public bool usesSpaces { get; init; } = usesSpaces;
    public bool little;
}

internal record struct Always(string text = "Always on") : View
{
}

private record struct LayoutPicture(TabsLayout layout) : View
{
    public TabsLayout layout { get; init; } = layout;
}

private record struct CardPicture(bool card) : View
{
    public bool card { get; init; } = card;
}

private record struct LookPicture(Look look) : View
{
    public Look look { get; init; } = look;
    private record struct Window(bool dark) : View
    {
        public bool dark { get; init; } = dark;
    }
}

internal record struct Ticks(List<(string, Binding<bool>)> items) : View
{
    public List<(string, Binding<bool>)> items { get; init; } = items;
}

internal struct Switch : View
{
    public bool on;
}

internal record struct Steps(List<double> stops, double home, Func<double, string> label) : View
{
    public List<double> stops { get; init; } = stops;
    public double home { get; init; } = home;
    public Func<double, string> label { get; init; } = label;
    public double value;

    private double? below
    {
        get
        {
            return stops.last((__swiftArg27_0) => (__swiftArg27_0 < (value - 0.001)));
        }
    }

    private double? above
    {
        get
        {
            return stops.first((__swiftArg28_0) => (__swiftArg28_0 > (value + 0.001)));
        }
    }

    private record struct Step(string icon, double? to, Action<double> act) : View
    {
        public string icon { get; init; } = icon;
        public double? to { get; init; } = to;
        public Action<double> act { get; init; } = act;
        private bool hovering = false;
    }
}

internal struct Pill : View
{
    public readonly string title;

    public bool filled = false;

    public Color tint = Palette.ink;

    public bool glass = false;

    public readonly Action action;

    private bool hovering = false;

    public Pill(string title, bool filled = false, Color tint = Palette.ink, bool glass = false, Action action)
    {
        this.title = title;
        this.filled = filled;
        this.tint = tint;
        this.glass = glass;
        this.action = action;
    }
}

private record struct PermissionSites(Browser browser) : View
{
    public Browser browser { get; init; } = browser;
    public Preferences prefs;

    private string query = "";

    private bool searching;

    private CaptureChoices.Kind? kind;
}

private record struct PermissionSiteRow(string origin, List<CaptureChoices.Saved> entries, bool notificationsEnabled, Action<CaptureChoices.Saved> reset) : View
{
    public string origin { get; init; } = origin;
    public List<CaptureChoices.Saved> entries { get; init; } = entries;
    public bool notificationsEnabled { get; init; } = notificationsEnabled;
    public Action<CaptureChoices.Saved> reset { get; init; } = reset;
    private bool expanded = false;

    private bool hovering = false;
}

private struct RememberedAgents : View
{
    public RememberedAgents() { }

}

internal record struct LabelledSwitch(string title) : View
{
    public string title { get; init; } = title;
    public bool on;
}

private record struct SettingsScrollKept(Browser browser, string? key, bool goingTo = false) : ViewModifier
{
    public Browser browser { get; init; } = browser;
    public string? key { get; init; } = key;
    public View body(Content content)
    {
        return content.scrollKept((goingTo ? null : key.flatMap)((__swiftArg30_0) => browser.settingsScrolls[__swiftArg30_0]), (offset) => { if ((key is { } __swiftOptional31)) {     browser.settingsScrolls[__swiftOptional31] = offset; } });
    }
}

internal static class SettingsFile
{
    private static string shortPath(Uri folder)
    {
        return folder.path.replacingOccurrences(of: new NSHomeDirectory(), with: "~");
    }
}
