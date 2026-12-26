// Generated from Sources/Search/Plate.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct Rule(double? inset = null) : View
{
}

private struct RuleInsetKey : EnvironmentKey
{
    public static readonly double defaultValue = 14;
}

internal struct Caption : View
{
    public readonly string text;

    public Caption(string text)
    {
        this.text = text;
    }
}

internal record struct Hunt(string prompt = "Search") : View
{
    public string text;
}

internal struct Nothing : View
{
    public readonly string text;

    public Nothing(string text)
    {
        this.text = text;
    }
}

internal struct QuickIcon : View
{
    public readonly string symbol;

    public readonly string title;

    public Color tint = Palette.ink;

    public readonly Action act;

    private bool hovering = false;

    public QuickIcon(string symbol, string title, Color tint = Palette.ink, Action act)
    {
        this.symbol = symbol;
        this.title = title;
        this.tint = tint;
        this.act = act;
    }
}

internal struct Quick : View
{
    public readonly string title;

    public Color tint = Palette.ink;

    public readonly Action act;

    public Quick(string title, Color tint = Palette.ink, Action act)
    {
        this.title = title;
        this.tint = tint;
        this.act = act;
    }
}
