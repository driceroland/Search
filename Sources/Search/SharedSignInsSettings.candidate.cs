// Generated from Sources/Search/SharedSignInsSettings.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SharedSignInsSite(string name, long cookies, HashSet<string> places, bool shared)
{
    public string name { get; init; } = name;
    public long cookies { get; init; } = cookies;
    public HashSet<string> places { get; init; } = places;
    public string id
    {
        get
        {
            return name;
        }
    }

    public string detail
    {
        get
        {
            if (!((cookies > 0)))
            {
                return (shared ? "Shared · no cookies yet" : "No cookies");
            }
            var count = ((cookies == 1) ? "1 cookie" : $"{(cookies)} cookies");
            var shown = places.sorted().prefix(2).joined(separator: ", ");
            var rest = ((places.count > 2) ? $" +{((places.count - 2))}" : "");
            return $"{(count)} · {(shown)}{(rest)}";
        }
    }
}

internal struct SharedSignInsSettings : View
{
    public SharedSignInsSettings() { }

    public Browser browser;

    public Preferences prefs;

    private List<SharedSignInsSite> sites = new List<SharedSignInsSite> {  };

    private bool reading = false;

    private bool showsLoading = false;

    private long reload = 0;

    private string query = "";

    private bool finding;

    private bool hoveringRefresh = false;

    private string? moving;

    private bool? movingTo;

    private long moveTurn = 0;

    private string? asking;

    private Profile profile
    {
        get
        {
            return profiles.profile(browser.profileID);
        }
    }

    private List<Space> ownSpaces
    {
        get
        {
            return browser.spaces.filter((__swiftArg1_0) => Spaces.ownsStore(__swiftArg1_0.id));
        }
    }

    private List<SharedSignInsSite> unsharedRows
    {
        get
        {
            return filtered(sites.filter((__swiftArg2_0) => ((!__swiftArg2_0.shared) && (__swiftArg2_0.cookies > 0))));
        }
    }

    private string intro
    {
        get
        {
            var scope = (profiles.several ? $"every space in the {(profile.name)} profile" : "every space");
            return $"Choose which sites' sign-ins follow {(scope)}. A shared site signs you in once, and its cookies follow the rest; everything else stays in the space it was signed in. The sign-in in the space you're in is the one shared; if it has none, the first space that has one. Only cookies follow: a site that keeps its sign-in in storage other than cookies won't. Private tabs never share.";
        }
    }

    private void setShared(bool shared, SharedSignInsSite @for)
    {
        if (shared)
        {
            if (!((asking == null)))
            {
                return;
            }
            share(@for);
        }
        else
        {
            if (!((asking == null)))
            {
                return;
            }
            asking = @for.id;
            settleOff(@for);
            SharedSignIns.askToUnshare(@for.name, of: browser.profileID, preferring: browser.spaceID, cancelled: () => { asking = null; settleOn(@for); }, (separated) => { asking = null; if (separated) {     reloadAfterMove(); } });
        }
    }

    private void order()
    {
        sites.sort((__swiftArg8_0, __swiftArg8_1) => (((__swiftArg8_0.shared ? 0 : 1), __swiftArg8_0.name) < ((__swiftArg8_1.shared ? 0 : 1), __swiftArg8_1.name)));
    }

    private NSImage? icon(string @for)
    {
        var host = ((@for.contains(":") && (!@for.hasPrefix)("[")) ? $"[{(@for)}]" : @for);
        return new URL(@string: $"https://{(host)}").flatMap((__swiftArg13_0) => Favicons.shared.cached(@for: __swiftArg13_0));
    }
}
