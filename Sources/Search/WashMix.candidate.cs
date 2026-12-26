// Generated from Sources/Search/WashMix.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Mixing(SpaceLook? from, SpaceLook? toward, double amount, bool fromHome = false, bool towardHome = false)
{
    public SpaceLook? from { get; init; } = from;
    public SpaceLook? toward { get; init; } = toward;
    public double amount { get; init; } = amount;
    public double homeShare
    {
        get
        {
            return (((((1 - Double)(amount)) * ((fromHome ? 1 : 0))) + Double)(amount) * ((towardHome ? 1 : 0)));
        }
    }
}

internal sealed class WashMix : ObservableObject
{
    public Mixing? now;

    public void set(Mixing? next)
    {
        if ((now != next))
        {
            now = next;
        }
    }
}

partial class Browser
{
    private Space? spaceAt(long index)
    {
        if (spaces.indices.contains(index))
        {
            return spaces[index];
        }
        if ((index == (-1)))
        {
            return beyondPage((-1))?.space;
        }
        if ((index == spaces.count))
        {
            return beyondPage(1)?.space;
        }
        return null;
    }

    public bool homeCanShow
    {
        get
        {
            return ((prefs.homeThemeBehindSidebar && (!glassy)) && HomeBackground.behind(prefs));
        }
    }

    public SpaceLook? chromeWash
    {
        get
        {
            return (homeBehindChrome ? null : wash);
        }
    }
}
