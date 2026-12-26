// Generated from Tests/AddressRegression/main.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.AddressRegression;

internal static class InternalPage
{
    public static readonly string scheme = "search";
}

internal static class mainFile
{
    private static long failures = 0;
    private static void expect(string typed, string? wanted)
    {
        var got = Address.url(from: typed)?.absoluteString;
        if (!((got != wanted)))
        {
            return;
        }
        failures += 1;
        fputs($"FAIL: {(typed)} became {((got ?? "nothing"))}, expected {((wanted ?? "nothing"))}\n", stderr);
    }
    private static void same(string? actual, string wanted, string detail)
    {
        if (!((actual != wanted)))
        {
            return;
        }
        failures += 1;
        fputs($"FAIL: {(detail)}: got {((actual ?? "nothing"))}, expected {(wanted)}\n", stderr);
    }
}
