namespace Search.Core;

public static class PinIconHome
{
    public static bool Wandered(Tab tab) => tab.PinnedAsRow && Away(tab);
    public static bool Away(Tab tab) => tab.IsPin && (tab.SharedPinUrl ?? tab.PinHome) is { } home &&
        !home.TrimEnd('/').Equals(tab.Url.TrimEnd('/'), StringComparison.Ordinal);

    public static bool GoesHome(int clicks, bool live, bool opened, bool wandered) =>
        clicks == 2 && (opened ? wandered : live);

    public static bool LooksAsleep(bool asleep, bool pinned, bool restored, bool dimWaitingPins) =>
        asleep && (!pinned || !restored || dimWaitingPins);

    public static bool ShowsClose(bool pinned, bool asleep, bool deletes) => !pinned || !asleep || deletes;
}

public sealed partial class Browser
{
    public HashSet<Guid> Selection { get; } = [];

    private Guid? selectionAnchor;

    private List<Tab> SelectionOrder()
    {
        // A pinned split has one tile, but every member is a selectable page.
        var order = new List<Tab>();
        var seen = new HashSet<Guid>();
        foreach (var row in TabKeyOrder())
        {
            if (seen.Contains(row.Id)) continue;
            if (Space.Splits.Find(split => split.Contains(row.Id)) is not { } members)
            {
                order.Add(row);
                seen.Add(row.Id);
                continue;
            }
            foreach (var id in members)
                if (seen.Add(id) && Space.Tabs.Find(item => item.Id == id) is { } tab && !Hides(tab))
                    order.Add(tab);
        }
        return order;
    }

    public void ExtendSelection(Tab tab, bool range, bool additive = false)
    {
        if (Active is not { } active || tab.Private != active.Private || !Space.Tabs.Contains(tab)) return;
        var order = SelectionOrder();
        var last = order.IndexOf(tab);
        if (last < 0) return;
        if (range)
        {
            var anchor = Selection.Count == 0 ? active.Id : selectionAnchor ?? active.Id;
            var first = order.FindIndex(item => item.Id == anchor);
            if (first < 0) first = last;
            selectionAnchor = order[first].Id;
            if (!additive) Selection.Clear();
            foreach (var item in order.Skip(Math.Min(first, last)).Take(Math.Abs(last - first) + 1))
                if (item.Private == active.Private) Selection.Add(item.Id);
        }
        else
        {
            if (Selection.Count == 0 && order.Contains(active)) Selection.Add(active.Id);
            if (!Selection.Add(tab.Id)) Selection.Remove(tab.Id);
            selectionAnchor = tab.Id;
        }
        if (Selection.Count == 1 && Selection.Contains(active.Id)) Selection.Clear();
    }

    public bool CanClose(Tab tab, Func<Tab, bool>? suspended = null) =>
        !tab.IsPin || PinUnit(tab).Any(member => (prefs.PinsGoHome || prefs.PinsPeek) && PinIconHome.Away(member) ||
            !member.PutDown && (Space.Panes.Contains(member.Id) || !member.Waiting && suspended?.Invoke(member) != true));

    public void PutDownPin(Tab tab)
    {
        if (!tab.IsPin || !Space.Tabs.Contains(tab)) return;
        var unit = PinUnit(tab);
        foreach (var member in unit)
        {
            if (prefs.PinsGoHome || prefs.PinsPeek)
            {
                member.Url = member.SharedPinUrl ?? member.PinHome ?? member.Url;
                member.Title = member.PinTitle ?? member.Title;
                member.ScrollX = member.ScrollY = 0;
            }
            member.PutDown = true;
            member.Waiting = false;
            Selection.Remove(member.Id);
        }
        if (Active is { } active && unit.Contains(active))
        {
            var next = Space.Tabs.Where(candidate => !candidate.IsPin || !candidate.PutDown && !candidate.Waiting)
                .MaxBy(candidate => candidate.LastUsed);
            if (next is null) Open();
            else Select(next);
        }
    }

    public void DeletePin(Tab tab)
    {
        if (!tab.Pinned || !Space.Tabs.Contains(tab)) return;
        foreach (var member in PinUnit(tab).Reverse())
        {
            member.SetPin(false);
            CloseOne(member);
        }
        if (Active is null) Open();
    }

    public Tab? ControlClickPin(Tab tab)
    {
        if (!tab.IsPin || tab.Private || !Space.Tabs.Contains(tab)) return null;
        var home = tab.SharedPinUrl ?? tab.PinHome ?? tab.Url;
        if (!PinIconHome.Away(tab)) return Open(home, select: false);
        var active = tab == Active;
        var replacement = LeavePinAtHome(tab, home);
        if (active) Select(replacement);
        return replacement;
    }

    private Tab LeavePinAtHome(Tab tab, string home)
    {
        var replacement = new Tab
        {
            Url = home, Name = tab.Name, Title = tab.PinTitle, PinTitle = tab.PinTitle, PinLetter = tab.PinLetter,
            PinHome = tab.PinHome, SharedPinUrl = tab.SharedPinUrl, Pinned = tab.Pinned,
            PinnedAsRow = tab.PinnedAsRow, GroupId = tab.GroupId
        };
        Space.Tabs[Space.Tabs.IndexOf(tab)] = replacement;
        tab.SetPin(false);
        tab.Name = null;
        Space.Tabs.Insert(Space.Tabs.FindLastIndex(item => item.IsPin) + 1, tab);
        return replacement;
    }

    private readonly Dictionary<Guid, List<Guid>> lastLeft = [];

    private void RememberLeaving(Tab? tab)
    {
        if (tab is null) return;
        if (!lastLeft.TryGetValue(Space.Id, out var history)) lastLeft[Space.Id] = history = [];
        history.Remove(tab.Id);
        history.Insert(0, tab.Id);
        if (history.Count > 512) history.RemoveAt(history.Count - 1);
    }

    public Tab? PreviousForNumber(Tab tab)
    {
        if (!tab.IsPin || tab != Active || prefs.TabNumberStays || !lastLeft.TryGetValue(Space.Id, out var history))
            return null;
        return history.Where(id => id != tab.Id).Select(id => Space.Tabs.Find(candidate => candidate.Id == id))
            .FirstOrDefault(candidate => candidate is { PutDown: false });
    }

    public IReadOnlyList<Tab> TabKeyOrder()
    {
        var rows = DrawnTabs.Where(item => !item.Pinned || PinUnit(item)[0] == item).ToArray();
        var pins = rows.Where(item => item.IsPin);
        if (!prefs.ShowsPinRows) return pins.Concat(rows.Where(item => !item.IsPin)).ToArray();
        var listed = pins.Where(item => item.PinnedAsRow);
        if (prefs.PinFolders) listed = PinTree.Ordered(Space, listed);
        return pins.Where(item => !item.PinnedAsRow).Concat(listed).Concat(rows.Where(item => !item.IsPin)).ToArray();
    }

    public Tab? StepTab(int step)
    {
        var tabs = TabKeyOrder();
        var index = Active is { } current ? Array.IndexOf(tabs.ToArray(), PinUnit(current)[0]) : -1;
        if (index < 0) return null;
        for (var n = 1; n < tabs.Count; n++)
        {
            var next = tabs[(index + Math.Sign(step) * n + tabs.Count) % tabs.Count];
            if (prefs.CountsForTabKeys(next)) return next;
        }
        return null;
    }
}
