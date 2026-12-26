using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Tab
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string? Title { get; set; }
    [JsonIgnore] public bool Private { get; set; }
    [JsonIgnore] public string Draft { get; set; } = "";
    [JsonIgnore] public BlockedPopups Popups { get; } = new();
    [JsonIgnore] public Guid? OpenedFrom { get; set; }
    public bool PinnedAsRow { get; set; }
    public string? PinHome { get; set; }
    public string? PinLetter { get; set; }
    public string? PinTitle { get; set; }
    [JsonIgnore] public bool IsPin => Pinned || SharedPinUrl is not null;
    [JsonIgnore] public bool PutDown { get; set; }
    [JsonIgnore] public string? PutAwayAt { get; set; }
    [JsonIgnore] public bool Waiting { get; set; } = true;
    public bool Awake { get; set; }
    [JsonIgnore] public double? Zoom { get; set; }
    // Older Windows sessions stored the current zoom on the tab. Consume it
    // before navigation and leave the runtime read-out out of future saves.
    [JsonPropertyName("Zoom"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public double? LegacyZoom { get; set; }
    public double ScrollX { get; set; }
    public double ScrollY { get; set; }
    public DateTimeOffset LastUsed { get; set; } = DateTimeOffset.UtcNow;
    public bool Looked { get; set; }
    public event Action? SoundChanged;
    public bool Muted
    {
        get => muted;
        set { if (muted != value) { muted = value; SoundChanged?.Invoke(); } }
    }
    [JsonIgnore] public bool PlayingAudio
    {
        get => playingAudio;
        set { if (playingAudio != value) { playingAudio = value; SoundChanged?.Invoke(); } }
    }
    [JsonIgnore] public bool ShowsSpeaker => PlayingAudio || Muted;
    private bool muted;
    private bool playingAudio;
    [JsonIgnore] public string Label => TidyTitles.Label(this);

    public void SetPin(bool pinned, bool row = false, Guid? group = null)
    {
        PinTitle = pinned ? PinTitle ?? Title : null;
        if (!pinned)
        {
            PinLetter = null;
            PutDown = false;
        }
        PinHome = pinned ? PinHome ?? SharedPinUrl ?? Url : null;
        SharedPinUrl = null;
        Pinned = pinned;
        PinnedAsRow = pinned && row;
        GroupId = group;
    }
}

public sealed class TabGroup
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid? ParentId { get; set; }
    public string Name { get; set; } = "Group";
    public bool Collapsed { get; set; }
    public bool PinFolder { get; set; }
    public int? FolderColour { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? FeedUrl { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull), JsonConverter(typeof(FeedItemsConverter))]
    public List<FeedItem>? Items { get; set; }
    [JsonIgnore] public bool IsLive => PinFolder && FeedUrl != null;
    [JsonIgnore] public bool Fetching { get; set; }
    [JsonIgnore] public bool FeedFailed { get; set; }
}

