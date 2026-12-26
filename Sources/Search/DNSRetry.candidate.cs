// Generated from Sources/Search/DNSRetry.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class DNSRetryPolicy
{
    public static readonly List<TimeInterval> delays = new List<TimeInterval> { 1, 3, 8 };

    public static readonly string trying = "Couldn't find this site. Trying again…";

    public static readonly string gaveUp = "Couldn't find this site.\nCheck the address or your connection.";

    public static bool isLookupFailure(long code)
    {
        return ((code == NSURLErrorCannotFindHost) || (code == NSURLErrorDNSLookupFailed));
    }

    public static TimeInterval? delay(long after)
    {
        return (delays.indices.contains(after) ? delays[after] : null);
    }
}

internal sealed class DNSRetry
{
    public Uri? url;

    public long done = 0;

    private bool eligible = false;

    private DispatchWorkItem? timer;

    public bool waitingForSight = false;

    private (Uri url, string? method, bool form)? asked;

    private Uri? guessed;

    public DNSRetry(Tab tab)
    {
        this.tab = tab;
    }

    public bool pending
    {
        get
        {
            return ((timer != null) || waitingForSight);
        }
    }

    public void typedGuess(Uri url)
    {
        guessed = url;
    }

    public void stop()
    {
        cancelTimer();
        waitingForSight = false;
        nextWait = null;
        url = null;
        eligible = false;
        Self.all.remove(this);
    }

    public Func<Tab, bool> sight = (tab) => (tab.built.map(LoadTurns.inSight) ?? false);

    public Action<Tab> load = (__swiftArg5_0) => __swiftArg5_0.reload();

    public TimeInterval? nextWait;

    private bool inSight
    {
        get
        {
            return (tab.map(sight) ?? false);
        }
    }

    private void cancelTimer()
    {
        timer?.cancel();
        timer = null;
    }

    public static void shown(PageView view)
    {
        foreach (var retry in all.allObjects)
        {
            retry.fire();
        }
    }

    public static void networkChanged()
    {
        foreach (var retry in all.allObjects)
        {
            retry.fire();
        }
    }

    private static bool same(Uri a, Uri b)
    {
        return (a.absoluteString == b.absoluteString);
    }

    private static NWPathMonitor? monitor;

    private static string? lastPath;

    public static Dictionary<string, long> testFailures = new Dictionary<string, long> {  };
}
