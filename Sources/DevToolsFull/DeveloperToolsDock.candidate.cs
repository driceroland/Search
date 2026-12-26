// Generated from Sources/DevToolsFull/DeveloperToolsDock.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperPanel
{
    elements,
    console,
    network,
    sources,
    storage,
    performance,
    memory,
    lighthouse,
    recorder,
}

internal static class DeveloperPanelRawValues
{
    public static string RawValue(DeveloperPanel value) => value switch
    {
        DeveloperPanel.elements => "Elements",
        DeveloperPanel.console => "Console",
        DeveloperPanel.network => "Network",
        DeveloperPanel.sources => "Sources",
        DeveloperPanel.storage => "Application",
        DeveloperPanel.performance => "Performance",
        DeveloperPanel.memory => "Memory",
        DeveloperPanel.lighthouse => "Lighthouse",
        DeveloperPanel.recorder => "Recorder",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal sealed class DeveloperExtensionPanelState : ObservableObject
{
    public record struct Item(string id, string title, NSImage? icon)
    {
        public string id { get; init; } = id;
        public string title { get; init; } = title;
        public NSImage? icon { get; init; } = icon;
    }

    public record struct Selection(string id, NSView? view)
    {
        public string id { get; init; } = id;
        public NSView? view { get; init; } = view;
    }

    public List<Item> items = new List<Item> {  };

    public Selection? selection;

    private bool changingSelection = false;

    public Item? item(string id)
    {
        return items.first((__swiftArg2_0) => (__swiftArg2_0.id == id));
    }
}

internal enum DeveloperDockPosition
{
    window,
    left,
    bottom,
    right,
}

internal static class DeveloperDockPositionRawValues
{
    public static string RawValue(DeveloperDockPosition value) => value switch
    {
        DeveloperDockPosition.window => "window",
        DeveloperDockPosition.left => "left",
        DeveloperDockPosition.bottom => "bottom",
        DeveloperDockPosition.right => "right",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal sealed class DeveloperTools : ObservableObject
{
    private static readonly string dockKey = "developerTools.dock";

    public DeveloperToolsSession? session;

    private Task<void, Never>? closing;

    public double dockSize(bool vertical)
    {
        var kept = DevDefaults.store.@double(forKey: (vertical ? "developerTools.dock.height" : "developerTools.dock.width"));
        return ((kept > 0) ? kept : ((vertical ? 338 : 485)));
    }

    public void setDockSize(double size, bool vertical)
    {
        DevDefaults.store.set(Math.Max((vertical ? 182 : 270), size), forKey: (vertical ? "developerTools.dock.height" : "developerTools.dock.width"));
        FullPlugin.current?.host?.invalidate();
    }
}
