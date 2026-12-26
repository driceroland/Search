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

public enum SplitAxis { Horizontal, Vertical }

public enum SplitEdge { Left, Right, Top, Bottom }

public readonly record struct SplitFrame(double X, double Y, double Width, double Height)
{
    public bool Contains(double x, double y) => x >= X && x <= X + Width && y >= Y && y <= Y + Height;
}

public readonly record struct SplitSeam(int? Lane, int Index, bool Upright, SplitFrame Frame);

public sealed record SplitGeometry(SplitFrame[] Pages, SplitSeam[] Seams);

// Pages are read lane by lane. Along sizes the lanes, Across sizes the pages within each lane.
public sealed record SplitShape(Guid[] Tabs, SplitAxis Axis, int[] Lanes, double[] Along, double[] Across)
{
    public static SplitShape Row(IReadOnlyList<Guid> tabs, IReadOnlyList<double>? sizes = null) =>
        new(tabs.ToArray(), SplitAxis.Horizontal, Enumerable.Repeat(1, tabs.Count).ToArray(),
            sizes?.ToArray() ?? Even(tabs.Count), Enumerable.Repeat(1d, tabs.Count).ToArray());

    public bool IsRow => Axis == SplitAxis.Horizontal && IsFlat;
    private bool IsFlat => Lanes.Length == Tabs.Length;
    private bool IsWide => Axis == SplitAxis.Horizontal;

    internal bool IsValid => Tabs is { Length: >= 2 and <= SplitLayout.Limit } &&
        Tabs.Distinct().Count() == Tabs.Length && Enum.IsDefined(Axis) &&
        Lanes is { Length: > 1 and <= SplitLayout.Limit } && Lanes.All(count => count is >= 1 and <= SplitLayout.Limit) &&
        Lanes.Sum() == Tabs.Length && Along?.Length == Lanes.Length && Across?.Length == Tabs.Length &&
        Along.All(Positive) && Across.All(Positive) && Math.Abs(Along.Sum() - 1) < 1e-8 &&
        Enumerable.Range(0, Lanes.Length).All(lane => Math.Abs(Across.Skip(LaneStart(lane)).Take(Lanes[lane]).Sum() - 1) < 1e-8);

    private static bool Positive(double value) => double.IsFinite(value) && value > 0;
    private static double[] Even(int count) => Enumerable.Repeat(1d / Math.Max(1, count), count).ToArray();
    public static bool IsAcross(SplitEdge edge) => edge is SplitEdge.Left or SplitEdge.Right;
    public static bool IsBefore(SplitEdge edge) => edge is SplitEdge.Left or SplitEdge.Top;
    private bool AlongLanes(SplitEdge edge) => IsAcross(edge) == IsWide;
    internal SplitEdge NextEdge => IsWide ? SplitEdge.Right : SplitEdge.Bottom;

    private int LaneStart(int lane) => Lanes.Take(lane).Sum();

    public bool TakesWhole(SplitEdge edge) => Tabs.Length < SplitLayout.Limit && (AlongLanes(edge) || IsFlat);

    public SplitShape? Insert(Guid tab, Guid target, SplitEdge edge, bool whole = false)
    {
        var index = Array.IndexOf(Tabs, target);
        if (index < 0 || Tabs.Contains(tab) || Tabs.Length >= SplitLayout.Limit || !Enum.IsDefined(edge))
            return null;
        if (Tabs.Length == 1) return Combine(this, Row([tab]), edge);
        var before = IsBefore(edge);
        if (whole && !AlongLanes(edge)) return IsFlat ? Combine(this, Row([tab]), edge) : null;

        var lane = 0;
        while (index >= LaneStart(lane) + Lanes[lane]) lane++;
        if (AlongLanes(edge))
        {
            var place = whole ? before ? 0 : Lanes.Length : lane + (before ? 0 : 1);
            var lanes = InsertAt(Lanes, place, 1);
            var tabPlace = LaneStart(place);
            return this with { Tabs = InsertAt(Tabs, tabPlace, tab), Lanes = lanes,
                Along = Even(lanes.Length), Across = InsertAt(Across, tabPlace, 1d) };
        }

        var stacked = (int[])Lanes.Clone();
        stacked[lane]++;
        var pages = InsertAt(Across, index + (before ? 0 : 1), 1d);
        Array.Fill(pages, 1d / stacked[lane], LaneStart(lane), stacked[lane]);
        return this with { Tabs = InsertAt(Tabs, index + (before ? 0 : 1), tab), Lanes = stacked, Across = pages };
    }