public sealed partial class Workspace
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Name { get; set; } = "Personal";
    public string Color { get; set; } = "";
    public string? Icon { get; set; }
    [JsonConverter(typeof(StoredGradientConverter)), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public SpaceGradient? Gradient { get; set; }
    [JsonConverter(typeof(SpaceStrengthConverter)), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)]
    public SpaceStrength Strength { get; set; }
    public string Profile { get; set; } = "Default";
    public List<string> LandHere { get; set; } = [];
    public List<Tab> Tabs { get; set; } = [];
    public List<TabGroup> Groups { get; set; } = [];
    public List<List<Guid>> Splits { get; set; } = [];
    public Guid? ActiveId { get; set; }

    [JsonIgnore] public Tab? Active => Tabs.Find(tab => tab.Id == ActiveId);
    [JsonIgnore] public IReadOnlyList<Guid> Panes =>
        ActiveId is Guid id ? Splits.Find(split => split.Contains(id)) ?? [id] : [];

    public Workspace Snapshot()
    {
        var visible = Tabs.Where(tab => !tab.Private && !Address.IsInternal(tab.Url)).ToList();
        var ids = visible.Select(tab => tab.Id).ToHashSet();
        return new Workspace
        {
            Id = Id, Name = Name, Profile = Profile, Color = Color, Icon = Icon, Gradient = Gradient, Strength = Strength,
            LandHere = LandHere, Tabs = visible, Groups = Groups,
            DefaultTwinSpace = DefaultTwinSpace, SeparateSignIns = SeparateSignIns,
            ActiveId = ActiveId is Guid selected && ids.Contains(selected) ? selected : visible.FirstOrDefault()?.Id,
            SplitWidths = SavedSplitWidths(ids),
            SplitShapes = SavedSplitShapes(ids),
            SplitFocus = SavedSplitFocus(ids),
            Splits = Splits.Select(split => split.Where(ids.Contains).ToList()).Where(split => split.Count > 1).ToList()
        };
    }

    public void Validate(bool resetPins = true)
    {
        Tabs = Tabs.Where(tab => Uri.TryCreate(tab.Url, UriKind.Absolute, out var uri) && Address.IsPage(uri))
            .DistinctBy(tab => tab.Id).ToList();
        foreach (var tab in Tabs.Where(tab => tab.IsPin))
        {
            if (tab.Pinned) tab.PinHome ??= tab.Url;
            if (resetPins && Uri.TryCreate(tab.SharedPinUrl ?? tab.PinHome, UriKind.Absolute, out var home) && Address.IsWebContent(home))
            {
                if (PinIconHome.Away(tab)) tab.Title = tab.PinTitle;
                tab.Url = home.AbsoluteUri;
            }
        }
        if (Active is null)
            ActiveId = Tabs.FirstOrDefault()?.Id;
        var ids = Tabs.Select(tab => tab.Id).ToHashSet();
        var assigned = new HashSet<Guid>();
        var splits = new List<List<Guid>>();
        foreach (var split in Splits)
        {
            var members = split.Where(id => ids.Contains(id) && !assigned.Contains(id)).Distinct().Take(4).ToList();
            if (members.Count < 2)
                continue;
            assigned.UnionWith(members);
            splits.Add(members);
        }
        Splits = splits;
        SplitWidths = SavedSplitWidths(ids);
        SplitShapes = SavedSplitShapes(ids);
        SplitFocus = SavedSplitFocus(ids);
        PinTree.Normalize(this);
    }

    internal bool KeepAtStartup(Tab tab) => !tab.Private && !Address.IsInternal(tab.Url) &&
        (tab.IsPin || tab.Name != null || tab.GroupId is Guid id && Groups.Any(group => group.Id == id));

    internal bool StartFresh(NewTabPlacement placement)
    {
        Tabs = Tabs.Where(KeepAtStartup).ToList();
        var tabs = Tabs.Select(tab => tab.Id).ToHashSet();
        Splits = Splits.Where(split => split.Count >= 2 && split.All(tabs.Contains)).ToList();
        SplitWidths = SavedSplitWidths(tabs);
        SplitShapes = SavedSplitShapes(tabs);
        SplitFocus = SavedSplitFocus(tabs);
        var retained = Tabs.Where(tab => tab.GroupId != null).Select(tab => tab.GroupId!.Value).ToHashSet();
        foreach (var group in Groups.Where(group => group.IsLive)) retained.Add(group.Id);
        // Keep the entire folder path for a nested pin, including an otherwise empty parent.
        var pending = new Queue<Guid>(retained);
        while (pending.TryDequeue(out var id))
            if (Groups.Find(group => group.Id == id)?.ParentId is Guid parent && retained.Add(parent))
                pending.Enqueue(parent);
        Groups.RemoveAll(group => !retained.Contains(group.Id));
        var hasKeptPages = Tabs.Count != 0 || Groups.Count != 0;
        var blank = new Tab();
        if (placement == NewTabPlacement.Top) Tabs.Insert(0, blank);
        else Tabs.Add(blank);
        ActiveId = blank.Id;
        return hasKeptPages;
    }
}

public sealed partial class WindowSession
{
    [JsonIgnore] public bool FreshOnReopen { get; set; }
    [JsonIgnore] public bool PrivateWindow { get; set; }
    [JsonIgnore] public bool MovingTab { get; set; }
    public List<Workspace> Spaces { get; set; } = [];
    public Guid? SpaceId { get; set; }
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public Dictionary<string, Guid>? SharedPinOwners { get; set; }
    public double Width { get; set; } = 1180;
    public double Height { get; set; } = 790;
    public bool Maximized { get; set; }

