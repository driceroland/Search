// Generated from Sources/Search/Privacy.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class PrivacySignal
{
    public static bool on = true;

    public static void apply(WKWebpagePreferences to, bool shy)
    {
        set((on || shy), @in: to);
    }

    public static void apply(WKWebViewConfiguration to, bool shy)
    {
        set((on || shy), @in: to.defaultWebpagePreferences);
    }
}

internal static class ClickIDs
{
    public static bool on = true;

    public static void apply(WKPreferences to, bool shy)
    {
        set((on || shy), @in: to);
    }
}