    private static T[] InsertAt<T>(T[] items, int at, T value) => [.. items[..at], value, .. items[at..]];

    public static SplitShape? Combine(SplitShape target, SplitShape carried, SplitEdge edge)
    {
        if (!Enum.IsDefined(edge) || target.Tabs.Length + carried.Tabs.Length > SplitLayout.Limit ||
            target.Tabs.Intersect(carried.Tabs).Any()) return null;
        var axis = IsAcross(edge) ? SplitAxis.Horizontal : SplitAxis.Vertical;
        var first = IsBefore(edge) ? carried : target;
        var second = IsBefore(edge) ? target : carried;
        var a = first.LanesGoing(axis);
        var b = second.LanesGoing(axis);
        if (a == null || b == null) return null;
        return new SplitShape([.. first.Tabs, .. second.Tabs], axis, [.. a.Value.Lanes, .. b.Value.Lanes],
            Even(a.Value.Lanes.Length + b.Value.Lanes.Length), [.. a.Value.Across, .. b.Value.Across]);
    }

    private (int[] Lanes, double[] Across)? LanesGoing(SplitAxis axis)
    {
        if (Axis == axis) return (Lanes, Across);
        return IsFlat ? ([Tabs.Length], Along) : null;
    }

    internal SplitShape Retain(IReadOnlySet<Guid> members)
    {
        var tabs = new List<Guid>();
        var lanes = new List<int>();
        var along = new List<double>();
        var across = new List<double>();
        for (var lane = 0; lane < Lanes.Length; lane++)
        {
            var start = LaneStart(lane);
            var kept = Enumerable.Range(start, Lanes[lane]).Where(i => members.Contains(Tabs[i])).ToArray();
            if (kept.Length == 0) continue;
            tabs.AddRange(kept.Select(i => Tabs[i]));
            lanes.Add(kept.Length);
            along.Add(Along[lane]);
            across.AddRange(SplitLayout.Shares(kept.Select(i => Across[i]).ToArray()));
        }
        if (lanes.Count == 1 && tabs.Count > 1)
            return new(tabs.ToArray(), IsWide ? SplitAxis.Vertical : SplitAxis.Horizontal,
                Enumerable.Repeat(1, tabs.Count).ToArray(), across.ToArray(), Enumerable.Repeat(1d, tabs.Count).ToArray());
        return new(tabs.ToArray(), Axis, lanes.ToArray(), SplitLayout.Shares(along), across.ToArray());
    }

    internal SplitShape Reverse() => new(Tabs.Reverse().ToArray(), Axis, Lanes.Reverse().ToArray(),
        Along.Reverse().ToArray(), Across.Reverse().ToArray());

    internal SplitShape Move(int index, int other)
    {
        var tabs = (Guid[])Tabs.Clone();
        (tabs[index], tabs[other]) = (tabs[other], tabs[index]);
        if (!IsFlat) return this with { Tabs = tabs };
        var along = (double[])Along.Clone();
        (along[index], along[other]) = (along[other], along[index]);
        return this with { Tabs = tabs, Along = along };
    }

    public SplitShape EvenOut() => this with { Along = Even(Lanes.Length),
        Across = Lanes.SelectMany(Even).ToArray() };

    internal bool SameSizes(SplitShape shape) =>
        Along.Zip(shape.Along, (a, b) => Math.Abs(a - b) < 1e-8).All(equal => equal) &&
        Across.Zip(shape.Across, (a, b) => Math.Abs(a - b) < 1e-8).All(equal => equal);

    public IReadOnlyList<double> SharesAt(SplitSeam seam) => seam.Lane is { } lane
        ? Across.AsSpan(LaneStart(lane), Lanes[lane]).ToArray() : Along;

    public SplitShape Resize(SplitSeam seam, IReadOnlyList<double> lengths)
    {
        var shares = SplitLayout.Shares(lengths);
        if (seam.Lane is not { } lane) return this with { Along = shares };
        var across = (double[])Across.Clone();
        shares.CopyTo(across, LaneStart(lane));
        return this with { Across = across };
    }

