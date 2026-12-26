// Generated from Sources/Search/Vault.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Login(string host, string user, string password, DateTimeOffset? used = null, bool clear = false, HTTPAuthSpace? http = null)
{
    public string id
    {
        get
        {
            return (((host + "\u0001") + user) + ((http.map((__swiftArg1_0) => ("\u0001" + __swiftArg1_0.id)) ?? "")));
        }
    }
}

internal record struct Kept(string host, string user, DateTimeOffset? used = null, bool clear = false, HTTPAuthSpace? http = null, Data? reference = null)
{
    public string id
    {
        get
        {
            return (((host + "\u0001") + user) + ((http.map((__swiftArg2_0) => ("\u0001" + __swiftArg2_0.id)) ?? "")));
        }
    }
}

internal static class Vault
{
    private static string httpLabel
    {
        get
        {
            return (label + " HTTP");
        }
    }

    private static string httpDomainPrefix
    {
        get
        {
            return (Store.world.map((__swiftArg3_0) => $"Search test {(__swiftArg3_0)}:") ?? "");
        }
    }

    public static bool belongs(string server, string to, bool wide = true, string? domain = null)
    {
        return ((server == to) || ((wide && (registrable(server) == ((domain ?? registrable(to)))))));
    }

    public static void touch(Login login)
    {
        save(host: login.host, user: login.user, password: login.password, used: DateTimeOffset.UtcNow, clear: login.clear, http: login.http);
    }

    public static bool forgetHTTP(HTTPAuthSpace space, string? user = null)
    {
        return kept(forHTTP: space).filter((__swiftArg8_0) => ((user == null) || (__swiftArg8_0.user == user))).map((__swiftArg9_0) => forget(__swiftArg9_0)).allSatisfy((__swiftArg10_0) => __swiftArg10_0);
    }

    private static readonly string neverKey = "passwords.never";

    public static void never(string host)
    {
        never.insert(host);
    }

    public static bool isNever(string host)
    {
        return (never.contains(host) || never.contains(registrable(host)));
    }

    public static long proofsAsked = 0;

    public static LAError.Code? cannotAsk;

    public static class FillProof
    {
        public static readonly TimeInterval grace = 60;

        private static Dictionary<string, DateTimeOffset> provenAt = new Dictionary<string, DateTimeOffset> {  };

        public static bool asking = false;

        public static long asked = 0;

        private static bool watching = false;

        public static string key(string host, bool shy)
        {
            return (((shy ? "private " : "")) + Vault.registrable)(host);
        }

        public static bool fresh(string? host = null, bool shy = false, DateTimeOffset at = DateTimeOffset.UtcNow)
        {
            var times = (host.map((__swiftArg12_0) => new[] { provenAt[key(__swiftArg12_0, shy: shy)] }.compactMap((__swiftArg13_0) => __swiftArg13_0)) ?? new Array(provenAt.values));
            return times.contains((__swiftArg14_0) => ((at.timeIntervalSince(__swiftArg14_0) >= 0) && (at.timeIntervalSince(__swiftArg14_0) < grace)));
        }

        public static void ask(string host, bool shy, Action<bool> done)
        {
            if (fresh(host, shy: shy))
            {
                done(true);
                return;
            }
            if (!((!asking)))
            {
                done(false);
                return;
            }
            watch();
            asking = true;
            if (Store.testing)
            {
                asked += 1;
            }
            Action<bool> answered = (ok) => { asking = false; if (ok) {     provenAt[key(host, shy: shy)] = DateTimeOffset.UtcNow; } done(ok); };
            if (Store.testing && (Ask.testing == null))
            {
                answered(false);
                return;
            }
            Vault.prove($"fill your password for {(host)}", answered);
        }

        public static void age(TimeInterval seconds)
        {
            if (!(Store.testing))
            {
                return;
            }
            foreach (var site in provenAt.keys)
            {
                provenAt[site] = DateTimeOffset.UtcNow.addingTimeInterval((-seconds));
            }
        }
    }
}
