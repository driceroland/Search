// Generated from Sources/Search/TabLift.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class TabLift
{
    private Panel? panel;

    private TabLift()
    {
    }

    public bool carrying
    {
        get
        {
            return (model.tab != null);
        }
    }

    public Tab.ID? shown
    {
        get
        {
            return model.tab?.id;
        }
    }

    public NSView? content
    {
        get
        {
            return panel?.contentView;
        }
    }

    public void put()
    {
        if (!(carrying))
        {
            return;
        }
        panel?.orderOut(null);
        model.tab = null;
    }

    private sealed class Model : ObservableObject
    {
        public Tab? tab;

        public bool icons = true;
    }

    private sealed class Panel : NSPanel
    {
        public static readonly double margin = 24;
    }
}

private struct Lifted : View
{
    public static readonly double width = 180;

    public static readonly double line = 30;

    public TabLift.Model model;

    private record struct Face(bool icons) : View
    {
        public bool icons { get; init; } = icons;
        public Tab tab;
    }
}
