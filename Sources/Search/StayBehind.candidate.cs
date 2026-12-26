// Generated from Sources/Search/StayBehind.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class StayBehind
{
    private static pid_t? lastOther;

    private static TimeInterval becameActive = 0;

    private static List<NSObjectProtocol> watching = new List<NSObjectProtocol> {  };

    private static (long window, TimeInterval until)? pending;

    public static readonly TimeInterval window = 1.5;

    private static (pid_t pid, TimeInterval at)? cameOver;

    public static pid_t? takeCameOver()
    {
        try
        {
            if (!((cameOver is { } __swiftOptional1) && ((ProcessInfo.processInfo.systemUptime - __swiftOptional1.at) < window)))
            {
                return null;
            }
            return __swiftOptional1.pid;
        }
        finally
        {
            cameOver = null;
        }
    }
}
