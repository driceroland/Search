// Generated from Sources/Search/AtRest.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct AtRest(Kind kind, string lead, string name, string tail)
{
    public Kind kind { get; init; } = kind;
    public string lead { get; init; } = lead;
    public string name { get; init; } = name;
    public string tail { get; init; } = tail;
    public enum Kind
    {
        secure,
        notSecure,
        @file,
        other,
    }

    private sealed class Box
    {
        public readonly AtRest? value;

        public Box(AtRest? value)
        {
            this.value = value;
        }
    }
}

internal static class Hosts
{
    public static bool isAddress(string host)
    {
        if (host.contains(":"))
        {
            return true;
        }
        var parts = host.split(separator: ".", omittingEmptySubsequences: false);
        return ((parts.count == 4) && parts.allSatisfy)((__swiftArg4_0) => (checked((byte)(__swiftArg4_0)) != null));
    }

    public static bool isLoopback(string host)
    {
        return ((((host == "localhost") || host.hasSuffix(".localhost")) || (host == "::1")) || ((isAddress(host) && host.hasPrefix("127."))));
    }

    public static bool safe(string label)
    {
        return InternationalDomain.scriptsAllowed(label);
    }
}

internal static class Punycode
{
    private static long adapt(long delta, long count, bool first)
    {
        var delta = (first ? (delta / damp) : (delta / 2));
        delta += (delta / count);
        long k = 0;
        while ((delta > (((((@base - tMin)) * tMax)) / 2)))
        {
            delta /= (@base - tMin);
            k += @base;
        }
        return (k + (((((@base - tMin) + 1)) * delta) / ((delta + skew))));
    }

    private static Character character(long d)
    {
        return new Character(new UnicodeScalar(checked((byte)(((d < 26) ? (d + 0x61) : (d + 22))))));
    }
}