    public static IEnumerable<WindowSession> AtLaunch(IEnumerable<WindowSession> saved, Preferences prefs)
    {
        if (!prefs.RestoreSession) yield break;
        var candidates = new List<(WindowSession Session, bool Keep)>();
        var groups = new HashSet<Guid>();
        foreach (var source in saved.Where(window => !window.PrivateWindow))
        {
            if (!prefs.StartsFresh) { yield return source; continue; }
            // Windows owns each window's spaces separately, including its local pins.
            var window = source.Snapshot();
            var keep = candidates.Count == 0;
            foreach (var space in window.Spaces)
                keep |= space.StartFresh(prefs.NewTabPosition);
            candidates.Add((window, keep));
            if (keep && prefs.ProfilesInOneWindow && window.MergeId is Guid mergeId) groups.Add(mergeId);
        }
        foreach (var (window, keep) in candidates)
            if (keep || window.MergeId is Guid group && groups.Contains(group)) yield return window;
    }

    public WindowSession Snapshot() => new()
    {
        Spaces = Spaces.Select(space => space.Snapshot()).ToList(),
        MergeId = MergeId, Tucked = Tucked, Left = Left, Top = Top, Pinless = Pinless,
        MergedWindows = MergedWindows.Where(item => !item.PrivateWindow).Select(item => item.Snapshot()).ToList(),
        SharedPinOwners = SharedPinOwners is { Count: > 0 } owners ? new(owners) : null,
        SpaceId = SpaceId, Width = Width, Height = Height, Maximized = Maximized
    };
}

public static class SpaceButtons
{
    public static int Slots(bool shown, int spaces, bool plus = true) => shown && spaces > 0 ? spaces + (plus ? 1 : 0) : 0;

    public static Range Around(int at, int count, int room)
    {
        if (count <= room) return 0..count;
        var start = Math.Clamp(at - (room - 1) / 2, 0, count - room);
        return start..(start + room);
    }

    public static int Target(int from, double travel, IReadOnlyList<double> sizes)
    {
        if (from < 0 || from >= sizes.Count) return from;
        var centre = sizes.Take(from).Sum() + 2 * from + sizes[from] / 2 + travel;
        double start = 0;
        var target = 0;
        for (var index = 0; index < sizes.Count; index++)
        {
            if (index != from && centre > start + sizes[index] / 2) target++;
            start += sizes[index] + 2;
        }
        return target;
    }

    public static double[] Sizes(IEnumerable<Workspace> spaces, Guid current, bool dots,
        IReadOnlyDictionary<Guid, double> widths) => spaces.Select(space =>
            widths.GetValueOrDefault(space.Id, dots && space.Id != current ? 14.0 : 26.0)).ToArray();
}

public sealed partial class Browser(WindowSession session, Preferences prefs)
{
    public WindowSession Session { get; } = session;
    public Workspace Space => Session.Spaces.First(space => space.Id == Session.SpaceId);
    public Tab? Active => Space.Active;

    public void Restore(bool resetPins = true)
    {
        if (Session.Spaces.Count == 0)
            Session.Spaces.Add(new Workspace());
        if (!Session.Spaces.Exists(space => space.Id == Session.SpaceId))
            Session.SpaceId = Session.Spaces[0].Id;
        foreach (var space in Session.Spaces)
            space.Validate(resetPins && prefs.PinsGoHome);
        if (Session.FreshOnReopen)
        {
            Session.FreshOnReopen = false;
            StartFreshAgain();
        }
        if (Active is null)
            Open();
        LeaveHiddenPin();
        VisitActiveRow();
    }

    public void StartFreshAgain()
    {
        var space = Space;
        var loose = space.Tabs.Where(tab => !space.KeepAtStartup(tab)).ToList();
        var discarded = loose.Select(tab => tab.Id).ToHashSet();
        var broken = space.Splits.Where(split => split.Any(discarded.Contains)).ToArray();
        CloseTogether(() =>
        {
            foreach (var tab in loose) CloseOne(tab);
        }, TabCloseAction.Clear, undo: false);
        space.Splits.RemoveAll(split => broken.Contains(split));
        var retained = space.Tabs.Select(tab => tab.Id).ToHashSet();
        space.SplitWidths = space.SavedSplitWidths(retained);
        space.SplitFocus = space.SavedSplitFocus(retained);
        if (Active?.Url != Address.Blank) Open();
    }