    public bool Fits(double width, double height)
    {
        var along = IsWide ? width : height;
        var across = IsWide ? height : width;
        var leastAlong = IsWide ? SplitLayout.MinimumPaneWidth : SplitLayout.MinimumPaneHeight;
        var leastAcross = IsWide ? SplitLayout.MinimumPaneHeight : SplitLayout.MinimumPaneWidth;
        static double Required(int count, double least) => count * least + (count - 1) * SplitLayout.Gutter;
        return along >= Required(Lanes.Length, leastAlong) && Lanes.All(count => across >= Required(count, leastAcross));
    }

    public SplitGeometry Geometry(double width, double height, double gutter = SplitLayout.Gutter,
        double leastWidth = SplitLayout.MinimumPaneWidth, double leastHeight = SplitLayout.MinimumPaneHeight)
    {
        var along = IsWide ? width : height;
        var across = IsWide ? height : width;
        var lengths = SplitLayout.VisibleWidths(Along, along - (Lanes.Length - 1) * gutter,
            IsWide ? leastWidth : leastHeight);
        var pages = new SplitFrame[Tabs.Length];
        var seams = new List<SplitSeam>();
        SplitFrame Frame(double start, double cross, double length, double breadth) => IsWide
            ? new(start, cross, length, breadth) : new(cross, start, breadth, length);
        double start = 0;
        for (var lane = 0; lane < Lanes.Length; lane++)
        {
            var index = LaneStart(lane);
            var count = Lanes[lane];
            var widths = SplitLayout.VisibleWidths(Across.AsSpan(index, count).ToArray(),
                across - (count - 1) * gutter, IsWide ? leastHeight : leastWidth);
            double cross = 0;
            for (var page = 0; page < count; page++)
            {
                pages[index + page] = Frame(start, cross, lengths[lane], widths[page]);
                cross += widths[page];
                if (page == count - 1) continue;
                seams.Add(new(lane, page, !IsWide, Frame(start, cross, lengths[lane], gutter)));
                cross += gutter;
            }
            start += lengths[lane];
            if (lane == Lanes.Length - 1) continue;
            seams.Add(new(null, lane, IsWide, Frame(start, 0, gutter, across)));
            start += gutter;
        }
        return new(pages, seams.ToArray());
    }
}

public static class SplitLayout
{
    public const int Limit = 4;
    public const int SettleMilliseconds = 90;
    public const int PartingMilliseconds = 300;
    public const double Gutter = 7;
    public const double MinimumPaneWidth = 250;
    public const double MinimumPaneHeight = 160;
    private const double Snap = 15;
    private const double Unsnap = 20;

    private static double MinimumShare(int count) => count <= 2 ? .2 : .1;

