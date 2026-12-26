// Generated from Sources/Search/MovePicked.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

partial class Browser
{
    public record struct MoveUndo(Guid space, List<Tab.ID> row, Dictionary<Tab.ID, Guid?> groupOf, Dictionary<Tab.ID, Guid?> folderOf, Dictionary<Tab.ID, bool> listedOf, List<TabGroup> groups, List<PinFolder> folders, List<TabSplit> splits, Tab.ID? active, Kind kind, List<string> scene)
    {
        public Guid space { get; init; } = space;
        public List<Tab.ID> row { get; init; } = row;
        public Dictionary<Tab.ID, Guid?> groupOf { get; init; } = groupOf;
        public Dictionary<Tab.ID, Guid?> folderOf { get; init; } = folderOf;
        public Dictionary<Tab.ID, bool> listedOf { get; init; } = listedOf;
        public List<TabGroup> groups { get; init; } = groups;
        public List<PinFolder> folders { get; init; } = folders;
        public List<TabSplit> splits { get; init; } = splits;
        public Tab.ID? active { get; init; } = active;
        public Kind kind { get; init; } = kind;
        public enum Kind
        {
            move,
            split,
            resize,
        }
    }

    public static MoveUndo? lastMove;

    private static bool moving = false;

    public bool canEnterFolder(Tab tab)
    {
        return (takesFolder(tab) || (((((tab.pin == null) && tab.isWeb) && (!tab.shy)) && (split(@for: tab) == null))));
    }

    public void putInFolder(List<Tab> several, Guid? into)
    {
        var eligible = several.filter((__swiftArg6_0) => canEnterFolder(__swiftArg6_0));
        if (!((!eligible.isEmpty)))
        {
            return;
        }
        foreach (var tab in eligible)
        {
            pin(tab, listed: true);
        }
        movePins(eligible, into: into);
    }
}