    public Tab Open(string url = Address.Blank, bool isPrivate = false, bool select = true)
    {
        ForgetCloseUndo();
        var active = Active;
        var tab = new Tab { Url = url, Private = isPrivate || Session.PrivateWindow };
        var tabs = Space.Tabs;
        if (prefs.NewTabPosition == NewTabPlacement.Top)
            tabs.Insert(0, tab);
        else if (prefs.NewTabPosition == NewTabPlacement.End || active is null)
            tabs.Add(tab);
        else
            tabs.Insert(tabs.IndexOf(active) + 1, tab);
        if (select)
            Select(tab);
        else Switcher.OpenedBehind(tab.Id);
        return tab;
    }

    public Tab LaunchTab(string url = Address.Blank, bool isPrivate = false)
    {
        ForgetCloseUndo();
        var tabs = Space.Tabs;
        var active = Active;
        isPrivate |= prefs.NewTabsPrivate || Session.PrivateWindow;
        if (isPrivate && prefs.NewTabsPrivate && active is { Private: false, IsPin: false, GroupId: null,
            Url: Address.Blank, Draft.Length: 0 } && !Space.Splits.Any(pair => pair.Contains(active.Id)))
        {
            CloseOne(active, remember: false);
            active = Active;
        }
        bool Reusable(Tab tab) => tab.Private == isPrivate && !tab.IsPin && tab.GroupId == null &&
            tab.Url == Address.Blank && tab.Draft.Length == 0 && !Space.Splits.Any(pair => pair.Contains(tab.Id));
        Tab? reuse = null;
        if (url == Address.Blank && !prefs.NewTabEveryTime)
        {
            if (active != null && Reusable(active)) return active;
            reuse = tabs.FindLast(tab => Reusable(tab));
            if (reuse != null) tabs.Remove(reuse);
        }
        var opened = reuse ?? new Tab { Private = isPrivate, Url = url };
        var slot = prefs.NewTabPosition switch
        {
            NewTabPlacement.Top => tabs.FindLastIndex(item => item.IsPin || item.GroupId != null) + 1,
            NewTabPlacement.BesideCurrent when prefs.NewTabAfterCurrent && active != null &&
                (active.GroupId == null || active.IsPin) => AfterPage(active),
            _ => tabs.Count
        };
        tabs.Insert(slot, opened);
        Select(opened);
        return opened;
    }

    private int AfterPage(Tab page)
    {
        var tabs = Space.Tabs;
        if (page.IsPin) return tabs.FindLastIndex(item => item.IsPin) + 1;
        var split = Space.Splits.Find(pair => pair.Contains(page.Id));
        return split is null ? tabs.IndexOf(page) + 1 : tabs.FindLastIndex(item => split.Contains(item.Id)) + 1;
    }

    public Tab OpenLink(Tab source, Uri address, bool controlClick, bool foreground)
    {
        var tabs = Space.Tabs;
        if (!tabs.Contains(source)) throw new ArgumentException("The source belongs to a different space.", nameof(source));
        ForgetCloseUndo();
        var split = Space.Splits.Find(pair => pair.Contains(source.Id));
        var members = split is null ? [source] : tabs.Where(item => split.Contains(item.Id)).ToArray();
        if (controlClick && prefs.GroupControlLinks && members.All(item => !item.Private && !item.IsPin && item.GroupId == null))
        {
            var host = Uri.TryCreate(source.Url, UriKind.Absolute, out var from) ? from.IdnHost : "";
            var group = new TabGroup { Name = host.Length == 0 ? source.Label : host, FolderColour = 1 + Space.Groups.Count % 5 };
            Space.Groups.Add(group);
            foreach (var member in members) member.GroupId = group.Id;
        }
        var opened = new Tab { Url = address.AbsoluteUri, Private = source.Private, OpenedFrom = source.Id, LinkOpener = source.Id,
            GroupId = source.IsPin || source.Private ? null : source.GroupId };
        var index = tabs.Count;
        if (opened.GroupId != null) index = tabs.FindLastIndex(item => item.GroupId == opened.GroupId) + 1;
        else if (prefs.NewTabPosition == NewTabPlacement.Top) index = tabs.FindLastIndex(item => item.IsPin || item.GroupId != null) + 1;
        else if (prefs.NewTabPosition == NewTabPlacement.BesideCurrent && (!foreground || controlClick || prefs.FrontLinksBeside))
        {
            index = AfterPage(source);
            while (index < tabs.Count && tabs[index].OpenedFrom == source.Id) index++;
        }
        tabs.Insert(index, opened);
        if (foreground) Select(opened);
        else Switcher.OpenedBehind(opened.Id);
        return opened;
    }

