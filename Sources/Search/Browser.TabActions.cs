using System.Text.Json.Serialization;

namespace Search.Core;

public enum TabCloseAction { Single, Above, Below, Others, Selected, Clear, Group }
public sealed record ClosedPages(Guid Id, string Title, int Count, DateTimeOffset At, string Profile);

public sealed partial class Preferences
{
    [JsonPropertyName("tabs.newAfterLast")]
    public bool NewTabAfterLast { get; set; } = true;

    [JsonPropertyName("tabs.undoReopens")]
    public bool UndoReopensTab { get; set; } = true;

    [JsonPropertyName("tabs.keepWindow"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? ReleaseKeepWindow { get => null; set { if (value is bool keep) KeepWindowOpen = keep; } }

    [JsonPropertyName("tabs.closeGoesBack"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? ReleaseCloseGoesBack { get => null; set { if (value is bool back) CloseToPreviousTab = back; } }
}

public sealed partial class Browser
{
    public Tab[] ReloadTargets(bool fromOrigin = false, Tab? front = null)
    {
        if (!fromOrigin && Selection.Count > 0)
        {
            var picked = SelectionOrder().Where(tab => Selection.Contains(tab.Id)).ToArray();
            if (picked.Length > 0) return picked;
        }
        return (front ?? Active) is { } tab ? [tab] : [];
    }

    public bool KeepsEmptyTab => prefs.KeepWindowOpen || prefs.UsesSpaces && Session.Spaces.Count > 1;

    public bool ClosesWindowWithPage(Tab tab) => prefs.CloseWindowWithPage && !prefs.KeepWindowOpen &&
        !Session.PrivateWindow && Space.Tabs.Contains(tab) && Space.Tabs.All(item => item == tab || Hides(item)) &&
        tab.Url != Address.Blank && !tab.IsPin;

    public bool KeepsBlankOnClose(Tab tab) => !Session.PrivateWindow && !tab.Private && tab == Active && tab.Url == Address.Blank &&
        !tab.IsPin && (OnlyKeptBeside(tab) || KeepsEmptyTab && !DrawnTabs.Any(item => item != tab &&
            (!item.IsPin || IsAwakeTab(item))));

    private bool OnlyKeptBeside(Tab tab) => !tab.IsPin && tab.GroupId == null &&
        Space.Tabs.Any(item => item != tab && !item.IsPin && item.GroupId != null) &&
        Space.Tabs.All(item => item == tab || item.IsPin || item.GroupId != null);

    private bool IsAwakeTab(Tab tab) => !tab.PutDown && !tab.Suspended &&
        (!tab.Waiting || Space.Panes.Contains(tab.Id) || tab.Url == Address.Blank ||
            !tab.IsPin && tab.GroupId == null && lastLeft.GetValueOrDefault(Space.Id)?.Contains(tab.Id) == true);

    private Tab? PreviousForClose(Tab tab) => PreviouslyLeft(tab, item =>
        !Hides(item) && (!item.IsPin || IsAwakeTab(item)));

    // Putting away a pin or group, and manually sleeping the foreground page,
    // use the same return path. Sleeping or unloaded tabs do not wake here.
    public Tab? TabToLeaveFor(Tab tab, bool sleeping = false)
    {
        var candidates = DrawnTabs.Where(item => item != tab && IsAwakeTab(item) &&
            (!sleeping || item.LinkOpener != tab.Id)).ToArray();
        if (prefs.CloseToPreviousTab && PreviouslyLeft(tab, candidates.Contains) is { } previous) return previous;
        var loose = candidates.Where(item => !item.IsPin).MaxBy(item => item.LastUsed);
        return loose ?? candidates.MaxBy(item => item.LastUsed);
    }

    public bool ShouldPutAway(Tab tab, bool force = false) => Space.Tabs.Contains(tab) &&
        tab.GroupId != null && !tab.IsPin && IsAwakeTab(tab) && tab.Url != Address.Blank && !Address.IsInternal(tab.Url) &&
        (force || !prefs.CloseGroupedTabs && tab.PutAwayAt != tab.Url);

    public void PutAwayGrouped(Tab tab)
    {
        if (!ShouldPutAway(tab, force: true)) return;
        ForgetCloseUndo();
        tab.PutAwayAt = tab.Url;
        tab.PutDown = true;
        tab.Waiting = true;
        Selection.Remove(tab.Id);
        RemoveSplitMember(tab);
        if (Active != tab) return;
        var next = TabToLeaveFor(tab);
        if (next != null) Select(next); else Open(isPrivate: tab.Private);
    }

    private sealed record ClosedTab(Tab Tab, int Index, Guid? Before, Guid? After);

    private sealed class ClosedSet(Workspace space, TabCloseAction kind, Guid? previous)
    {
        public Guid Id { get; } = Guid.NewGuid();
        public DateTimeOffset At { get; } = DateTimeOffset.UtcNow;
        public Workspace Space { get; } = space;
        public string Profile { get; } = space.Profile;
        public Guid? Previous { get; } = previous;
        public Guid? Replacement { get; set; }
        public List<ClosedTab> Entries { get; } = [];
        public List<SplitShape> Splits { get; } = [];
        public List<(TabGroup Group, int Index)> Groups { get; } = [];
        public ClosedPages Label()
        {
            var title = kind switch
            {
                TabCloseAction.Group => "Closed Group",
                TabCloseAction.Single when Entries.Count == 1 => Entries[0].Tab.Label,
                TabCloseAction.Clear => Entries.Count == 1 ? "Cleared Tab" : $"{Entries.Count} Cleared Tabs",
                _ => Entries.Count == 1 ? "Closed Tab" : $"{Entries.Count} Closed Tabs"
            };
            return new(Id, title, Entries.Count, At, Profile);
        }
    }

    private readonly List<ClosedSet> closed = [];
    private ClosedSet? batch;
    private Guid? lastClose;
    private (MoveScene Before, MoveScene After)? lastTabMove;

    public void ForgetCloseUndo()
    {
        lastClose = null;
        lastTabMove = null;
    }

    public Guid? LastCloseToUndo => prefs.UndoReopensTab && lastClose is Guid id &&
        closed.Any(action => action.Id == id && action.Space == Space && CanReopen(action)) ? id : null;

    private sealed record MoveScene(SplitScene Layout, (TabGroup Group, Guid? Parent)[] Folders)
    {
        internal static MoveScene Capture(Workspace space) => new(SplitScene.Capture(space),
            space.Groups.Select(group => (group, group.ParentId)).ToArray());

        internal bool Matches(Workspace space) => Layout.Active == space.Active && Layout.Matches(space) &&
            Folders.SequenceEqual(space.Groups.Select(group => (group, group.ParentId)));
    }

    private void RememberTabMove(MoveScene before)
    {
        if (before.Matches(Space)) return;
        ForgetCloseUndo();
        ForgetSplitUndo();
        lastTabMove = (before, MoveScene.Capture(Space));
        Selection.Clear();
    }

    public bool UndoTabMove()
    {
        if (!prefs.UndoReopensTab || lastTabMove is not { } move || !move.After.Matches(Space)) return false;
        ForgetCloseUndo();
        foreach (var state in move.Before.Layout.Row) state.Restore();
        Space.Tabs = move.Before.Layout.Row.Select(state => state.Tab).ToList();
        Space.Groups = move.Before.Layout.Groups.Select(state => state.Group).ToList();
        foreach (var (group, collapsed) in move.Before.Layout.Groups) group.Collapsed = collapsed;
        foreach (var (group, parent) in move.Before.Folders) group.ParentId = parent;
        Selection.Clear();
        return true;
    }

    private Tab[] TabsForMove(Tab tab, Func<Tab, bool> eligible) =>
        Space.Tabs.Where(item => (item == tab || Selection.Contains(tab.Id) && Selection.Contains(item.Id)) &&
            item.Private == tab.Private && eligible(item)).ToArray();

    private void RemoveEmptyGroups(IEnumerable<Guid?> previous)
    {
        foreach (var id in previous.OfType<Guid>().Distinct())
            if (!Space.Tabs.Exists(tab => tab.GroupId == id) && !Space.Groups.Exists(group => group.ParentId == id))
                Space.Groups.RemoveAll(group => group.Id == id && !group.PinFolder);
    }

    public bool GroupTabs(Tab tab, string name, bool pinned = false)
    {
        bool Eligible(Tab item) => !item.Private && item.SharedPinUrl == null && !Address.IsInternal(item.Url) &&
            (!pinned || SplitOf(item) == null);
        if (!Space.Tabs.Contains(tab) || !Eligible(tab)) return false;
        var tabs = TabsForMove(tab, Eligible).SelectMany(SplitMembers).Distinct().ToHashSet();
        var moving = Space.Tabs.Where(tabs.Contains).ToArray();
        if (moving.Any(item => !Eligible(item))) return false;
        var before = MoveScene.Capture(Space);
        var previous = moving.Select(item => item.GroupId).ToArray();
        if (name.Length == 0)
        {
            foreach (var item in moving) item.GroupId = null;
        }
        else
        {
            var group = Space.Groups.Find(item => item.PinFolder == pinned && !item.IsLive &&
                item.Name.Equals(name, StringComparison.OrdinalIgnoreCase));
            if (group == null) Space.Groups.Add(group = new TabGroup { Name = name, PinFolder = pinned });
            var entering = moving.Where(item => item.GroupId != group.Id).ToArray();
            if (entering.Length > 0)
            {
                Space.Tabs.RemoveAll(entering.Contains);
                var last = Space.Tabs.FindLastIndex(item => item.GroupId == group.Id);
                var index = last >= 0 ? last + 1 : pinned ? Space.Tabs.FindLastIndex(item => item.IsPin) + 1 : Space.Tabs.Count;
                Space.Tabs.InsertRange(index, entering);
            }
            foreach (var item in moving) item.SetPin(pinned, pinned, group.Id);
            if (pinned) prefs.PinFolders = prefs.ListPins = true;
        }
        RemoveEmptyGroups(previous);
        RememberTabMove(before);
        return true;
    }

    private bool CanReopen(ClosedSet action) => Session.Spaces.Contains(action.Space) &&
        action.Space.Profile == action.Profile && action.Entries.Count > 0;

    public IReadOnlyList<ClosedPages> RecentlyClosed => closed.Where(action =>
        CanReopen(action) && action.Profile == Space.Profile).Select(item => item.Label()).ToArray();

    public void ForgetClosedPages(string profile, DateTimeOffset cutoff) =>
        closed.RemoveAll(action => action.Profile == profile && action.At >= cutoff);

    private void Keep(ClosedSet action)
    {
        if (!CanReopen(action)) return;
        closed.RemoveAll(set => !CanReopen(set));
        closed.Insert(0, action);
        foreach (var old in closed.Where(set => set.Profile == action.Profile).Skip(12).ToArray())
            closed.Remove(old);
    }

    public void RememberLiftedTab(Workspace space, Tab tab)
    {
        if (Session.Spaces.Contains(space) && !tab.Private && !Address.IsInternal(tab.Url) && !space.Tabs.Contains(tab))
            RememberClosed(space, tab, space.Tabs.Count);
    }

    private Guid RememberClosed(Workspace space, Tab tab, int index)
    {
        var set = batch ?? new ClosedSet(space, TabCloseAction.Single, null);
        var split = space.Splits.Find(group => group.Contains(tab.Id));
        if (split != null && !set.Splits.Any(previous => previous.Tabs.Contains(tab.Id)))
            set.Splits.Add(space.ShapeFor(split));
        if (tab.GroupId is Guid id && space.Groups.FindIndex(group => group.Id == id && !group.PinFolder) is var position &&
            position >= 0 && !set.Groups.Any(pair => pair.Group.Id == id))
            set.Groups.Add((space.Groups[position], position));
        set.Entries.Add(new(tab, index, index > 0 ? space.Tabs[index - 1].Id : null,
            space.Tabs.ElementAtOrDefault(index + 1)?.Id));
        if (batch == null) Keep(set);
        return set.Id;
    }

    public void CloseTogether(Action close, TabCloseAction action = TabCloseAction.Single, bool undo = true)
    {
        if (batch != null) { close(); return; }
        batch = new(Space, action, action == TabCloseAction.Single ? null : Active?.Id);
        try { close(); }
        finally
        {
            Keep(batch);
            if (undo && batch.Entries.Count > 0) lastClose = batch.Id;
            batch = null;
        }
    }

    public Tab? Reopen(Guid? id = null)
    {
        var current = Space;
        var action = closed.FirstOrDefault(set => set.Profile == current.Profile && CanReopen(set) &&
            (!id.HasValue || set.Id == id));
        if (action == null) return null;
        ForgetCloseUndo();
        closed.Remove(action);
        var space = action.Space;
        var tabs = space.Tabs;
        if (action.Replacement is Guid replacement)
            tabs.RemoveAll(tab => tab.Id == replacement && tab.Url == Address.Blank &&
                tab.Draft.Length == 0 && tab.Name == null && !tab.IsPin && tab.GroupId == null &&
                !space.Splits.Any(split => split.Contains(replacement)));
        var groups = space.Groups;
        foreach (var (group, index) in action.Groups.OrderBy(pair => pair.Index))
            if (!groups.Exists(existing => existing.Id == group.Id))
                groups.Insert(Math.Min(index, groups.Count), group);
        Tab? pick = null;
        foreach (var entry in action.Entries.AsEnumerable().Reverse())
        {
            var tab = entry.Tab;
            if (tabs.Exists(existing => existing.Id == tab.Id)) continue;
            if (Address.IsInternal(tab.Url) && tabs.Find(existing => existing.Url == tab.Url && !existing.Private) is { } own)
            {
                pick ??= own;
                continue;
            }
            tab.TwinId = null;
            tab.Waiting = true;
            if (tab.GroupId is Guid group && !groups.Exists(item => item.Id == group)) tab.GroupId = null;
            var before = tabs.FindIndex(existing => existing.Id == entry.Before);
            var after = tabs.FindIndex(existing => existing.Id == entry.After);
            tabs.Insert(before >= 0 ? before + 1 : after >= 0 ? after : Math.Min(entry.Index, tabs.Count), tab);
            pick ??= tab;
        }
        foreach (var split in action.Splits)
        {
            var ids = split.Tabs.Where(id => tabs.Exists(tab => tab.Id == id)).ToList();
            var touching = space.Splits.Where(existing => existing.Any(ids.Contains)).ToArray();
            if (ids.Count < 2 || touching.Any(existing => existing.Except(ids).Any())) continue;
            foreach (var item in touching)
            {
                space.ForgetSplitShape(item);
                space.Splits.Remove(item);
            }
            space.Splits.Add(ids);
            space.SetSplitShape(split.Retain(ids.ToHashSet()));
        }
        if (pick == null) return null;
        Session.SpaceId = space.Id;
        Select(tabs.Find(item => item.Id == action.Previous) ?? pick, keepFolded: action.Previous.HasValue);
        return pick;
    }

    public Tab[] Closing(TabCloseAction kind, Tab? anchor = null)
    {
        var tabs = Space.Tabs;
        anchor ??= Active;
        if (anchor == null || !tabs.Contains(anchor)) return [];
        var split = Space.Splits.Find(row => row.Contains(anchor.Id)) ?? [anchor.Id];
        var loose = tabs.Where(item => !item.IsPin);
        switch (kind)
        {
            case TabCloseAction.Above:
                return tabs.TakeWhile(tab => !split.Contains(tab.Id)).Where(item => !item.IsPin).ToArray();
            case TabCloseAction.Below:
                return tabs.Skip(tabs.FindLastIndex(tab => split.Contains(tab.Id)) + 1).Where(item => !item.IsPin).ToArray();
            case TabCloseAction.Others:
                var kept = Selection.Contains(anchor.Id) ? Selection.ToHashSet() : [anchor.Id];
                foreach (var panes in Space.Splits.Where(row => row.Any(kept.Contains))) kept.UnionWith(panes);
                return loose.Where(item => !kept.Contains(item.Id)).ToArray();
            case TabCloseAction.Group:
                return anchor.GroupId == null ? [] : loose.Where(tab => tab.GroupId == anchor.GroupId).ToArray();
            case TabCloseAction.Selected:
                return loose.Where(tab => Selection.Contains(tab.Id)).ToArray();
            case TabCloseAction.Clear:
                var all = loose.Where(tab => tab.GroupId == null && !Address.IsInternal(tab.Url)).ToArray();
                var others = all.Where(tab => !Space.Panes.Contains(tab.Id) && !Selection.Contains(tab.Id)).ToArray();
                return prefs.ClearKeepsFront && others.Length != 0 ? others : all;
            default: return [anchor];
        }
    }

    public Tab[] CloseTabs(TabCloseAction kind, Tab? anchor = null, Func<Tab, bool>? approve = null)
    {
        var going = Closing(kind, anchor);
        var clearing = kind == TabCloseAction.Clear;
        var visible = Space.Panes.ToHashSet();
        if (clearing && going.Count(tab => visible.Contains(tab.Id)) == 1)
            going = going.Where(tab => tab.Url != Address.Blank || !visible.Contains(tab.Id)).ToArray();
        if (going.Length == 0 || approve != null && !going.All(approve)) return [];
        var ids = going.Select(tab => tab.Id).ToHashSet();
        CloseTogether(() =>
        {
            if (anchor != null && Active != null && ids.Contains(Active.Id) && !ids.Contains(anchor.Id))
                Select(anchor);
            if (clearing)
            {
                foreach (var tab in going.Reverse().Where(tab => !visible.Contains(tab.Id))) CloseOne(tab);
                if (going.Any(tab => visible.Contains(tab.Id)))
                {
                    var replacement = Open(isPrivate: Active?.Private == true);
                    if (batch != null) batch.Replacement = replacement.Id;
                    foreach (var tab in going.Reverse().Where(tab => visible.Contains(tab.Id))) CloseOne(tab);
                }
            }
            else
                foreach (var tab in going.Reverse()) CloseOne(tab);
            var groups = going.Select(tab => tab.GroupId).OfType<Guid>().ToHashSet();
            Space.Groups.RemoveAll(group => !group.PinFolder && groups.Contains(group.Id) &&
                !Space.Tabs.Exists(tab => tab.GroupId == group.Id));
            if (Selection.Count < 2) Selection.Clear();
            if (Active == null && !Session.PrivateWindow && (KeepsEmptyTab || kind == TabCloseAction.Clear))
            {
                var replacement = Open();
                if (batch != null) batch.Replacement = replacement.Id;
            }
        }, kind);
        return going;
    }

    public Tab[] TabsToShare(Tab tab) => Selection.Contains(tab.Id)
        ? SelectionOrder().Where(item => item.Private == tab.Private && Selection.Contains(item.Id)).ToArray()
        : [tab];

    public string[] AddressesToCopy(Tab? front, Tab? explicitTab = null)
    {
        static bool HasLink(Tab tab) => tab.Url != Address.Blank && !Address.IsInternal(tab.Url);
        if (explicitTab == null && prefs.CopySelectedAddresses && Selection.Count > 1)
        {
            var urls = TabKeyOrder().SelectMany(tab => tab.Pinned ? PinUnit(tab) : new[] { tab })
                .Where(tab => tab.Private == Active?.Private && Selection.Contains(tab.Id) && HasLink(tab))
                .Select(tab => tab.Url).ToArray();
            if (urls.Length > 1) return urls;
        }
        return (explicitTab ?? front) is { } tab && HasLink(tab) ? [tab.Url] : [];
    }
}
