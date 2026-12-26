// Generated from Sources/Search/TabGroups.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct GroupDropFrame(Guid group, Guid? tab, CGRect rect)
{
    public Guid group { get; init; } = group;
    public CGRect rect { get; init; } = rect;
}

internal record struct GroupDropTarget(Guid group, Guid? member = null, bool after = false)
{
    public Guid group { get; init; } = group;
}

internal struct GroupDropFrames : PreferenceKey
{
    public static Dictionary<Guid, GroupDropFrame> defaultValue = new Dictionary<Guid, GroupDropFrame> {  };
}

internal sealed class LooseFrames
{
    public Dictionary<Guid, CGRect> rects = new Dictionary<Guid, CGRect> {  };
}

internal record struct LooseDrop(Guid? before = null);

internal record struct GroupHeading(TabGroup group, bool horizontal = false, string? dragSpace = null, bool compact = false) : View
{
    public TabGroup group { get; init; } = group;
    public Browser browser;

    private string draft = "";

    private bool hovering = false;

    private bool dropping = false;

    private bool focused;

    private bool editing
    {
        get
        {
            return ((!inMap) && (browser.editingGroupID == group.id));
        }
    }

    private bool measured
    {
        get
        {
            return ((!inMap) && browser.prefs.pinFolderPeek);
        }
    }

    private bool peeks
    {
        get
        {
            return (measured && (!FolderPeek.listed)(group.id, @in: browser).isEmpty);
        }
    }

    private Color titleColour(bool hovering)
    {
        if (browser.prefs.highContrastText)
        {
            return Palette.ink;
        }
        return (hovering ? Palette.ink.opacity(0.7) : Palette.muted);
    }

    public static readonly double height = 24;

    public static readonly double compactHeight = 18;

    public static double testShortfall = 0;

    private static Dictionary<string, double> measured = new Dictionary<string, double> {  };

    public View body
    {
        get
        {
            if (compact)
            {
                @short;
            }
            else
            {
                @long;
            }
        }
    }

    private void commit()
    {
        browser.renameTabGroup(group.id, to: draft);
        browser.editingGroupID = null;
    }
}

internal record struct GroupHeadingShared(TabGroup group, string? dragSpace, bool horizontal = false) : ViewModifier
{
    public TabGroup group { get; init; } = group;
    public string? dragSpace { get; init; } = dragSpace;
    private static readonly string mark = "search-group:";

    public static string carrying(Guid id)
    {
        return (mark + id.uuidString);
    }

    public Browser browser;

    public bool dropping;

    private bool choosingColour = false;
}

internal record struct GroupBand(TabGroup group, Guid piece, bool first = false, bool last = false) : View
{
    public TabGroup group { get; init; } = group;
    public Guid piece { get; init; } = piece;
    public static readonly double radius = 9;

    public static readonly double height = 28;

    public struct Air : View
    {
        public static readonly double space = 8;
    }

    public record struct Drawn(Guid group, CGRect item, CGRect band);
}

private struct RecordsBandsKey : EnvironmentKey
{
    public static readonly bool defaultValue = false;
}