    public void Select(Tab tab, bool keepFolded = false)
    {
        if (!Space.Tabs.Contains(tab))
            throw new ArgumentException("The tab belongs to a different space.", nameof(tab));
        Selection.Clear();
        if (tab != Active && tab.OpenedFrom != Active?.Id && Active?.OpenedFrom != tab.Id)
            foreach (var item in Space.Tabs) item.OpenedFrom = null;
        if (tab != Active)
        {
            ForgetCloseUndo();
            RememberLeaving(Active);
            if (Space.ActiveId is { } leaving) Space.RememberSplitFocus(leaving);
        }
        Space.ActiveId = tab.Id;
        Space.RememberSplitFocus(tab.Id);
        VisitActiveRow();
        foreach (var member in PinUnit(tab)) member.PutDown = false;
        tab.LastUsed = DateTimeOffset.UtcNow;
        tab.Looked = true;
        if (keepFolded) return;
        var seen = new HashSet<Guid>();
        for (var id = tab.GroupId; id is Guid groupId && seen.Add(groupId) &&
             Space.Groups.Find(candidate => candidate.Id == groupId) is { } group; id = group.ParentId)
            group.Collapsed = false;
    }

    public IReadOnlyList<Tab> Close(Tab tab)
    {
        var group = tab.GroupId;
        var tabs = prefs.CloseGroupedTabs && group is not null
            ? Space.Tabs.Where(candidate => candidate.GroupId == group).ToArray() : [tab];
        CloseTogether(() =>
        {
            foreach (var item in tabs.Reverse()) CloseOne(item);
        });
        if (Active is null && prefs.KeepWindowOpen && !Session.PrivateWindow)
            Open();
        return tabs;
    }

    public void CloseOne(Tab tab, bool remember = true, bool goingBack = false)
    {
        var space = Space;
        var index = space.Tabs.IndexOf(tab);
        if (index < 0)
            return;
        ForgetCloseUndo();
        ForgetSplitUndo();
        var front = tab == Active;
        var back = front ? PreviousForClose(tab) : null;
        var itsOwnWindow = space.Tabs.All(item => item == tab || Hides(item));
        var onlyPins = space.Tabs.All(item => item == tab || item.IsPin);
        var openPin = onlyPins && (tab.Url == Address.Blank || prefs.CloseToPreviousTab && back?.IsPin == true)
            ? back is { IsPin: true } ? back : DrawnTabs.FirstOrDefault(item =>
                item != tab && item.IsPin && IsAwakeTab(item))
            : null;
        var onlyRestingPins = onlyPins && !DrawnTabs.Any(item => item != tab && IsAwakeTab(item));
        var lastBlankCloses = tab.Url == Address.Blank && (itsOwnWindow || onlyRestingPins);
        if (remember && KeepsBlankOnClose(tab))
        {
            tab.Draft = "";
            return;
        }
        var leaveBlank = front && remember && !Session.PrivateWindow && tab.Url != Address.Blank &&
            !ClosesWindowWithPage(tab) && (itsOwnWindow || OnlyKeptBeside(tab) ||
                onlyPins && openPin == null && prefs.NewTabAfterLast);
        var action = remember && !tab.Private && tab.Url != Address.Blank
            ? RememberClosed(space, tab, index) : (Guid?)null;
        var split = space.Splits.Find(candidate => candidate.Contains(tab.Id));
        var splitIndex = split?.IndexOf(tab.Id) ?? -1;
        var splitPartner = split is { Count: > 1 } && splitIndex >= 0
            ? split[splitIndex + 1 < split.Count ? splitIndex + 1 : splitIndex - 1] : (Guid?)null;
        RemoveSplitMember(tab);
        space.Tabs.RemoveAt(index);
        Switcher.Forget(tab.Id);
        Selection.Remove(tab.Id);
        if (tab.GroupId is Guid group && !space.Tabs.Any(item => item.GroupId == group))
            space.Groups.RemoveAll(item => item.Id == group && !item.PinFolder);
        if (front)
        {
            var partner = splitPartner is Guid sibling ? space.Tabs.Find(item => item.Id == sibling) : null;
            Tab? neighbour = space.Tabs.ElementAtOrDefault(Math.Min(index, space.Tabs.Count - 1));
            if (neighbour != null && Hides(neighbour)) neighbour = DrawnTabs.LastOrDefault();
            var next = partner ?? openPin ?? (goingBack || prefs.CloseToPreviousTab || Address.IsInternal(tab.Url) ||
                back?.Id == tab.LinkOpener ? back : null) ?? neighbour;
            if (partner == null && leaveBlank)
            {
                next = new Tab();
                space.Tabs.Insert(index, next);
            }
            if (next != null && !(remember && (lastBlankCloses || Session.PrivateWindow && itsOwnWindow))) Select(next);
            else
            {
                space.ActiveId = null;
                VisitActiveRow();
            }
        }
        if (batch == null) lastClose = action;
    }

