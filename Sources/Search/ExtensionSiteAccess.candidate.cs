// Generated from Sources/Search/ExtensionSiteAccess.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SiteAccess(Mode mode, List<string> hosts)
{
    public enum Mode
    {
        all,
        some,
        click,
    }

    public static class ModeRawValues
    {
        public static string RawValue(Mode value) => value switch
        {
            Mode.all => "all",
            Mode.some => "some",
            Mode.click => "click",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public static string key(string id)
    {
        return $"extensions.sites.{(id)}";
    }

    public static void forget(string id, UserDefaults @in = Store.settings)
    {
        @in.removeObject(forKey: key(id));
    }

    public static bool covers(List<string> hosts, string host)
    {
        var host = host.lowercased();
        return hosts.contains((__swiftArg2_0) => ((host == __swiftArg2_0) || host.hasSuffix(("." + __swiftArg2_0))));
    }

    public SiteAccess removing(string host)
    {
        var @out = this;
        @out.hosts = hosts.filter((__swiftArg3_0) => (((__swiftArg3_0 != host) && (!__swiftArg3_0.hasSuffix)(("." + host))) && (!host.hasSuffix)(("." + __swiftArg3_0))));
        return @out;
    }

    private static bool isAddress(string host)
    {
        return ((!host.contains)(".") || host.allSatisfy)((__swiftArg4_0) => (__swiftArg4_0.isNumber || (__swiftArg4_0 == ".")));
    }

    public static List<WKWebExtension.MatchPattern> patterns(HashSet<WKWebExtension.MatchPattern> asked, string on, bool subdomains)
    {
        return Extensions.fewest(narrowed(asked, on: on, subdomains: subdomains));
    }
}
