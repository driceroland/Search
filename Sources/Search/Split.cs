using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    public bool PaneToolbars { get; set; }
    public bool SplitControls { get; set; }
    public bool SplitsOnDrop { get; set; } = true;
    public bool SplitsSideBySide { get; set; }

    [JsonIgnore] public bool SplitsInOneLine => Layout == TabLayout.Sidebar && SplitsOnDrop && SplitsSideBySide;

    public bool PaneToolbarsFor(int count) =>
        count > 1 && PaneToolbars && Layout == TabLayout.Sidebar && AlwaysShowAddress && AddressAbovePage;
}

public enum SplitSide { Left, Right }

public static class SplitLayout
{
    public const int Limit = 4;
    public const int SettleMilliseconds = 90;
    public const double Gutter = 7;
    public const double MinimumPaneWidth = 250;
    private const double Snap = 15;
    private const double Unsnap = 20;

    private static double MinimumShare(int count) => count <= 2 ? .2 : .1;

    public static double[] ResizeNeighbours(IReadOnlyList<double> widths, int divider, double delta,
        bool snap, ref bool snapped)
    {
        var result = widths.ToArray();
        var first = widths[divider];
        var total = first + widths[divider + 1];
        var minimum = Math.Min(total / 2, Math.Max(MinimumPaneWidth, widths.Sum() * MinimumShare(widths.Count)));
        var next = Math.Clamp(first + delta, minimum, total - minimum);
        if (snap)
        {
            var middle = total / 2;
            snapped = Math.Abs(next - middle) <= (snapped ? Unsnap : Snap);
            if (snapped) next = middle;
        }
        result[divider] = next;
        result[divider + 1] = total - next;
        return result;
    }

    public static double[] EvenNeighbours(IReadOnlyList<double> shares, int divider)
    {
        var result = shares.ToArray();
        result[divider] = result[divider + 1] = (shares[divider] + shares[divider + 1]) / 2;
        return result;
    }

    public static double[] VisibleWidths(IReadOnlyList<double> shares, double room)
    {
        var widths = shares.Select(share => share * room).ToArray();
        ApplyMinimum(widths, MinimumPaneWidth);
        return widths;
    }

    // The middle half of a column row is a split target. Its top and bottom
    // quarters remain available to reorder tabs, including in a group.
    public static SplitSide? DropSide(double x, double y, double width, double height)
    {
        if (!double.IsFinite(x + y + width + height) || width <= 0 || height <= 0 ||
            x < 0 || x >= width || Math.Abs(y - height * .5) > height * .25) return null;
        return x < width / 2 ? SplitSide.Left : SplitSide.Right;
    }

    public static double[] Clamp(IReadOnlyList<double> sizes)
    {
        if (sizes.Count == 0) return [];
        if (sizes.Count == 2)
        {
            var minimum = MinimumShare(sizes.Count);
            var first = double.IsFinite(sizes[0]) ? Math.Clamp(sizes[0], minimum, 1 - minimum) : .5;
            return [first, 1 - first];
        }
        var result = sizes.Select(size => double.IsFinite(size) && size > 0 ? size : 1).ToArray();
        var sum = result.Sum();
        if (!double.IsFinite(sum)) return Enumerable.Repeat(1d / sizes.Count, sizes.Count).ToArray();
        for (var i = 0; i < result.Length; i++) result[i] /= sum;
        ApplyMinimum(result, MinimumShare(sizes.Count));
        return result;
    }

    private static void ApplyMinimum(double[] widths, double minimum)
    {
        var missing = widths.Sum(width => Math.Max(0, minimum - width));
        var spare = widths.Sum(width => Math.Max(0, width - minimum));
        if (missing > 0 && spare > 0)
            for (var i = 0; i < widths.Length; i++)
                widths[i] = widths[i] < minimum ? minimum : widths[i] - (widths[i] - minimum) / spare * missing;
    }
}

public sealed partial class Workspace
{
    // Keep shares by tab ID. A divider change survives a redraw, a page
    // changing places and a session restore without changing the order schema.
    public Dictionary<Guid, double> SplitWidths { get; set; } = [];