    // A stored split may contain non-adjacent tabs, including shared pins.
    // User gestures use PairTabs to also move the tabs into a contiguous row.
    public bool Split(Tab anchor, Tab other)
    {
        if (anchor == other || anchor.Private != other.Private ||
            Address.IsInternal(anchor.Url) || Address.IsInternal(other.Url) ||
            !Space.Tabs.Contains(anchor) || !Space.Tabs.Contains(other))
            return false;
        var left = Space.Splits.Find(split => split.Contains(anchor.Id));
        var right = Space.Splits.Find(split => split.Contains(other.Id));
        if (left is not null && left == right || (left?.Count ?? 1) + (right?.Count ?? 1) > 4)
            return false;
        var before = SplitScene.Capture(Space);
        var merged = (left ?? [anchor.Id]).Concat(right ?? [other.Id]).ToList();
        if (left is not null) Space.Splits.Remove(left);
        if (right is not null) Space.Splits.Remove(right);
        Space.Splits.Add(merged);
        Space.RebalanceSplit(merged);
        Select(other);
        RememberSplitEdit(before);
        return true;
    }

    public void Separate()
    {
        if (Active is { } tab) SeparateSplit(tab);
    }

    public void SwitchSpace(Workspace space)
    {
        Selection.Clear();
        if (!Session.Spaces.Contains(space))
            throw new ArgumentException("The space belongs to another window.", nameof(space));
        if (space.Id != Session.SpaceId)
        {
            ForgetCloseUndo();
            ForgetSplitUndo();
            RefreshSharedPinReuse();
            if (ReusesSharedPins && !space.SeparateSignIns)
            {
                var leaving = Session.Spaces.Find(row => row.Id == Session.SpaceId);
                ExchangeSharedPins(space, SharedPinOwner(space), leaving);
                RememberSharedPinOwner(space);
            }
        }
        Session.SpaceId = space.Id;
        if (space.Active is null) Open();
        LeaveHiddenPin();
    }

    public Workspace? AdjacentSpace(int step)
    {
        var index = Session.Spaces.IndexOf(Space) + step;
        var count = Session.Spaces.Count;
        if (prefs.WrapSpaces && count > 1) index = (index % count + count) % count;
        return Session.Spaces.ElementAtOrDefault(index);
    }

    private bool? reusedSharedPins;
    private bool ReusesSharedPins => prefs.UsesSpaces && prefs.PinsSameTab && !Session.PrivateWindow;
    public Func<Workspace, Tab, bool>? SharedPinUsesStore { get; set; }
    public event Action<Tab>? SharedPinDisplaced;

    public void RefreshSharedPinReuse()
    {
        var reuse = ReusesSharedPins;
        if (reuse == reusedSharedPins) return;
        if (!reuse || reusedSharedPins.HasValue) Session.SharedPinOwners = null;
        reusedSharedPins = reuse;
        if (!reuse || Session.Spaces.Find(row => row.Id == Session.SpaceId) is not { SeparateSignIns: false } current)
            return;
        ExchangeSharedPins(current, SharedPinOwner(current), leaving: null);
        RememberSharedPinOwner(current);
    }

    private Workspace? SharedPinOwner(Workspace destination) =>
        Session.SharedPinOwners?.TryGetValue(destination.Profile, out var id) == true
            ? Session.Spaces.Find(owner => owner.Id == id && owner.SharesStore(destination)) : null;

    private void RememberSharedPinOwner(Workspace space) =>
        (Session.SharedPinOwners ??= [])[space.Profile] = space.Id;

