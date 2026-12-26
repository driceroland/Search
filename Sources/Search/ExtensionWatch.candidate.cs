// Generated from Sources/Search/ExtensionWatch.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class ExtensionEar
{
    public readonly string extensionID;

    public bool worker = false;

    public readonly Action say;

    public readonly Func<bool> hears;

    public readonly Action close;

    public TimeInterval threshold = 60;

    public string told = "active";
}

internal sealed class GroupWatch
{
    public record struct Shape(Guid id, string name, bool collapsed)
    {
        public Guid id { get; init; } = id;
        public string name { get; init; } = name;
        public bool collapsed { get; init; } = collapsed;
    }

    private readonly Func<HashSet<Shape>> read;

    private readonly Action<Action> soon;

    private List<ExtensionEar> ears = new List<ExtensionEar> {  };

    private bool settling = false;

    public GroupWatch(Func<HashSet<Shape>> read, Action<Action> soon)
    {
        this.read = read;
        this.soon = soon;
    }

    public bool isListened
    {
        get
        {
            return (!ears.isEmpty);
        }
    }
}

internal sealed class IdleWatch
{
    public record struct Reading(bool locked, TimeInterval quiet);

    private readonly Func<Reading> read;

    private readonly Func<TimeInterval, Action, Action> after;

    private readonly Func<Action, Action> signals;

    private List<ExtensionEar> ears = new List<ExtensionEar> {  };

    private Action? cancelCheck;

    private Action? stopSignals;

    public IdleWatch(Func<Reading> read, Func<TimeInterval, Action, Action> after, Func<Action, Action> signals)
    {
        this.read = read;
        this.after = after;
        this.signals = signals;
    }

    public bool isRunning
    {
        get
        {
            return ((cancelCheck != null) || (stopSignals != null));
        }
    }

    private void stop()
    {
        cancelCheck();
        cancelCheck = null;
        stopSignals();
        stopSignals = null;
    }
}

internal static class ExtensionWatch
{
    public static string idleState(TimeInterval threshold)
    {
        return IdleWatch.state(new IdleWatch.Reading(locked: screenLocked, quiet: quietSeconds), threshold: threshold);
    }

    private static Dictionary<ObjectIdentifier, ExtensionEar> open = new Dictionary<ObjectIdentifier, ExtensionEar> {  };

    private static void release(ExtensionEar ear)
    {
        ear.groups?.remove(ear);
        idle.remove(ear);
        open[new ObjectIdentifier(ear)] = null;
        ear.close();
    }

    private static void sweep()
    {
        foreach (var ear in open.values)
        {
            release(ear);
        }
    }

    public static void workerGone(string of)
    {
        foreach (var ear in open.values)
        {
            release(ear);
        }
    }
}
