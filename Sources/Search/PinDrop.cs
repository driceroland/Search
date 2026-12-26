namespace Search.Core;

public readonly record struct PinCell(double X, double Y, double Width, double Height);
public enum DropZone { None, Squares, Listed, Loose }

public static class PinDrop
{
    public static DropZone Zone(double x, double y, double width, double? gridBottom, PinCell? listed)
    {
        if (x < -10 || x > width + 10) return DropZone.None;
        if (y < (gridBottom + 5 ?? 0)) return DropZone.Squares;
        return listed is { Height: > 0 } area && y < area.Y + area.Height + 1 ? DropZone.Listed : DropZone.Loose;
    }

    public static int LooseInsertion(int slot, int carrying) => slot > carrying ? slot + 1 : slot;
    public static int LooseSlot(int insertion, int carrying) => insertion > carrying ? insertion - 1 : insertion;

    public static int RowSlot(double y, IReadOnlyList<double> heights, double gap, (int At, double Height)? ghost = null)
    {
        double top = 0;
        for (var index = 0; index < heights.Count; index++)
        {
            if (ghost is { } space && space.At == index)
            {
                if (y < top + space.Height) return index;
                top += space.Height + gap;
            }
            if (y < top + heights[index] / 2) return index;
            top += heights[index] + gap;
        }
        return heights.Count;
    }

    public static int LocalSlot(int proposed, int count, int shared) =>
        Math.Clamp(proposed, shared, Math.Max(shared, count - 1));

    public static int GridSlot(double x, double y, IReadOnlyList<PinCell> cells)
    {
        var best = double.PositiveInfinity;
        var nearest = 0;
        for (var index = 0; index < cells.Count; index++)
        {
            var cell = cells[index];
            var dx = cell.X + cell.Width / 2 - x;
            var dy = cell.Y + cell.Height / 2 - y;
            var distance = dx * dx + dy * dy;
            if (distance >= best) continue;
            best = distance;
            nearest = index;
        }
        return nearest;
    }

    public static double Radius(PinCorner corner, double side) => side * (corner switch
    {
        PinCorner.Sharp => 2, PinCorner.Boxy => 5, PinCorner.Round => 13, _ => 9
    }) / 34;

    public static double Square(Preferences prefs, bool listed)
    {
        double side = prefs.ArcSidebar && !listed ? prefs.RoomyTabs ? 48 : 46 : prefs.RoomyTabs && prefs.RoomySquares ? 44 : 34;
        return listed ? Math.Round(side * .8) : side;
    }

    public static PinCell[] Cells(int count, double room, Preferences prefs, bool listed = false)
    {
        if (count < 1) return [];
        var arc = prefs.ArcSidebar && !listed;
        double gap = arc ? 7 : 4;
        var square = Square(prefs, listed);
        var wide = !listed && prefs.PinSize == PinSize.Large ? 2 : arc ? 1.35 : 1;
        var fits = (int)((room + gap) / (square * wide + gap));
        var columns = Math.Clamp(fits, 1, 4);
        var rows = (count + columns - 1) / columns;
        var widths = new double[rows];
        var counts = new int[rows];
        for (var i = 0; i < rows; i++)
        {
            var n = counts[i] = count / rows + (i < count % rows ? 1 : 0);
            var places = listed && rows > 1 ? columns : !listed && rows == 1 ? Math.Max(n, Math.Min(3, fits)) : n;
            widths[i] = Math.Max(20, (room - (places - 1) * gap) / places);
        }
        var height = Math.Min(square, widths.Min());
        var cells = new List<PinCell>(count);
        for (var row = 0; row < rows; row++)
            for (var column = 0; column < counts[row]; column++)
                cells.Add(new(column * (widths[row] + gap), row * (height + gap), widths[row], height));
        return cells.ToArray();
    }
}

public sealed partial class Browser
{
    public IReadOnlyList<Tab> PinUnit(Tab tab)
    {
        var ids = Space.Splits.Find(split => split.Contains(tab.Id));
        if (ids is null) return [tab];
        var tabs = ids.Select(id => Space.Tabs.Find(item => item.Id == id)).OfType<Tab>().ToList();
        return tabs.Count == ids.Count && tabs.All(item => item.Pinned) ? tabs : [tab];
    }

    public bool DropTab(Tab tab, DropZone zone, int slot, Guid? folder = null)
    {
        if (zone == DropZone.None || !Space.Tabs.Contains(tab) || tab.SharedPinUrl is not null) return false;
        var pin = zone != DropZone.Loose;
        var groupMove = folder.HasValue || tab.GroupId.HasValue;
        var split = Space.Splits.Find(ids => ids.Contains(tab.Id));
        if (folder != null && (pin && split != null || Space.Groups.Exists(group => group.Id == folder && group.IsLive))) return false;
        bool CanPin(Tab item) => !item.Private && item.SharedPinUrl is null && !Address.IsInternal(item.Url) &&
            (!folder.HasValue || SplitOf(item) == null);
        var unit = pin || groupMove ? SplitMembers(tab) : PinUnit(tab).ToArray();
        if (pin && !unit.All(CanPin)) return false;

        var before = groupMove ? MoveScene.Capture(Space) : null;
        var moving = groupMove ? TabsForMove(tab, item => pin ? CanPin(item) : !item.IsPin)
            .SelectMany(SplitMembers).Concat(unit).ToHashSet() : unit.ToHashSet();
        if (pin && !moving.All(CanPin) || moving.Any(item => item.SharedPinUrl != null)) return false;
        var candidates = Space.Tabs.Where(item => !unit.Contains(item) && item.SharedPinUrl is null && (zone switch
        {
            DropZone.Squares => item.Pinned && (!prefs.ShowsPinRows || !item.PinnedAsRow),
            DropZone.Listed => item.Pinned && item.PinnedAsRow && item.GroupId == folder,
            _ => !item.Pinned && item.GroupId == folder
        })).Where(item => !item.Pinned || PinUnit(item)[0] == item).ToArray();
        var next = candidates.Skip(Math.Max(0, slot)).FirstOrDefault(item => !moving.Contains(item));
        var end = candidates.LastOrDefault(item => !moving.Contains(item));
        var ordered = groupMove ? Space.Tabs.Where(moving.Contains).ToArray() : unit;
        var previous = ordered.Select(item => item.GroupId).ToArray();
        Space.Tabs.RemoveAll(moving.Contains);
        var index = next != null ? Space.Tabs.IndexOf(next) :
            end != null ? Space.Tabs.IndexOf(PinUnit(end)[^1]) + 1 :
            pin ? Space.Tabs.FindLastIndex(item => item.IsPin) + 1 : Space.Tabs.Count;
        foreach (var item in ordered) item.SetPin(pin, zone == DropZone.Listed, folder);
        Space.Tabs.InsertRange(index, ordered);
        if (before != null)
        {
            RemoveEmptyGroups(previous);
            RememberTabMove(before);
        }
        return true;
    }
}
