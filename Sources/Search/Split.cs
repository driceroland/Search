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
            var first = double.IsFinite(sizes[0]) ? Math.Clamp(sizes[0], .2, .8) : .5;
            return [first, 1 - first];
        }
        var result = sizes.Select(size => double.IsFinite(size) && size > 0 ? size : 1).ToArray();
        var sum = result.Sum();
        if (!double.IsFinite(sum)) return Enumerable.Repeat(1d / sizes.Count, sizes.Count).ToArray();
        for (var i = 0; i < result.Length; i++) result[i] /= sum;
        const double least = .1;
        var missing = result.Sum(size => Math.Max(0, least - size));
        var spare = result.Sum(size => Math.Max(0, size - least));
        if (missing > 0 && spare > 0)
            for (var i = 0; i < result.Length; i++)
                result[i] = result[i] < least ? least : result[i] - (result[i] - least) / spare * missing;
        return result;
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
    public bool MoveInSplit(Tab tab, int step)
    {
        if (step is not (-1 or 1) || !Space.Tabs.Contains(tab) ||
            Space.Splits.Find(group => group.Contains(tab.Id)) is not { } split) return false;
        var index = split.IndexOf(tab.Id);
        var other = index + step;
        if (other < 0 || other >= split.Count) return false;
        (split[index], split[other]) = (split[other], split[index]);
        AlignSplitTabs(split);
        return true;
    }

    public bool SwapSplit(Tab tab)
    {
        if (!Space.Tabs.Contains(tab) || Space.Splits.Find(group => group.Contains(tab.Id)) is not { } split)
            return false;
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
        if (!Space.Tabs.Contains(tab) || Space.Splits.Find(group => group.Contains(tab.Id)) is not { } split)
            return false;
        split.Remove(tab.Id);
        Space.SplitWidths.Remove(tab.Id);
        if (split.Count < 2)
        {
            Space.Splits.Remove(split);
            foreach (var other in split) Space.SplitWidths.Remove(other);
        }
        return true;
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
        LeaveSplit(source);
        var split = Space.Splits.Find(group => group.Contains(target.Id));
        if (split == null) Space.Splits.Add(split = [target.Id]);
        var oldGroup = source.GroupId;
        source.GroupId = target.GroupId;
        // The carried tab joins at the target's position, not at the earliest
        // position either tab happened to occupy before the drag.
        Space.Tabs.Remove(source);
        Space.Tabs.Insert(Space.Tabs.IndexOf(target) + 1, source);
        split.Insert(split.IndexOf(target.Id) + (side == SplitSide.Left ? 0 : 1), source.Id);
        Space.RebalanceSplit(split);
        AlignSplitTabs(split);
        if (oldGroup != null && !Space.Tabs.Any(item => item.GroupId == oldGroup) &&
            !Space.Groups.Exists(group => group.ParentId == oldGroup))
            Space.Groups.RemoveAll(group => group.Id == oldGroup && !group.IsLive && !group.PinFolder);
        Select(source);
        return true;
    }
}