    private double[] Shares(IReadOnlyList<Guid> members)
    {
        var weights = members.Select(id => SplitWidths?.GetValueOrDefault(id) ?? 0).ToArray();
        if (weights.Any(weight => !double.IsFinite(weight) || weight <= 0))
            return Enumerable.Repeat(1d / members.Count, members.Count).ToArray();
        var sum = weights.Sum();
        return SplitLayout.Clamp(weights.Select(weight => weight / sum).ToArray());
    }

    internal Dictionary<Guid, double> SavedSplitWidths(IReadOnlySet<Guid> ids)
    {
        var saved = new Dictionary<Guid, double>();
        foreach (var split in Splits)
        {
            var members = split.Where(ids.Contains).ToArray();
            if (members.Length < 2) continue;
            var shares = Shares(members);
            for (var i = 0; i < members.Length; i++) saved[members[i]] = shares[i];
        }
        return saved;
    }

    public double PaneShare(Guid id)
    {
        var split = Splits.Find(group => group.Contains(id));
        if (split == null) return 1;
        return Shares(split)[split.IndexOf(id)];
    }

    public bool SetSplitWidths(IReadOnlyList<Guid> members, IReadOnlyList<double> widths)
    {
        if (members.Count != widths.Count || members.Count is < 2 or > SplitLayout.Limit ||
            !Splits.Exists(split => split.SequenceEqual(members)) ||
            widths.Any(width => !double.IsFinite(width) || width <= 0)) return false;
        var total = widths.Sum();
        if (!double.IsFinite(total)) return false;
        var shares = SplitLayout.Clamp(widths.Select(width => width / total).ToArray());
        var changed = false;
        for (var i = 0; i < members.Count; i++)
        {
            changed |= Math.Abs(SplitWidths.GetValueOrDefault(members[i]) - shares[i]) > 1e-8;
            SplitWidths[members[i]] = shares[i];
        }
        return changed;
    }

    public void RebalanceSplit(IReadOnlyList<Guid> members)
    {
        foreach (var id in members) SplitWidths[id] = 1d / members.Count;
    }
}

public sealed partial class Browser
{
    private sealed record SplitTabState(Tab Tab, Guid? Group, bool Pinned, bool Listed, string? SharedHome,
        string? Home, string? PinTitle, string? Letter, string? Name, bool PutDown, DateTimeOffset? LetGo,
        DateTimeOffset LastUsed)
    {
        internal static SplitTabState Of(Tab tab) => new(tab, tab.GroupId, tab.Pinned, tab.PinnedAsRow,
            tab.SharedPinUrl, tab.PinHome, tab.PinTitle, tab.PinLetter, tab.Name, tab.PutDown, tab.LetGo,
            tab.LastUsed);

        internal void Restore()
        {
            Tab.GroupId = Group;
            Tab.Pinned = Pinned;
            Tab.PinnedAsRow = Listed;
            Tab.SharedPinUrl = SharedHome;
            Tab.PinHome = Home;
            Tab.PinTitle = PinTitle;
            Tab.PinLetter = Letter;
            Tab.Name = Name;
            Tab.PutDown = PutDown;
            Tab.LetGo = LetGo;
        }
    }

    private sealed record SplitScene(Workspace Space, SplitTabState[] Row, (TabGroup Group, bool Collapsed)[] Groups,
        Guid[][] Splits, Dictionary<Guid, double> Widths, Tab? Active)
    {
        internal static SplitScene Capture(Workspace space) => new(space, space.Tabs.Select(SplitTabState.Of).ToArray(),
            space.Groups.Select(group => (group, group.Collapsed)).ToArray(),
            space.Splits.Select(split => split.ToArray()).ToArray(), new(space.SplitWidths), space.Active);

        internal bool Matches(Workspace space) => Space == space &&
            Row.SequenceEqual(space.Tabs.Select(SplitTabState.Of)) &&
            Groups.SequenceEqual(space.Groups.Select(group => (group, group.Collapsed))) &&
            Splits.Length == space.Splits.Count && Splits.Zip(space.Splits).All(pair => pair.First.SequenceEqual(pair.Second)) &&
            Widths.Count == space.SplitWidths.Count &&
            Widths.All(pair => space.SplitWidths.TryGetValue(pair.Key, out var width) && width == pair.Value);
    }