    public void HandOffSharedPinsBeforeRemoving(Workspace source)
    {
        if (!ReusesSharedPins || SharedPinOwner(source) != source) return;
        Session.SharedPinOwners?.Remove(source.Profile);
        if (Session.Spaces.Find(row => row != source && row.SharesStore(source)) is not { } survivor) return;
        ExchangeSharedPins(survivor, source, leaving: null);
        RememberSharedPinOwner(survivor);
    }

    private static Tab? SharedPinIn(Workspace space, string home) =>
        space.Tabs.Find(tab => IsSharedPin(tab) && tab.SharedPinUrl == home);

    private static bool IsSharedPin(Tab tab) => !tab.Private && tab.SharedPinUrl is not null;
    private static bool HasRunningPinPage(Tab tab) => !tab.Waiting && !tab.PutDown && !tab.Suspended;

    private (Workspace Space, Tab Tab)? ReusableSharedPin(Workspace destination, string home, Tab? local,
        Workspace? owner, Workspace? leaving)
    {
        if (destination == owner || local is not null && SharedPinUsesStore?.Invoke(destination, local) == false)
            return null;
        var localRunning = local is not null && HasRunningPinPage(local);
        if (owner != null && SourcePin(owner) is { } owned && (HasRunningPinPage(owned) || !localRunning))
            return (owner, owned);
        if (leaving != null && leaving != owner && SourcePin(leaving) is { } outgoing && HasRunningPinPage(outgoing))
            return (leaving, outgoing);
        if (localRunning) return null;

        (Workspace Space, Tab Tab)? latest = null;
        foreach (var space in Session.Spaces)
        {
            if (space == owner || space == leaving || SourcePin(space) is not { } parked ||
                !HasRunningPinPage(parked) || latest is { } previous && previous.Tab.LastLook >= parked.LastLook) continue;
            latest = (space, parked);
        }
        return latest;

        Tab? SourcePin(Workspace space) => space != destination && space.SharesStore(destination) &&
            SharedPinIn(space, home) is { } tab && SharedPinUsesStore?.Invoke(space, tab) != false ? tab : null;
    }

    // The WebView follows its tab. Selection and split geometry belong to the
    // row's slot and follow the replacement ID in each space.
    private void ExchangeSharedPins(Workspace destination, Workspace? owner, Workspace? leaving)
    {
        if (destination == owner) return;
        var homes = Session.Spaces.Where(space => space.SharesStore(destination)).SelectMany(space => space.Tabs)
            .Where(IsSharedPin).Select(tab => tab.SharedPinUrl!).Distinct(StringComparer.Ordinal).ToArray();
        foreach (var home in homes)
        {
            var local = SharedPinIn(destination, home);
            if (ReusableSharedPin(destination, home, local, owner, leaving) is not { } incoming) continue;
            var (source, live) = incoming;
            var replacement = local ?? new Tab { Url = home, Title = live.Title, SharedPinUrl = home, LastUsed = DateTimeOffset.MinValue };
            Replace(source, live, replacement);
            if (local is null) destination.Tabs.Add(live);
            else
            {
                Replace(destination, local, live);
                if (HasRunningPinPage(local))
                {
                    local.Waiting = true;
                    SharedPinDisplaced?.Invoke(local);
                }
            }
        }

        static void Replace(Workspace space, Tab from, Tab to)
        {
            space.Tabs[space.Tabs.IndexOf(from)] = to;
            if (space.ActiveId == from.Id) space.ActiveId = to.Id;
            foreach (var split in space.Splits)
            {
                var index = split.IndexOf(from.Id);
                if (index < 0) continue;
                var shape = space.ShapeFor(split);
                space.ForgetSplitShape(split);
                space.SplitWidths.Remove(from.Id);
                space.ReplaceSplitFocus(from.Id, to.Id);
                split[index] = to.Id;
                space.SetSplitShape(shape with { Tabs = split.ToArray() });
            }
        }
    }

    public Workspace NewSpace(string name, bool separateProfile, bool separateSignIns = false)
    {
        var space = new Workspace { Name = name, Profile = Space.Profile, SeparateSignIns = separateSignIns };
        if (separateProfile)
            space.Profile = "Profile-" + space.Id.ToString("N");
        Session.Spaces.Add(space);
        SwitchSpace(space);
        return space;
    }
}
