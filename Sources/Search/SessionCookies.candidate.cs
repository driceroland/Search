// Generated from Sources/Search/SessionCookies.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SavedCookie
{
    public string name;

    public string value;

    public string domain;

    public string path;

    public bool secure;

    public bool httpOnly;

    public string? sameSite;
}

internal record struct SavedCookies(DateTimeOffset saved, List<SavedCookie> cookies)
{
    public static readonly TimeInterval keepFor = ((14 * 24) * 3600);

    public bool same(SavedCookies @as)
    {
        return (cookies == @as.cookies);
    }
}

internal record struct CookiePolls
{
    public CookiePolls() { }

    public static readonly TimeInterval window = 60;

    public static readonly TimeInterval every = 5;

    public Dictionary<string, DateTimeOffset> until = new Dictionary<string, DateTimeOffset> {  };

    public void disarm(string key)
    {
        until[key] = null;
    }

    public List<string> due(DateTimeOffset at = DateTimeOffset.UtcNow)
    {
        until = until.filter((__swiftArg1_0) => (__swiftArg1_0.value > at));
        return until.keys.sorted();
    }

    public bool idle
    {
        get
        {
            return until.isEmpty;
        }
    }

    public static readonly TimeInterval scrollEvery = 1;

    public static bool scrollArms(DateTimeOffset? last, DateTimeOffset now)
    {
        if (!((last is { } __swiftOptional2)))
        {
            return true;
        }
        return ((now.timeIntervalSince(__swiftOptional2) >= scrollEvery) || (now < __swiftOptional2));
    }
}

internal record struct CookieWriteRetries
{
    public CookieWriteRetries() { }

    public static readonly TimeInterval first = 5;

    public static readonly TimeInterval most = 300;

    public Dictionary<string, long> failures = new Dictionary<string, long> {  };

    public static TimeInterval delay(long after)
    {
        if (!((after > 0)))
        {
            return 0;
        }
        var doubled = (first * pow)(2, checked((double)(Math.Min((after - 1), 16))));
        return Math.Min(doubled, most);
    }

    public TimeInterval failed(string key)
    {
        var n = (((failures[key] ?? 0)) + 1);
        failures[key] = n;
        return Self.delay(after: n);
    }

    public void succeeded(string key)
    {
        failures[key] = null;
    }
}

internal record struct CookieRestores
{
    public CookieRestores() { }

    public Dictionary<string, long> under = new Dictionary<string, long> {  };

    public void begin(string key)
    {
        under(key, @default: 0) += 1;
    }

    public bool busy(string key)
    {
        return (under[key] != null);
    }

    public static TimeInterval wait(DateTimeOffset since, DateTimeOffset now)
    {
        var left = since.addingTimeInterval(SessionCookies.restoreWait).timeIntervalSince(now);
        return Math.Min(Math.Max(left, 0), SessionCookies.restoreWait);
    }
}

internal sealed class SessionCookies : NSObject, WKHTTPCookieStoreObserver
{
    private Dictionary<string, WKWebsiteDataStore> watched = new Dictionary<string, WKWebsiteDataStore> {  };

    private Dictionary<string, Task<void, Never>> waiting = new Dictionary<string, Task<void, Never>> {  };

    private Dictionary<string, SavedCookies> written = new Dictionary<string, SavedCookies> {  };

    private Task<void, Never>? polling;

    private Any? input;

    private DateTimeOffset? scrolled;

    private Dictionary<string, long> generation = new Dictionary<string, long> {  };

    private bool quitSave = false;

    private Dictionary<string, int> networkSeen = new Dictionary<string, int> {  };

    private Dictionary<string, List<Action>> afterRestore = new Dictionary<string, List<Action>> {  };

    private Dictionary<string, DateTimeOffset> restoreSince = new Dictionary<string, DateTimeOffset> {  };

    private Dictionary<string, Task<void, Never>> retrying = new Dictionary<string, Task<void, Never>> {  };

    private static string key(WKWebsiteDataStore store)
    {
        return (store.identifier?.uuidString.lowercased() ?? "default");
    }

    public static void keep(WKWebsiteDataStore store)
    {
        if (!(store.isPersistent))
        {
            return;
        }
        shared.watch(store);
    }

    public static void pageFinished(WKWebsiteDataStore @in)
    {
        if (!(@in.isPersistent))
        {
            return;
        }
        shared.changed(Self.key(@in));
        shared.arm(Self.key(@in));
    }

    public static void activity(WKWebsiteDataStore @in)
    {
        if (!(@in.isPersistent))
        {
            return;
        }
        shared.arm(Self.key(@in));
    }

    public static void copied(WKWebsiteDataStore into)
    {
        if (!(into.isPersistent))
        {
            return;
        }
        shared.changed(Self.key(into));
        shared.arm(Self.key(into));
    }

    public static void beforeLoad(WKWebsiteDataStore @in, Action go)
    {
        if (!(@in.isPersistent))
        {
            return go();
        }
        Store.whenCookiesReady(@in: @in, () => shared.bringBackIfRestarted(Self.key(@in), then: go));
    }

    public static bool saveBeforeQuit(TimeInterval within = quitLimit, Action then)
    {
        return shared.saveAll(within: within, then: then);
    }

    public static void forget(WKWebsiteDataStore store)
    {
        shared.drop(Self.key(store));
    }

    public static void forgotten(WKWebsiteDataStore store)
    {
        shared.drop(Self.key(store));
    }

    public static async Task forget(string site, WKWebsiteDataStore @in)
    {
        var key = Self.key(@in);
        if (!(@in.isPersistent && (shared.watched[key] != null)))
        {
            return;
        }
        await shared.forget(site: site, key: key);
    }

    public static void forget(Guid identifier)
    {
        shared.drop(identifier.uuidString.lowercased(), erased: true);
    }

    private static bool startsFresh
    {
        get
        {
            return Store.settings.@bool(forKey: Preferences.freshKey);
        }
    }

    private void acted(bool scroll = false)
    {
        var now = DateTimeOffset.UtcNow;
        if (scroll)
        {
            if (!(CookiePolls.scrollArms(last: scrolled, now: now)))
            {
                return;
            }
            scrolled = now;
        }
        foreach (var key in watched.keys)
        {
            polls.arm(key, at: now);
        }
        poll();
    }

    private void arm(string key)
    {
        if (!((watched[key] != null)))
        {
            return;
        }
        polls.arm(key);
        poll();
    }

    private void beginRestore(string key)
    {
        if ((!restores.busy)(key))
        {
            restoreSince[key] = DateTimeOffset.UtcNow;
        }
        restores.begin(key);
    }
}
