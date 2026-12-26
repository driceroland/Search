// Generated from Sources/Search/Twins.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct TwinDef(Guid id, string url, string title, string? name = null, Guid? group = null);

internal static class Twins
{
    private static Dictionary<Guid, List<TwinDef>> rows = new Dictionary<Guid, List<TwinDef>> {  };

    private static Dictionary<Guid, List<TabGroup>> groupsBy = new Dictionary<Guid, List<TabGroup>> {  };

    private static bool live = false;

    public static List<TwinDef>? row(Guid space)
    {
        return rows[space];
    }

    public static void turnedOff()
    {
        live = false;
    }

    public static void forget(Guid space)
    {
        rows[space] = null;
        groupsBy[space] = null;
    }
}

partial class Browser
{
    public bool mirrors
    {
        get
        {
            return ((prefs.mirrorsTabs && regularWindow) && (!retired));
        }
    }

    public bool twinnable(Tab tab)
    {
        return (((tab.pin == null) && (tab.page == null)) && kept(tab));
    }

    public void joinTwins()
    {
        if (!(mirrors))
        {
            return;
        }
        Twins.turnedOn();
        twinsJoined = true;
        twinsChanged(@in: spaceID);
        foreach (var space in new Array(parked.keys))
        {
            twinsChanged(@in: space);
        }
        publishTwins();
    }

    public void leaveTwins()
    {
        twinsJoined = false;
        Twins.turnedOff();
    }

    private void letGoOfTwin(Tab tab)
    {
        closePeek(@for: tab);
        if ((editingTab == tab.id))
        {
            cancelTabEdit();
        }
        if ((floating == tab.id))
        {
            land(covering: false);
        }
        heldDialogs.removeValue(forKey: tab.id)?.forEach((__swiftArg8_0) => __swiftArg8_0.dismiss());
        dropQuestions(@for: tab.id);
        dropCertificateAsks(@for: tab.id);
        leaveSplit(tab);
    }

    public bool showsAway(Tab tab)
    {
        if (!((livePage(of: tab) != null)))
        {
            return false;
        }
        tab.away = true;
        return true;
    }

    public bool canShowTwin(Tab tab, Browser @in)
    {
        return (((mirrors && twinsJoined) && twinnable(tab)) && @in.prefs.mirrorsTabs);
    }
}
