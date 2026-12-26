// Generated from Sources/Search/AppSites.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class AppSites
{
    public static Dictionary<string, HashSet<string>> merged(Dictionary<string, HashSet<string>> saved, Dictionary<string, HashSet<string>> own)
    {
        return saved.merging(own, (__swiftArg1_0, __swiftArg1_1) => __swiftArg1_0.union(__swiftArg1_1));
    }

    public static string? id(Uri of)
    {
        return new Bundle(url: of)?.bundleIdentifier.flatMap((__swiftArg2_0) => (__swiftArg2_0.isEmpty ? null : __swiftArg2_0));
    }

    public static string offer(string site, string app, bool shy)
    {
        return (shy ? $"Allow {(site)} to open {(app)} in this tab" : $"Always allow {(site)} to open {(app)}");
    }

    public static Dictionary<string, HashSet<string>> removing(string app, string @for, Dictionary<string, HashSet<string>> from)
    {
        var kept = from;
        from[@for]?.remove(app);
        if ((from[@for]?.isEmpty ?? false))
        {
            from[@for] = null;
        }
        return from;
    }
}

partial class Browser
{
    public void allowApp(string app, string site, Tab? @in, bool shy)
    {
        if (shy)
        {
            if (!((@in is { } __swiftOptional4)))
            {
                return;
            }
            __swiftOptional4.appSites = AppSites.adding(app, @for: site, to: __swiftOptional4.appSites);
        }
        else
        {
            prefs.appSites = AppSites.adding(app, @for: site, to: prefs.appSites);
        }
    }
}

internal struct AppSiteList : View
{
    public Preferences prefs;

    private record struct Pair(string site, string app)
    {
        public string site { get; init; } = site;
        public string app { get; init; } = app;
        public string id
        {
            get
            {
                return ((site + "\n") + app);
            }
        }
    }

    public View body
    {
        get
        {
            return new ForEach(pairs, (pair) => { new Rule(); new Line(pair.site, $"Opens {(AppSites.name(of: pair.app))} without asking", () => new Pill("Remove", () => { prefs.appSites = AppSites.removing(pair.app, @for: pair.site, from: prefs.appSites); })); });
        }
    }
}
