// Generated from Sources/Search/AgentBanner.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal struct AgentBar : View
{
    public AgentBar() { }

    public Browser browser;
}

private record struct AgentSessionBar(Browser browser) : View
{
    public Browser browser { get; init; } = browser;
    public AgentSession session;
}

internal record struct AgentStatus(Style style, double spacing = 2) : View
{
    public Style style { get; init; } = style;
    public enum Style
    {
        row,
        icon,
        door,
    }

    public Browser browser;

    public static double cardHeight(double row, bool auto)
    {
        return (row + ((auto ? 12 : 0)));
    }
}

private record struct AgentStatusFace(AgentStatus.Style style) : View
{
    public AgentStatus.Style style { get; init; } = style;
    public AgentSession session;

    public Preferences prefs;

    private bool hovering = false;
}

internal struct AgentMark : View
{
    public Tab tab;
}

internal struct StopAgentMenuItem : View
{
    public StopAgentMenuItem() { }

}

internal static class AgentWords
{
    public static string line(AgentSession session)
    {
        return (session.busy ? $"{(session.client)} is using Search" : $"{(session.client)}, idle");
    }

    public static string admitted(AgentSession session)
    {
        return $"{(session.client)} let in automatically";
    }

    public static string @short(AgentSession session)
    {
        return (session.auto ? $"{(line(session))} · Allowed automatically" : line(session));
    }
}

internal struct AgentQuestion : View
{
    public AgentSession session;

    private string detail
    {
        get
        {
            return AgentQuestion.detail(program: session.program, askedFor: session.askedFor);
        }
    }

    public static string detail(string program, string? askedFor)
    {
        var from = (program.isEmpty ? "" : $"From {(program)} on this Mac. ");
        var place = (askedFor.map((__swiftArg3_0) => $"It asked to work in {(__swiftArg3_0)}. ") ?? "It didn't say where to work, so it works in this window's space and profile. ");
        return (((from + place) + "It works in tabs of its own while you watch, until you press Stop. ") + "It never sees passwords, card numbers, private tabs or Settings.");
    }
}

private record struct ClickSpot(Action<NSView> made) : NSViewRepresentable
{
    public Action<NSView> made { get; init; } = made;
    public NSView makeNSView(Context context)
    {
        var view = new Spot();
        made(view);
        return view;
    }

    public void updateNSView(NSView view, Context context)
    {
    }
}