    public static double[] ResizeNeighbours(IReadOnlyList<double> widths, int divider, double delta,
        bool snap, ref bool snapped, double least = MinimumPaneWidth)
    {
        var result = widths.ToArray();
        var first = widths[divider];
        var total = first + widths[divider + 1];
        var minimum = Math.Min(total / 2, Math.Max(least, widths.Sum() * MinimumShare(widths.Count)));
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

    public static double[] VisibleWidths(IReadOnlyList<double> shares, double room, double least = MinimumPaneWidth)
    {
        room = Math.Max(0, room);
        if (room < least * shares.Count) return Enumerable.Repeat(room / shares.Count, shares.Count).ToArray();
        var widths = shares.Select(share => share * room).ToArray();
        ApplyMinimum(widths, least);
        return widths;
    }

    internal static double[] Shares(IReadOnlyList<double> lengths)
    {
        var total = lengths.Sum();
        return total > 0 && double.IsFinite(total) ? Clamp(lengths.Select(length => length / total).ToArray()) :
            Enumerable.Repeat(1d / Math.Max(1, lengths.Count), lengths.Count).ToArray();
    }

    public static SplitEdge? DropEdge(SplitFrame frame, double x, double y, SplitEdge? shown = null,
        Func<SplitEdge, bool>? allowed = null)
    {
        if (!frame.Contains(x, y) || frame.Width <= 0 || frame.Height <= 0) return null;
        var across = SideBand(frame.Width);
        var down = StackBand(frame.Height);
        (SplitEdge Edge, double Depth, double Band)[] edges =
        [
            (SplitEdge.Left, x - frame.X, across), (SplitEdge.Right, frame.X + frame.Width - x, across),
            (SplitEdge.Top, y - frame.Y, down), (SplitEdge.Bottom, frame.Y + frame.Height - y, down)
        ];
        return edges.Where(edge => (allowed?.Invoke(edge.Edge) ?? true) &&
                edge.Depth <= edge.Band + (edge.Edge == shown ? 20 : 0))
            .OrderBy(edge => edge.Depth / edge.Band).ThenBy(edge => edge.Edge != shown)
            .Select(edge => (SplitEdge?)edge.Edge).FirstOrDefault();
    }

    public static double SideBand(double width) => Math.Min(width / 2, Math.Max(120, width * .4));
    public static double StackBand(double height) => Math.Min(height / 2, Math.Max(64, height * .18));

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
    public List<SplitShape> SplitShapes { get; set; } = [];
    public HashSet<Guid> SplitFocus { get; set; } = [];

    internal void RememberSplitFocus(Guid id)
    {
        if (Splits.Find(split => split.Contains(id)) is not { } members) return;
        SplitFocus ??= [];
        SplitFocus.ExceptWith(members);
        SplitFocus.Add(id);
    }

    internal void ReplaceSplitFocus(Guid from, Guid to)
    {
        if (SplitFocus?.Remove(from) == true) SplitFocus.Add(to);
    }

    internal HashSet<Guid> SavedSplitFocus(IReadOnlySet<Guid> ids)
    {
        HashSet<Guid> saved = [];
        foreach (var split in Splits)
        {
            var members = split.Where(ids.Contains).ToArray();
            if (members.Length < 2) continue;
            if (ActiveId is { } active && members.Contains(active)) saved.Add(active);
            else
            {
                var focused = members.FirstOrDefault(id => SplitFocus?.Contains(id) == true);
                if (focused != Guid.Empty) saved.Add(focused);
            }
        }
        return saved;
    }

    public SplitShape ShapeFor(IReadOnlyList<Guid> members)
    {
        var ids = members.ToHashSet();
        foreach (var shape in SplitShapes ?? [])
        {
            if (shape == null || !shape.IsValid || !members.SequenceEqual(shape.Tabs.Where(ids.Contains))) continue;
            if (shape.Tabs.Length == members.Count) return shape;
            if (members.Count > 1) return shape.Retain(ids);
        }
        return SplitShape.Row(members, Shares(members));
    }

    internal List<SplitShape> SavedSplitShapes(IReadOnlySet<Guid> ids) => Splits
        .Select(split => split.Where(ids.Contains).Distinct().Take(SplitLayout.Limit).ToArray())
        .Where(members => members.Length > 1)
        .Select(ShapeFor).Where(shape => !shape.IsRow).ToList();

    internal void ForgetSplitShape(IReadOnlyList<Guid> members)
    {
        SplitShapes ??= [];
        SplitShapes.RemoveAll(shape => shape == null || !shape.IsValid ||
            members.Any(shape.Tabs.Contains));
    }

    internal void SetSplitShape(SplitShape shape)
    {
        ForgetSplitShape(shape.Tabs);
        if (shape.IsRow) SetSplitWidths(shape.Tabs, shape.Along);
        else
        {
            foreach (var tab in shape.Tabs) SplitWidths.Remove(tab);
            SplitShapes.Add(shape);
        }
    }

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
            var shape = ShapeFor(members);
            if (!shape.IsRow) continue;
            var shares = shape.Along;
            for (var i = 0; i < members.Length; i++) saved[members[i]] = shares[i];
        }
        return saved;
    }

    public double PaneShare(Guid id)
    {
        var split = Splits.Find(group => group.Contains(id));
        if (split == null) return 1;
        var shape = ShapeFor(split);
        var index = split.IndexOf(id);
        var lane = 0;
        var start = 0;
        while (index >= start + shape.Lanes[lane]) start += shape.Lanes[lane++];
        return shape.Along[lane] * shape.Across[index];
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
        ForgetSplitShape(members);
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
        Guid[][] Splits, Dictionary<Guid, double> Widths, SplitShape[] Shapes, HashSet<Guid> Focus, Tab? Active)
    {
        internal static SplitScene Capture(Workspace space) => new(space, space.Tabs.Select(SplitTabState.Of).ToArray(),
            space.Groups.Select(group => (group, group.Collapsed)).ToArray(),
            space.Splits.Select(split => split.ToArray()).ToArray(), new(space.SplitWidths),
            (space.SplitShapes ?? []).ToArray(), new(space.SplitFocus ?? []), space.Active);

        internal bool Matches(Workspace space) => Space == space &&
            Row.SequenceEqual(space.Tabs.Select(SplitTabState.Of)) &&
            Groups.SequenceEqual(space.Groups.Select(group => (group, group.Collapsed))) &&
            Splits.Length == space.Splits.Count && Splits.Zip(space.Splits).All(pair => pair.First.SequenceEqual(pair.Second)) &&
            Shapes.SequenceEqual(space.SplitShapes ?? []) &&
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
        Space.SplitShapes = before.Shapes.ToList();
        Space.SplitFocus = before.Focus;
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

    public Tab SplitEntry(Tab tab)
    {
        if (SplitOf(tab) is not { } members) return tab;
        if (Active is { } active && members.Contains(active.Id)) return active;
        var focused = members.FirstOrDefault(id => Space.SplitFocus?.Contains(id) == true);
        return focused == Guid.Empty ? tab : Space.Tabs.Find(item => item.Id == focused) ?? tab;
    }

    private Tab[] SplitMembers(Tab tab) => SplitOf(tab) is { } split
        ? split.Select(id => Space.Tabs.Find(item => item.Id == id)).OfType<Tab>().ToArray() : [tab];

    private bool CanSplitTab(Tab tab) => Space.Tabs.Contains(tab) && !Address.IsInternal(tab.Url);

    public bool CanAddSplitPane(Tab tab) => CanSplitTab(tab) && (SplitOf(tab)?.Count ?? 1) < SplitLayout.Limit;

    private SplitShape ShapeOf(Tab tab) => Space.ShapeFor(SplitOf(tab) is { } split ? split : [tab.Id]);

    public bool PairTabs(Tab anchor, Tab other, bool beside = false)
    {
        if (anchor == other || anchor.Private != other.Private || !CanSplitTab(anchor) || !CanSplitTab(other) ||
            SplitOf(anchor)?.Contains(other.Id) == true) return false;
        if (beside) return DropOnPane(other, anchor, SplitEdge.Right);
        var members = SplitMembers(anchor).ToList();
        var added = SplitMembers(other);
        if (members.Count + added.Length > SplitLayout.Limit) return false;
        var before = SplitScene.Capture(Space);
        members.AddRange(added);
        var rowAnchor = members.FirstOrDefault(tab => !tab.IsPin) ?? members[0];
        MakeSplit(members, rowAnchor, other);
        RememberSplitEdit(before);
        return true;
    }

    public bool SplitWithNewTab(Tab target)
    {
        if (!CanAddSplitPane(target)) return false;
        var before = SplitScene.Capture(Space);
        var shape = ShapeOf(target);
        var blank = new Tab { Private = target.Private, GroupId = target.GroupId };
        var made = shape.Insert(blank.Id, target.Id, shape.NextEdge)!;
        Space.Tabs.Insert(Space.Tabs.IndexOf(target) + 1, blank);
        var members = made.Tabs.Select(id => Space.Tabs.First(tab => tab.Id == id)).ToArray();
        var anchor = SplitMembers(target).FirstOrDefault(tab => !tab.IsPin) ?? target;
        MakeSplit(members, anchor, blank, made);
        RememberSplitEdit(before);
        return true;
    }

    public bool FillSplitPane(Tab blank, Tab tab)
    {
        if (blank.Url != Address.Blank || tab.Url == Address.Blank || !CanSplitTab(blank) ||
            !CanSplitTab(tab) || blank.Private != tab.Private || SplitOf(blank) is not { } split ||
            split.Contains(tab.Id)) return false;
        ForgetSplitUndo();
        if (tab.IsPin) HandOffSplitPin(tab);
        RemoveSplitMember(tab);
        var oldGroup = tab.GroupId;
        tab.GroupId = blank.GroupId;
        Space.Tabs.Remove(tab);
        Space.Tabs[Space.Tabs.IndexOf(blank)] = tab;
        var shape = Space.ShapeFor(split);
        Space.ForgetSplitShape(split);
        Space.SplitWidths.Remove(blank.Id);
        Space.ReplaceSplitFocus(blank.Id, tab.Id);
        split[split.IndexOf(blank.Id)] = tab.Id;
        Space.SetSplitShape(shape with { Tabs = split.ToArray() });
        if (oldGroup is Guid old && !Space.Tabs.Any(item => item.GroupId == old) &&
            !Space.Groups.Exists(group => group.ParentId == old))
            Space.Groups.RemoveAll(group => group.Id == old && !group.PinFolder);
        Switcher.Forget(blank.Id);
        Selection.Remove(blank.Id);
        Select(tab);
        return true;
    }

    private void MakeSplit(IReadOnlyList<Tab> members, Tab anchor, Tab focus, SplitShape? shape = null)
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
        if (shape == null) Space.RebalanceSplit(ids);
        else Space.SetSplitShape(shape);
        Select(focus);
    }

    private void HandOffSplitPin(Tab tab)
    {
        var split = SplitOf(tab);
        var shape = split == null ? null : Space.ShapeFor(split);
        var home = LeavePinAtHome(tab, tab.SharedPinUrl ?? tab.PinHome ?? tab.Url);
        if (split == null) return;
        Space.ForgetSplitShape(split);
        Space.ReplaceSplitFocus(tab.Id, home.Id);
        split[split.IndexOf(tab.Id)] = home.Id;
        Space.SplitWidths.Remove(tab.Id);
        if (shape != null)
            Space.SetSplitShape(shape with { Tabs = split.ToArray() });
    }

    private sealed record SplitSizing(Workspace Space, IReadOnlyList<Guid> Split, Guid[] Members,
        SplitShape Before, SplitShape After);
    private SplitSizing? lastSplitSizing;

    public bool CanUndoSplitSize => lastSplitSizing is { } sizing && sizing.Space == Space &&
        ReferenceEquals(sizing.Split, Space.Panes) && sizing.Members.SequenceEqual(Space.Panes) &&
        Space.ShapeFor(Space.Panes).SameSizes(sizing.After);

    public bool ResizeSplit(IReadOnlyList<double> widths)
    {
        var shape = Space.ShapeFor(Space.Panes);
        if (widths.Count != shape.Along.Length || widths.Any(width => !double.IsFinite(width) || width <= 0))
            return false;
        return ResizeSplit(shape with { Along = SplitLayout.Shares(widths) });
    }

    public bool ResizeSplit(SplitShape after)
    {
        var split = Space.Panes;
        if (!after.IsValid || !split.SequenceEqual(after.Tabs)) return false;
        var before = Space.ShapeFor(split);
        if (after.Axis != before.Axis || !after.Lanes.SequenceEqual(before.Lanes) || before.SameSizes(after)) return false;
        Space.SetSplitShape(after);
        lastSplitEdit = null;
        lastSplitSizing = new(Space, split, split.ToArray(), before, after);
        return true;
    }

    public bool UndoSplitSize()
    {
        if (!CanUndoSplitSize || lastSplitSizing is not { } sizing) return false;
        lastSplitSizing = null;
        Space.SetSplitShape(sizing.Before);
        return true;
    }

    public bool MoveInSplit(Tab tab, int step)
    {
        if (step is not (-1 or 1) || !Space.Tabs.Contains(tab) ||
            Space.Splits.Find(group => group.Contains(tab.Id)) is not { } split) return false;
        var index = split.IndexOf(tab.Id);
        var other = index + step;
        if (other < 0 || other >= split.Count) return false;
        ForgetSplitUndo();
        var moved = Space.ShapeFor(split).Move(index, other);
        (split[index], split[other]) = (split[other], split[index]);
        Space.SetSplitShape(moved);
        AlignSplitTabs(split);
        return true;
    }

    public bool SwapSplit(Tab tab)
    {
        if (!Space.Tabs.Contains(tab) || Space.Splits.Find(group => group.Contains(tab.Id)) is not { } split)
            return false;
        ForgetSplitUndo();
        var reversed = Space.ShapeFor(split).Reverse();
        split.Reverse();
        Space.SetSplitShape(reversed);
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
        var shape = Space.ShapeFor(split);
        Space.ForgetSplitShape(split);
        split.Remove(tab.Id);
        Space.SplitWidths.Remove(tab.Id);
        Space.SplitFocus?.Remove(tab.Id);
        if (split.Count < 2) RemoveSplit(split);
        else Space.SetSplitShape(shape.Retain(split.ToHashSet()));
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
        Space.ForgetSplitShape(split);
        Space.SplitFocus?.ExceptWith(split);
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
        return ApplyPaneDrop(source, target, ShapeOf(target).Insert(source.Id, target.Id,
            side == SplitSide.Left ? SplitEdge.Left : SplitEdge.Right));
    }

    public bool CanMoveSplitRow(Tab source, Tab target)
    {
        if (source.IsPin || target.IsPin || source.Private != target.Private ||
            !CanSplitTab(target) || SplitOf(source) is not { } split || split.Contains(target.Id)) return false;
        var members = SplitMembers(source);
        return members.Length == split.Count && members.All(tab => !tab.IsPin && tab.Private == source.Private);
    }

    public bool MoveSplitRow(Tab source, Tab target, bool after, bool separate = false)
    {
        if (!CanMoveSplitRow(source, target)) return false;
        var members = separate ? [source] : SplitMembers(source);
        var destination = SplitMembers(target);
        var before = SplitScene.Capture(Space);
        if (separate) RemoveSplitMember(source);
        var tabs = Space.Tabs;
        var oldGroups = members.Select(tab => tab.GroupId).OfType<Guid>().Distinct().ToArray();
        tabs.RemoveAll(members.Contains);
        var index = after ? tabs.FindLastIndex(destination.Contains) + 1 : tabs.FindIndex(destination.Contains);
        foreach (var member in members) member.GroupId = target.GroupId;
        tabs.InsertRange(index, members);
        foreach (var old in oldGroups)
            if (!tabs.Any(tab => tab.GroupId == old) && !Space.Groups.Exists(group => group.ParentId == old))
                Space.Groups.RemoveAll(group => group.Id == old && !group.PinFolder);
        if (before.Matches(Space)) return false;
        RememberSplitEdit(before);
        return true;
    }

    public SplitShape? PreviewPaneDrop(Tab source, Tab target, SplitEdge edge, bool whole = false, bool carrySplit = false)
    {
        if (source == target || source.Private != target.Private || !CanSplitTab(source) || !CanSplitTab(target)) return null;
        var shape = ShapeOf(target);
        if (carrySplit && SplitOf(source) is { })
        {
            if (shape.Tabs.Contains(source.Id)) return null;
            var carried = ShapeOf(source);
            if (shape.Tabs.Concat(carried.Tabs).Any(id => Space.Tabs.Find(tab => tab.Id == id) is not { IsPin: false } member ||
                member.Private != target.Private || !CanSplitTab(member))) return null;
            return SplitShape.Combine(shape, carried, edge);
        }
        if (target.IsPin && (!source.Pinned || !target.Pinned || source.SharedPinUrl != null || target.SharedPinUrl != null))
            shape = SplitShape.Row([target.Id]);
        if (shape.Tabs.Contains(source.Id))
            shape = shape.Retain(shape.Tabs.Where(id => id != source.Id).ToHashSet());
        return shape.Insert(source.Id, target.Id, edge, whole);
    }

    public bool DropOnPane(Tab source, Tab target, SplitEdge edge, bool whole = false, bool carrySplit = false) =>
        ApplyPaneDrop(source, target, PreviewPaneDrop(source, target, edge, whole, carrySplit));

    private bool ApplyPaneDrop(Tab source, Tab target, SplitShape? shape)
    {
        if (shape == null) return false;
        var before = SplitScene.Capture(Space);
        var anchor = SplitMembers(target).FirstOrDefault(tab => tab != source && !tab.IsPin) ?? target;
        var members = shape.Tabs.Select(id => Space.Tabs.First(tab => tab.Id == id)).ToArray();
        MakeSplit(members, anchor, source, shape);
        RememberSplitEdit(before);
        return true;
    }
}
