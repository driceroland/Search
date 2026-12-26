// Generated from Sources/Search/SettingsIndex.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SettingsGroup(string id, SettingsPanel.Page page, string title, string icon)
{
    public string id { get; init; } = id;
    public SettingsPanel.Page page { get; init; } = page;
    public string title { get; init; } = title;
    public string icon { get; init; } = icon;
}

internal record struct SettingsItem(string id, string group, string icon, string title, string detail, string? more, List<string> keys, List<string> words, Kind kind, string? parent, bool findOnly, bool advanced, string? within)
{
    public string id { get; init; } = id;
    public string group { get; init; } = group;
    public string icon { get; init; } = icon;
    public string title { get; init; } = title;
    public string detail { get; init; } = detail;
    public enum Kind
    {
        control,
        action,
        wide,
        note,
    }
}

internal static class SettingsIndex
{
    public static SettingsGroup? group(string id)
    {
        return groups.first((__swiftArg1_0) => (__swiftArg1_0.id == id));
    }

    public static List<SettingsGroup> groups(SettingsPanel.Page of)
    {
        return groups.filter((__swiftArg2_0) => (__swiftArg2_0.page == of));
    }

    public static List<SettingsItem> items(string @in)
    {
        return items.filter((__swiftArg3_0) => ((((__swiftArg3_0.group == @in) && (!__swiftArg3_0.findOnly)) && (!__swiftArg3_0.advanced)) && (__swiftArg3_0.within == null)));
    }

    public static List<SettingsItem> advanced(SettingsPanel.Page of)
    {
        return groups(of: of).flatMap((group) => items.filter((__swiftArg4_0) => ((((__swiftArg4_0.group == group.id) && __swiftArg4_0.advanced) && (!__swiftArg4_0.findOnly)) && (__swiftArg4_0.within == null))));
    }

    public static List<SettingsItem> lines(string of)
    {
        return items.filter((__swiftArg5_0) => (__swiftArg5_0.within == of));
    }

    public static readonly HashSet<string> staysDimmed = new[] { "extensions.atTop" };

    public static List<SettingsItem> drawn
    {
        get
        {
            return items.filter((__swiftArg6_0) => ((!__swiftArg6_0.findOnly) && (__swiftArg6_0.within == null)));
        }
    }

    public static SettingsItem? item(string id)
    {
        return items.first((__swiftArg7_0) => (__swiftArg7_0.id == id));
    }

    private static bool holds(List<byte> hay, List<byte> word)
    {
        return hay.withUnsafeBytes((hay) => word.withUnsafeBytes((word) => (memmem(hay.baseAddress, hay.count, word.baseAddress, word.count) != null)));
    }
}

internal enum TabsLayout
{
    top,
    left,
    right,
    icons,
}

internal static class TabsLayoutRawValues
{
    public static string RawValue(TabsLayout value) => value switch
    {
        TabsLayout.top => "top",
        TabsLayout.left => "left",
        TabsLayout.right => "right",
        TabsLayout.icons => "icons",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum SleepChoice
{
    never,
    later,
    normal,
    sooner,
}

internal static class SleepChoiceRawValues
{
    public static string RawValue(SleepChoice value) => value switch
    {
        SleepChoice.never => "never",
        SleepChoice.later => "later",
        SleepChoice.normal => "normal",
        SleepChoice.sooner => "sooner",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum FloatOwn
{
    never,
    tabs,
    tabsOrApps,
}

internal static class FloatOwnRawValues
{
    public static string RawValue(FloatOwn value) => value switch
    {
        FloatOwn.never => "never",
        FloatOwn.tabs => "tabs",
        FloatOwn.tabsOrApps => "tabsOrApps",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum AutoplayChoice
{
    all,
    muted,
    never,
}

internal static class AutoplayChoiceRawValues
{
    public static string RawValue(AutoplayChoice value) => value switch
    {
        AutoplayChoice.all => "all",
        AutoplayChoice.muted => "muted",
        AutoplayChoice.never => "never",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum PeekChoice
{
    off,
    shift,
    optionShift,
    optionCommand,
    middle,
}

internal static class PeekChoiceRawValues
{
    public static string RawValue(PeekChoice value) => value switch
    {
        PeekChoice.off => "off",
        PeekChoice.shift => "shift",
        PeekChoice.optionShift => "optionShift",
        PeekChoice.optionCommand => "optionCommand",
        PeekChoice.middle => "middle",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal sealed class LikeArc : ObservableObject
{
    public Preferences.ArcSetup? before;

    public List<string> setUp(Preferences prefs)
    {
        var was = prefs.arcSnapshot;
        var changed = prefs.setUpLikeArc();
        if ((!changed.isEmpty))
        {
            before = was;
        }
        return changed;
    }

    public void undo(Preferences prefs)
    {
        if (!((before is { } __swiftOptional10)))
        {
            return;
        }
        prefs.restore(__swiftOptional10);
        this.before = null;
    }

    public bool undoable(Preferences prefs)
    {
        return ((before != null) && prefs.looksLikeArc);
    }

    public static string said(List<string> changed)
    {
        return (changed.isEmpty ? "Already set up like Arc" : ("Turned on: " + changed.joined)(separator: ", "));
    }
}
