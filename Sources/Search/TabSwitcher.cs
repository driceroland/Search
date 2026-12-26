namespace Search.Core;

/// <summary>Per-window switcher state. The order stays fixed while Ctrl is held.</summary>
public sealed partial class TabSwitcher
{
    public const int Columns = 5;
    public const double MoonScale = .62;
    private readonly List<Guid> recent = [];
    private readonly List<Guid> used = [];
    private Guid? current;

    public void Visit(Guid? id)
    {
        if (id == current) return;
        if (current is Guid previous) Left(previous);
        current = id;
    }

    public void Left(Guid id)
    {
        recent.Remove(id);
        recent.Insert(0, id);
        OpenedBehind(id);
    }

    public void OpenedBehind(Guid id)
    {
        used.Remove(id);
        used.Insert(0, id);
    }

    public void Forget(Guid id)
    {
        recent.Remove(id);
        used.Remove(id);
        if (current == id) current = null;
    }

    public Guid[] Ordered(IEnumerable<Guid> candidates, Guid? active, bool behindFirst)
    {
        var row = candidates.ToArray();
        var valid = row.ToHashSet();
        var first = active.HasValue ? new[] { active.Value } : Array.Empty<Guid>();
        var back = behindFirst ? [] : recent.Where(id => id != active && valid.Contains(id)).Take(1).ToArray();
        return first.Concat(back).Concat(used).Concat(row).Where(valid.Contains).Distinct().Take(Limit).ToArray();
    }

    public static int Move(int index, int count, int step)
    {
        if (count < 1) return -1;
        if (step == Columns) return index + Columns < count ? index + Columns :
            index < Columns && count > Columns ? count - 1 : index;
        if (step == -Columns) return index >= Columns ? index - Columns : index;
        return (index + step + count) % count;
    }

    public static int MoonColumns(int count) => (count + 2) / 3;

    public static int MoonsPerColumn(int count) => count == 0 ? 0 : (count + MoonColumns(count) - 1) / MoonColumns(count);

    public static int MoveMoon(int index, int count, int direction)
    {
        var perColumn = MoonsPerColumn(count);
        var next = index + direction;
        return next >= 0 && next < count && next / perColumn == index / perColumn ? next : index;
    }

    public static double MoonSize(double? screens) => screens is > 0 and < double.PositiveInfinity
        ? .6 + .4 * Math.Clamp(Math.Log2(screens.Value) / 4, 0, 1) : .8;
}

public sealed partial class Browser
{
    internal TabSwitcher Switcher { get; } = new();

    public IReadOnlyList<Tab> SwitcherTabs(Func<Tab, bool>? asleep = null)
    {
        if (Active == null) return [];
        var current = Space.Panes[0];
        var hidden = Space.Splits.SelectMany(split => split.Skip(1)).ToHashSet();
        var row = DrawnTabs.Where(tab => tab.Private == Active.Private && !hidden.Contains(tab.Id) &&
            (tab.Id == current || !((prefs.SwitcherLeavesOutPins || HidesPins) && tab.IsPin) &&
            (!tab.IsPin && tab.GroupId == null || !tab.PutDown && !tab.Waiting && asleep?.Invoke(tab) != true)))
            .ToDictionary(tab => tab.Id);
        return Switcher.Ordered(row.Keys, current, prefs.SwitcherBehindFirst).Select(id => row[id]).ToArray();
    }
}
