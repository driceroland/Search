using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    private Twins sharedTabs = new();
    private bool twinsQueued;
    private bool syncingTwins;
    private bool twinMirroring;
    private bool twinLivePages;

    internal IEnumerable<BrowserWindow> TwinWindows => windows.Where(window => window.CanMirrorTabs);

    internal void QueueTwins()
    {
        if (twinsQueued || syncingTwins || IsExiting || !Prefs.MirrorsTabs) return;
        twinsQueued = true;
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Background, () =>
        {
            twinsQueued = false;
            FlushTwins();
        });
    }

    internal void RefreshTwins()
    {
        var changed = twinMirroring != Prefs.MirrorsTabs || twinLivePages != Prefs.MovesLivePages;
        if (twinMirroring != Prefs.MirrorsTabs)
        {
            twinMirroring = Prefs.MirrorsTabs;
            sharedTabs = new Twins();
            foreach (var window in windows) window.LeaveTwins();
        }
        twinLivePages = Prefs.MovesLivePages;
        if (changed) FlushTwins();
    }

    internal void FlushTwins()
    {
        if (syncingTwins || IsExiting || !Prefs.MirrorsTabs) return;
        twinMirroring = true;
        syncingTwins = true;
        try
        {
            var regular = TwinWindows.ToArray();
            foreach (var window in regular) window.IdentifyDefaultTwinSpace();
            var keys = regular.SelectMany(window => window.SpaceRows).Select(TwinKey).ToHashSet();
            sharedTabs.Retain(keys);
            // Read every window before applying the result so two changes made in
            // one dispatcher turn can both contribute to the shared row.
            foreach (var window in regular) window.PublishTwins(sharedTabs);
            foreach (var window in regular) window.FollowTwins(sharedTabs);
        }
        finally { syncingTwins = false; }
    }

    internal static Twins.Key TwinKey(Workspace space) => new(space.DefaultTwinSpace ? Guid.Empty : space.Id, space.Profile);

    internal WindowSession? NewTwinWindowSession(BrowserWindow? source = null)
    {
        if (!Prefs.MirrorsTabs) return null;
        var from = source ?? (front is { CanMirrorTabs: true } current ? current : TwinWindows.LastOrDefault());
        if (from == null) return null;
        FlushTwins();
        var spaces = from.SpaceRows.Select(space => new Workspace
        {
            Id = space.Id, Name = space.Name, Profile = space.Profile, Color = space.Color, Icon = space.Icon,
            Gradient = space.Gradient, Strength = space.Strength, LandHere = [.. space.LandHere],
            DefaultTwinSpace = space.DefaultTwinSpace, SeparateSignIns = space.SeparateSignIns,
            Tabs = space.Tabs.Where(tab => tab.Pinned && !tab.Private).Select(CopyTwinPin).ToList(),
            Groups = space.Groups.Where(group => group.PinFolder).Select(group => new TabGroup
            {
                Id = group.Id, ParentId = group.ParentId, Name = group.Name, PinFolder = true,
                FolderColour = group.FolderColour, FeedUrl = group.FeedUrl, Items = group.Items?.ToList()
            }).ToList()
        }).ToList();
        var active = spaces.Find(space => space.Id == from.TwinSpace.Id) ?? spaces[0];
        var blank = new Tab();
        active.Tabs.Add(blank);
        active.ActiveId = blank.Id;
        return new WindowSession { SpaceId = active.Id, Spaces = spaces };
    }

    private static Tab CopyTwinPin(Tab pin) => new()
    {
        LivePinId = pin.LivePinId ?? pin.Id, Url = pin.PinHome ?? pin.Url, Name = pin.Name,
        Title = pin.PinTitle ?? pin.Title, Pinned = true, PinnedAsRow = pin.PinnedAsRow,
        PinHome = pin.PinHome, PinTitle = pin.PinTitle, PinLetter = pin.PinLetter, GroupId = pin.GroupId,
        Muted = pin.Muted
    };
}

internal sealed partial class BrowserWindow
{
    private readonly Dictionary<Workspace, Twins.Row> twinObservations = [];

    internal bool CanMirrorTabs => !closed && !PrivateWindow && !Transient && !little;
    private bool MirrorsTabs => Prefs.MirrorsTabs && CanMirrorTabs;
    internal Workspace TwinSpace => browser.Space;

    internal void JoinTwins() => app.QueueTwins();

    internal void LeaveTwins() => twinObservations.Clear();

    internal void IdentifyDefaultTwinSpace()
    {
        // Older Windows sessions gave each window's initial Personal row its own ID.
        if (SpaceRows.Count == 1 && SpaceRows[0] is { Profile: "Default", Name: "Personal", Color: "",
                Icon: null, Gradient: null, LandHere.Count: 0 } initial)
            initial.DefaultTwinSpace = true;
    }

    internal void PublishTwins(Twins twins)
    {
        foreach (var space in twinObservations.Keys.Where(space => !SpaceRows.Contains(space)).ToArray())
            twinObservations.Remove(space);
        foreach (var space in SpaceRows)
        {
            var row = Twins.Read(space);
            twins.Publish(App.TwinKey(space), row, twinObservations.GetValueOrDefault(space));
            foreach (var tab in space.Tabs.Where(tab => !tab.CanHaveTwin)) tab.TwinId = null;
        }
    }

    internal void FollowTwins(Twins twins)
    {
        var redraw = false;
        foreach (var space in SpaceRows)
        {
            var changed = twins.Apply(App.TwinKey(space), space, (tab, twin) => FollowTwin(space, tab, twin),
                tab => !documents.TryGetValue(tab.Id, out var document) || !document.HasChanges,
                tab => RemoveTwin(tab, space == browser.Space));
            twinObservations[space] = Twins.Read(space);
            redraw |= changed && space == browser.Space;
        }
        if (redraw || TwinAwayNeedsRedraw()) Draw();
    }

    private bool FollowTwin(Workspace space, Tab tab, Twins.Page twin)
    {
        var awake = web.ContainsKey(tab.Id) || documents.ContainsKey(tab.Id);
        if (tab.Url == twin.Url)
        {
            if (awake || string.IsNullOrEmpty(twin.Title) || tab.Title == twin.Title) return false;
            tab.Title = twin.Title;
            return true;
        }
        if (awake && (space == browser.Space && space.Panes.Contains(tab.Id) || BusyTab(space, tab) != null)) return false;
        if (awake) ReleasePage(tab);
        tab.Url = twin.Url;
        tab.Title = twin.Title;
        tab.ScrollX = tab.ScrollY = 0;
        tab.Waiting = true;
        return true;
    }

    private void RemoveTwin(Tab tab, bool current)
    {
        if (current && browser.Space.Panes.Contains(tab.Id))
        {
            CancelPageCapture();
            DismissOverlay();
            ReleaseFind();
        }
        browser.ForgetTwinSelection(tab);
        twinAwayImages.Remove(tab.Id);
        twinAwayShown.Remove(tab.Id);
        ReleasePage(tab);
    }
}
