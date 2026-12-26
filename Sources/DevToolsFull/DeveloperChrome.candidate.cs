// Generated from Sources/DevToolsFull/DeveloperChrome.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct PillStyle(bool filled, Color tint) : ButtonStyle
{
    public View makeBody(Configuration configuration)
    {
        return new Capsule_(configuration: configuration, filled: filled, tint: tint);
    }

    private record struct Capsule_(ButtonStyleConfiguration configuration, bool filled, Color tint) : View
    {
        public ButtonStyleConfiguration configuration { get; init; } = configuration;
        public bool filled { get; init; } = filled;
        public Color tint { get; init; } = tint;
        private bool hovering = false;
    }
}

internal record struct SettingsRailRow(string icon, string title, bool on, long? count, Namespace.ID chosen, bool compact, Action act) : View
{
    public string icon { get; init; } = icon;
    public string title { get; init; } = title;
    public bool on { get; init; } = on;
    public long? count { get; init; } = count;
    public Namespace.ID chosen { get; init; } = chosen;
    public Action act { get; init; } = act;
    private bool hovering = false;
}
