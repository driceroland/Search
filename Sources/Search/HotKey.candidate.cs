// Generated from Sources/Search/HotKey.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class HotKey
{
    private static EventHotKeyRef? registered;

    private static EventHandlerRef? handler;

    private static (uint code, uint modifiers)? current;

    public static Action? pressed;

    public static void clear()
    {
        if ((registered is { } __swiftOptional2))
        {
            new UnregisterEventHotKey(__swiftOptional2);
        }
        registered = null;
        current = null;
    }

    public static bool isSet
    {
        get
        {
            return (registered != null);
        }
    }
}

internal static class HotKeyFile
{
    private static readonly OSType launcherSignature = 0x5372_634C;
}