    private sealed record SplitAddition(Tab Tab, string Url, string Draft, bool Looked);
    private sealed record SplitEdit(SplitScene Before, SplitScene After, SplitAddition[] Additions);
    private SplitEdit? lastSplitEdit;

    public bool CanUndoSplitEdit => lastSplitEdit is { } edit && edit.After.Matches(Space) &&
        edit.Additions.All(item => item.Tab.Url == item.Url && item.Tab.Draft == item.Draft &&
            item.Tab.Looked == item.Looked);

    public bool CanUndoNewSplitPane => lastSplitEdit is { } edit && CanUndoSplitEdit &&
        edit.Additions.Any(item => item.Tab == Active && item.Url == Address.Blank);

    public void ForgetSplitUndo()
    {
        lastSplitEdit = null;
        lastSplitSizing = null;
    }

    private void RememberSplitEdit(SplitScene before)
    {
        var existing = before.Row.Select(item => item.Tab).ToHashSet();
        var additions = Space.Tabs.Where(tab => !existing.Contains(tab))
            .Select(tab => new SplitAddition(tab, tab.Url, tab.Draft, tab.Looked)).ToArray();
        lastSplitSizing = null;
        lastSplitEdit = new(before, SplitScene.Capture(Space), additions);
    }

    public Tab[]? UndoSplitEdit()
    {
        var edit = CanUndoSplitEdit ? lastSplitEdit : null;
        lastSplitEdit = null;
        if (edit == null) return null;

        var before = edit.Before;
        var removed = edit.Additions.Select(item => item.Tab).ToArray();
        foreach (var tab in removed) Switcher.Forget(tab.Id);
        foreach (var item in before.Row) item.Restore();
        Space.Tabs = before.Row.Select(item => item.Tab).ToList();
        Space.Groups = before.Groups.Select(item => item.Group).ToList();
        foreach (var (group, collapsed) in before.Groups) group.Collapsed = collapsed;
        Space.Splits = before.Splits.Select(split => split.ToList()).ToList();
        Space.SplitWidths = before.Widths;
        Space.ActiveId = before.Active?.Id;
        Selection.Clear();
        VisitActiveRow();
        return removed;
    }

    private Tab[]? SelectedSplit()
    {
        if (Selection.Count is < 2 or > SplitLayout.Limit) return null;
        var picked = SelectionOrder().Where(tab => Selection.Contains(tab.Id)).ToArray();
        if (picked.Length != Selection.Count ||
            picked.Any(tab => tab.Private != picked[0].Private || Address.IsInternal(tab.Url)) ||
            Space.Splits.Any(split => picked.All(tab => split.Contains(tab.Id)))) return null;
        return picked;
    }

    public int SplitSelectionCount(Tab tab) =>
        Selection.Contains(tab.Id) ? SelectedSplit()?.Length ?? 0 : 0;

    public bool SplitSelection(Tab? focus = null)
    {
        if (SelectedSplit() is not { } picked) return false;
        var before = SplitScene.Capture(Space);
        var anchor = picked.FirstOrDefault(item => !item.IsPin) ?? picked[0];
        MakeSplit(picked, anchor, focus != null && picked.Contains(focus) ? focus : picked[^1]);
        RememberSplitEdit(before);
        return true;
    }

    private List<Guid>? SplitOf(Tab tab) => Space.Splits.Find(split => split.Contains(tab.Id));

    private Tab[] SplitMembers(Tab tab) => SplitOf(tab) is { } split
        ? split.Select(id => Space.Tabs.Find(item => item.Id == id)).OfType<Tab>().ToArray() : [tab];

    private bool CanSplitTab(Tab tab) => Space.Tabs.Contains(tab) && !Address.IsInternal(tab.Url);

