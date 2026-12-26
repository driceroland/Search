// Generated from Sources/Search/SharedSignIns.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class SharedSignIns
{
    public record struct Cookie
    {
        public record struct ID(string name, string domain, string path)
        {
            public string name { get; init; } = name;
            public string domain { get; init; } = domain;
            public string path { get; init; } = path;
        }

        public readonly HTTPCookie cookie;

        public readonly ID id;

        public readonly string value;

        public readonly bool secure;

        public readonly bool httpOnly;

        public readonly string? sameSite;

        public readonly DateTimeOffset? expires;

        public bool belongs(string to)
        {
            return SiteDataReload.includes(id.domain, @in: to);
        }
    }

    private record struct Slot(StoreKey store, string site)
    {
        public StoreKey store { get; init; } = store;
        public string site { get; init; } = site;
    }

    private record struct State(bool seeded, List<Cookie> known, bool syncing = false);

    private record struct StoreInfo(StoreKey key, WKWebsiteDataStore store, string name, List<HTTPCookie> cookies)
    {
        public StoreKey key { get; init; } = key;
        public WKWebsiteDataStore store { get; init; } = store;
        public string name { get; init; } = name;
        public List<HTTPCookie> cookies { get; init; } = cookies;
    }

    private Dictionary<Slot, State> slots = new Dictionary<Slot, State> {  };

    private static string copyKey(string site, Guid profile)
    {
        return ((profile.uuidString.lowercased() + " ") + site);
    }

    private SharedSignIns()
    {
    }

    private static readonly string prefix = "signins.sharedSites.";

    public static string? site(Uri? of)
    {
        return SiteDataReload.site(at: of);
    }

    public static string site(string ofCookieDomain)
    {
        return Vault.registrable(ofCookieDomain);
    }

    public static void read(List<HTTPCookie> all, WKWebsiteDataStore @in)
    {
        shared.consider(all, @in: @in);
    }

    public static List<Cookie> cookies(List<HTTPCookie> all, string @in, DateTimeOffset at = DateTimeOffset.UtcNow)
    {
        return matching(all.compactMap((__swiftArg8_0) => new Cookie(__swiftArg8_0, at: at)), @in);
    }

    public static async Task<string?> keeperName(string @for, Guid of, Guid? preferring)
    {
        var stores = await allStores(of: of);
        return keeper(@for: @for, @in: stores, preferring: preferring)?.info.name;
    }

    private static string unshareDetail(string? keeper)
    {
        if (!((keeper is { } __swiftOptional10)))
        {
            return "No space is signed in to this site. Turning sharing off keeps the cookies where they are.";
        }
        return $"The spaces still hold the same sign-in, so signing out in one can sign out the others. Separate Spaces keeps it in {(__swiftOptional10)} and signs the other spaces out; they can then sign in again for their own session.";
    }

    public static void forget(Guid profile)
    {
        Store.settings.removeObject(forKey: (prefix + profile.uuidString.lowercased)());
        shared.slots = shared.slots.filter((__swiftArg12_0) => (Self.profile(of: __swiftArg12_0.key.store) != profile));
    }
}
