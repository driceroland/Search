// Generated from Sources/Search/PinFolderViews.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct PinFolderHeading(PinFolder folder, long depth, bool compact = false, bool interactive = true, bool target = false) : View
{
    public PinFolder folder { get; init; } = folder;
    public long depth { get; init; } = depth;
    public Browser browser;

    public Preferences prefs;

    private string draft = "";

    private bool hovering = false;

    private bool choosingColor = false;

    private bool focused;

    public static readonly double indent = 14;

    public static double height(Preferences prefs, bool compact)
    {
        return (compact ? GroupHeading.compactHeight : prefs.sideRow);
    }

    private double mark
    {
        get
        {
            return (prefs.roomyTabs ? 17 : 15);
        }
    }

    private bool editing
    {
        get
        {
            return (interactive && (browser.editingPinFolder == folder.id));
        }
    }

    private bool measured
    {
        get
        {
            return (interactive && prefs.pinFolderPeek);
        }
    }

    private bool peeks
    {
        get
        {
            return (measured && (!browser.folderPeek)(folder.id).isEmpty);
        }
    }

    private string glyph
    {
        get
        {
            if (folder.isLive)
            {
                return "dot.radiowaves.up.forward";
            }
            return (folder.collapsed ? "folder" : "folder.fill");
        }
    }

    private Color titleColour(bool hovering)
    {
        if (prefs.highContrastText)
        {
            return Palette.ink;
        }
        if (prefs.usesArcSidebar)
        {
            return (hovering ? Palette.ink.opacity(0.92) : Palette.ink.opacity(0.76));
        }
        return (hovering ? Palette.ink.opacity(0.7) : Palette.muted);
    }

    private void commit()
    {
        browser.renamePinFolder(folder.id, to: draft);
        browser.editingPinFolder = null;
    }
}

internal record struct PinFolderIndentGuides(long depth, double mark) : View
{
    public long depth { get; init; } = depth;
    public double mark { get; init; } = mark;
}

internal record struct PinFolderBand(Guid folder, long color, bool first, bool last = true)
{
    public Guid folder { get; init; } = folder;
    public long color { get; init; } = color;
    public bool first { get; init; } = first;
}

internal record struct FeedItemRow(Browser browser, FeedItem item, long depth, bool compact = false, bool interactive = true) : View
{
    public Browser browser { get; init; } = browser;
    public FeedItem item { get; init; } = item;
    public long depth { get; init; } = depth;
    public Preferences prefs;

    private bool hovering = false;
}

internal static class PinFolderMenu
{
    public record struct Entry(PinFolder folder, string title)
    {
        public PinFolder folder { get; init; } = folder;
        public string title { get; init; } = title;
    }
}

internal sealed class PinLineFrames
{
    public Dictionary<Guid, CGRect> rects = new Dictionary<Guid, CGRect> {  };
}