    public bool PairTabs(Tab anchor, Tab other, bool beside = false)
    {
        if (anchor == other || anchor.Private != other.Private || !CanSplitTab(anchor) || !CanSplitTab(other) ||
            SplitOf(anchor)?.Contains(other.Id) == true) return false;
        var members = SplitMembers(anchor).ToList();
        Tab[] added = beside ? [other] : SplitMembers(other);
        if (members.Count + added.Length > SplitLayout.Limit) return false;
        var before = SplitScene.Capture(Space);
        var place = beside ? members.IndexOf(anchor) + 1 : members.Count;
        members.InsertRange(place, added);
        var rowAnchor = members.FirstOrDefault(tab => !tab.IsPin) ?? members[0];
        MakeSplit(members, rowAnchor, other);
        RememberSplitEdit(before);
        return true;
    }

    public bool SplitWithNewTab(Tab target)
    {
        if (!CanSplitTab(target) || SplitOf(target)?.Count >= SplitLayout.Limit) return false;
        var before = SplitScene.Capture(Space);
        var members = SplitMembers(target).ToList();
        var blank = new Tab { Private = target.Private, GroupId = target.GroupId };
        Space.Tabs.Insert(Space.Tabs.IndexOf(target) + 1, blank);
        members.Insert(members.IndexOf(target) + 1, blank);
        var anchor = members.FirstOrDefault(tab => tab != blank && !tab.IsPin) ?? target;
        MakeSplit(members, anchor, blank);
        RememberSplitEdit(before);
        return true;
    }

    private void MakeSplit(IReadOnlyList<Tab> members, Tab anchor, Tab focus)
    {
        var pinned = members.All(tab => tab.Pinned && tab.SharedPinUrl == null);
        var group = !anchor.IsPin || pinned ? anchor.GroupId : null;
        var oldGroups = members.Select(tab => tab.GroupId).OfType<Guid>().Distinct().ToArray();
        foreach (var tab in members)
        {
            // The live page goes into the split while its pin and any pinned
            // split it belongs to keep a tab at home.
            if (!pinned && tab.IsPin) HandOffSplitPin(tab);
            RemoveSplitMember(tab);
            tab.GroupId = group;
            if (pinned) tab.PinnedAsRow = anchor.PinnedAsRow;
        }
        foreach (var tab in members)
            if (tab != anchor) Space.Tabs.Remove(tab);
        var index = Space.Tabs.IndexOf(anchor);
        Space.Tabs.RemoveAt(index);
        Space.Tabs.InsertRange(index, members);
        foreach (var old in oldGroups)
            if (!Space.Tabs.Any(tab => tab.GroupId == old) && !Space.Groups.Exists(item => item.ParentId == old))
                Space.Groups.RemoveAll(item => item.Id == old && !item.PinFolder);
        var ids = members.Select(tab => tab.Id).ToList();
        Space.Splits.Add(ids);
        Space.RebalanceSplit(ids);
        Select(focus);
    }

    private void HandOffSplitPin(Tab tab)
    {
        var split = SplitOf(tab);
        var home = LeavePinAtHome(tab, tab.SharedPinUrl ?? tab.PinHome ?? tab.Url);
        if (split == null) return;
        split[split.IndexOf(tab.Id)] = home.Id;
        if (Space.SplitWidths.Remove(tab.Id, out var width)) Space.SplitWidths[home.Id] = width;
    }

    private sealed record SplitSizing(Workspace Space, IReadOnlyList<Guid> Split, Guid[] Members,
        double[] Before, double[] After);
    private SplitSizing? lastSplitSizing;

    public bool CanUndoSplitSize => lastSplitSizing is { } sizing && sizing.Space == Space &&
        ReferenceEquals(sizing.Split, Space.Panes) && sizing.Members.SequenceEqual(Space.Panes) &&
        Space.Panes.Select(Space.PaneShare).Zip(sizing.After).All(pair => Math.Abs(pair.First - pair.Second) < 1e-8);

