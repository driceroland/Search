// Generated from Sources/Search/Store.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class Store
{
    public static bool testing
    {
        get
        {
            return ((getenv("SEARCH_PROBE") != null) || fromBuildFolder);
        }
    }

    public static bool measuring
    {
        get
        {
            return (testing && (getenv("SEARCH_MEASURE") != null));
        }
    }

    public static bool keepsSignIns = false;

    private static Dictionary<ObjectIdentifier, long> policyPending = new Dictionary<ObjectIdentifier, long> {  };

    private static Dictionary<ObjectIdentifier, List<Action>> afterPolicy = new Dictionary<ObjectIdentifier, List<Action>> {  };

    public static bool networking = false;

    private static Any? firstInput;

    public static bool ownContainer
    {
        get
        {
            return (((Bundle.main.bundleIdentifier ?? "")) != "com.officecommun.search");
        }
    }

    public static Uri @file(string name)
    {
        return folder.appendingPathComponent(name);
    }
}

internal static class Backups
{
    public static bool keeps(string name)
    {
        return (new[] { "spaces.json", "pins.json", "pin-folders.json", "windows.json", "profiles.json", "session.json" }.contains(name) || ((name.hasPrefix("session-") && name.hasSuffix(".json"))));
    }

    public static readonly long days = 14;

    public static readonly long most = 30;

    public static readonly TimeInterval deletedFor = ((7 * 24) * 3600);

    public enum Going
    {
        bySync,
        byYou,
        forGood,
    }

    public static Uri folder
    {
        get
        {
            return Store.folder.appendingPathComponent("Backups", isDirectory: true);
        }
    }

    public static readonly long bookmarkCopies = 5;

    public static List<Uri> bookmarkCopies(string of)
    {
        @lock.@lock();
        try
        {
            return bookmarkCopies((stem(of) + "."));
        }
        finally
        {
            @lock.unlock();
        }
    }

    private static string today()
    {
        return day(of: DateTimeOffset.UtcNow);
    }
}