    public bool ResizeSplit(IReadOnlyList<double> widths)
    {
        var split = Space.Panes;
        var before = split.Select(Space.PaneShare).ToArray();
        if (!Space.SetSplitWidths(split, widths)) return false;
        var after = split.Select(Space.PaneShare).ToArray();
        if (before.Zip(after).All(pair => Math.Abs(pair.First - pair.Second) < 1e-8)) return false;
        lastSplitEdit = null;
        lastSplitSizing = new(Space, split, split.ToArray(), before, after);
        return true;
    }

    public bool UndoSplitSize()
    {
        if (!CanUndoSplitSize || lastSplitSizing is not { } sizing) return false;
        lastSplitSizing = null;
        return Space.SetSplitWidths(Space.Panes, sizing.Before);
    }

    public bool MoveInSplit(Tab tab, int step)
    {
        if (step is not (-1 or 1) || !Space.Tabs.Contains(tab) ||
            Space.Splits.Find(group => group.Contains(tab.Id)) is not { } split) return false;
        var index = split.IndexOf(tab.Id);
        var other = index + step;
        if (other < 0 || other >= split.Count) return false;
        ForgetSplitUndo();
        (split[index], split[other]) = (split[other], split[index]);
        AlignSplitTabs(split);
        return true;
    }

    public bool SwapSplit(Tab tab)
    {
        if (!Space.Tabs.Contains(tab) || Space.Splits.Find(group => group.Contains(tab.Id)) is not { } split)
            return false;
        ForgetSplitUndo();
        split.Reverse();
        AlignSplitTabs(split);
        return true;
    }

    private void AlignSplitTabs(List<Guid> split)
    {
        var tabs = Space.Tabs;
        var members = split.Select(id => tabs.Find(tab => tab.Id == id)).OfType<Tab>().ToArray();
        if (members.Length != split.Count) return;
        var at = tabs.FindIndex(tab => split.Contains(tab.Id));
        tabs.RemoveAll(tab => split.Contains(tab.Id));
        tabs.InsertRange(at, members);
    }

    public bool LeaveSplit(Tab tab)
    {
        if (!Space.Tabs.Contains(tab) || SplitOf(tab) == null) return false;
        var before = SplitScene.Capture(Space);
        RemoveSplitMember(tab);
        RememberSplitEdit(before);
        return true;
    }

    private void RemoveSplitMember(Tab tab)
    {
        if (SplitOf(tab) is not { } split) return;
        split.Remove(tab.Id);
        Space.SplitWidths.Remove(tab.Id);
        if (split.Count < 2) RemoveSplit(split);
    }

    public bool SeparateSplit(Tab tab)
    {
        if (!Space.Tabs.Contains(tab) || SplitOf(tab) is not { } split) return false;
        var before = SplitScene.Capture(Space);
        RemoveSplit(split);
        RememberSplitEdit(before);
        return true;
    }

    private void RemoveSplit(List<Guid> split)
    {
        Space.Splits.Remove(split);
        foreach (var id in split) Space.SplitWidths.Remove(id);
    }

    public bool CanDropOnTab(Tab source, Tab target)
    {
        if (!prefs.SplitsOnDrop || prefs.Layout != TabLayout.Sidebar || source == target || source.IsPin || target.IsPin ||
            source.Private != target.Private || Address.IsInternal(source.Url) || Address.IsInternal(target.Url) ||
            !Space.Tabs.Contains(source) || !Space.Tabs.Contains(target)) return false;
        var existing = Space.Splits.Find(group => group.Contains(target.Id));
        return existing == null || existing.Count < SplitLayout.Limit && !existing.Contains(source.Id);
    }

    public bool DropOnTab(Tab source, Tab target, SplitSide side)
    {
        if (!Enum.IsDefined(side) || !CanDropOnTab(source, target)) return false;
        var before = SplitScene.Capture(Space);
        var members = SplitMembers(target).ToList();
        var anchor = members[0];
        members.Insert(members.IndexOf(target) + (side == SplitSide.Left ? 0 : 1), source);
        MakeSplit(members, anchor, source);
        RememberSplitEdit(before);
        return true;
    }
}
