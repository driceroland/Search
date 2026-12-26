using System.Runtime.InteropServices;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private readonly Dictionary<Guid, ImageSource> twinAwayImages = [];
    private readonly HashSet<Guid> twinAwayShown = [];

    private bool MovesTwinPages => MirrorsTabs && Prefs.MovesLivePages;

    private static bool SamePage(Tab ours, Tab theirs)
    {
        if (ours == theirs || ours.Private || theirs.Private || ours.IsPin != theirs.IsPin) return false;
        if (!ours.IsPin) return ours.CanHaveTwin && theirs.CanHaveTwin && ours.TwinId is Guid id && id == theirs.TwinId;
        if (ours.SharedPinUrl is { } home) return home == theirs.SharedPinUrl;
        return ours.Pinned && theirs.Pinned && (ours.LivePinId ?? ours.Id) == (theirs.LivePinId ?? theirs.Id);
    }

    private bool CanRehostTwin(Tab tab) => MirrorsTabs && !tab.Private && !browser.Hides(tab) &&
        browser.Space.Tabs.Contains(tab) && !browser.Space.Splits.Any(split => split.Contains(tab.Id)) &&
        !Address.IsInternal(tab.Url) && tab.Url != Address.Blank && !documents.ContainsKey(tab.Id);

    private IEnumerable<(BrowserWindow Window, Tab Tab)> LiveTwinPeers(Tab tab)
    {
        if (!CanRehostTwin(tab)) yield break;
        var key = App.TwinKey(browser.Space);
        foreach (var other in app.TwinWindows)
        {
            if (other == this || App.TwinKey(other.browser.Space) != key) continue;
            foreach (var peer in other.browser.Space.Tabs)
                if (SamePage(tab, peer) && other.CanRehostTwin(peer)) yield return (other, peer);
        }
    }

    private (BrowserWindow Window, TabPage Page)? FindLiveTwin(Tab tab)
    {
        if (!MovesTwinPages || web.ContainsKey(tab.Id)) return null;
        foreach (var (window, peer) in LiveTwinPeers(tab))
            if (window.web.TryGetValue(peer.Id, out var page) && page.CanMoveTwin &&
                page.Profile == App.ProfileName(browser.Space.Profile)) return (window, page);
        return null;
    }

    internal bool TakeLiveTwin(Tab tab)
    {
        if (FindLiveTwin(tab) is not { } found)
        {
            CatchUpTwin(tab);
            return false;
        }
        found.Window.PassLiveTwin(found.Page, this, tab, picking: true);
        return true;
    }

    // A window can land on a shared tab during restore or after a close. Leave
    // the controller where it is until this window explicitly picks the page.
    private bool TryShowAwayTwin(Tab tab, Border host)
    {
        if (FindLiveTwin(tab) == null)
        {
            twinAwayShown.Remove(tab.Id);
            twinAwayImages.Remove(tab.Id);
            return false;
        }
        var panel = new Grid();
        Design.Use(panel, Panel.BackgroundProperty, "Ground");
        if (twinAwayImages.GetValueOrDefault(tab.Id) is { } image)
            panel.Children.Add(new Image { Source = image, Opacity = .24, Stretch = Stretch.UniformToFill });
        var center = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        var label = Design.Text("This page is in another window.");
        label.Margin = new Thickness(0, 0, 0, 10);
        center.Children.Add(label);
        center.Children.Add(Design.Button("Bring here", "Bring the page to this window", () =>
        {
            if (closed || !browser.Space.Panes.Contains(tab.Id)) return;
            Select(tab);
            if (!HasLivePage(tab) && FindLiveTwin(tab) == null) Draw();
        }));
        panel.Children.Add(center);
        host.Child = panel;
        twinAwayShown.Add(tab.Id);
        return true;
    }

    private bool TwinAwayNeedsRedraw() => browser.Space.Tabs.Any(tab => browser.Space.Panes.Contains(tab.Id) &&
        twinAwayShown.Contains(tab.Id) && FindLiveTwin(tab) == null);

    // Scroll is portable to a separate controller. In live-page mode the
    // controller itself carries its history, script state and document.
    private void CatchUpTwin(Tab tab)
    {
        if (!MirrorsTabs || !tab.CanHaveTwin || tab.TwinId == null || web.ContainsKey(tab.Id)) return;
        var source = LiveTwinPeers(tab).Select(peer => peer.Tab)
            .Where(peer => peer.Url == tab.Url && peer.LastUsed > tab.LastUsed).MaxBy(peer => peer.LastUsed);
        if (source == null) return;
        tab.ScrollX = source.ScrollX;
        tab.ScrollY = source.ScrollY;
    }

    private void HandOffLiveTwins()
    {
        if (!MovesTwinPages || app.IsExiting) return;
        foreach (var tab in browser.Space.Tabs.ToArray())
        {
            if (!web.TryGetValue(tab.Id, out var page) || !page.CanMoveTwin) continue;
            foreach (var (window, peer) in LiveTwinPeers(tab))
            {
                if (window.web.ContainsKey(peer.Id)) continue;
                PassLiveTwin(page, window, peer, picking: false);
                window.Draw();
                break;
            }
        }
    }

    private void PassLiveTwin(TabPage page, BrowserWindow destination, Tab next, bool picking)
    {
        var previous = page.Tab;
        CancelPageCapture();
        if (browser.Space.Panes.Contains(previous.Id))
        {
            ReleaseFind();
            page.RememberPreview(overview: true);
            if (page.PreviewImage is { } preview) twinAwayImages[previous.Id] = preview;
        }
        web.Remove(previous.Id);
        if (page.View.Parent is Border host) host.Child = null;
        destination.web.Add(next.Id, page);
        page.RebindTwin(destination, next);
        if (peekStacks.Remove(previous.Id, out var stack))
        {
            if (peekFrom == previous.Id) Front(null, null);
            foreach (var peekPage in stack) peekPage.TransferTo(destination);
            destination.CloseStack(next.Id);
            destination.peekStacks.Add(next.Id, stack);
            if (picking || destination.Active == next) destination.Front(next.Id, stack[^1]);
        }
        destination.twinAwayImages.Remove(next.Id);
        destination.twinAwayShown.Remove(next.Id);
        if (picking) Draw();
    }

    private BrowserWindow? OpenTwinInNewWindow(Tab tab, System.Drawing.Point? drop, bool show)
    {
        if (!MirrorsTabs || !tab.CanHaveTwin || !browser.Space.Tabs.Contains(tab)) return null;
        var session = app.NewTwinWindowSession(this)!;
        session.Pinless = Prefs.TabsOutPinless;
        var window = app.OpenWindow(session, show: false);
        app.FlushTwins();
        if (window.TwinSpace.Tabs.Find(candidate => candidate.TwinId == tab.TwinId && candidate.TwinId != null) is { } twin)
            window.Select(twin, focus: false);
        if (show)
        {
            if (drop is { } location)
            {
                window.WindowStartupLocation = WindowStartupLocation.Manual;
                window.SourceInitialized += (_, _) => window.PlaceAtDrop(location);
            }
            window.Show();
            window.Activate();
        }
        app.Dirty();
        return window;
    }
}

internal sealed partial class TabPage
{
    internal bool CanMoveTwin
    {
        get
        {
            if (disposed || popup || IsPeek || Loading || PermissionPending || WebInspectorOpen || protectingDevTools ||
                InPicture || owner.IsFloating(this) || owner.PageFillsScreen(this)) return false;
            try { return Core is { IsSuspended: false }; }
            catch (Exception error) when (error is InvalidOperationException or COMException) { return false; }
        }
    }

    internal void RebindTwin(BrowserWindow destination, Tab next)
    {
        var old = Tab;
        ReleasePointer();
        CancelPicker();
        old.SoundChanged -= PlayerSoundChanged;
        old.PlayingAudio = false;
        owner.Players.Forget(old.Id);
        owner.RefreshPlayers();
        noisy = false;
        old.Popups.Close();
        old.Waiting = true;

        next.Url = old.Url;
        next.Title = old.Title;
        next.ScrollX = old.ScrollX;
        next.ScrollY = old.ScrollY;
        next.Waiting = next.PutDown = false;
        next.Awake = old.Awake;
        Tab = next;
        TransferTo(destination);
        next.SoundChanged += PlayerSoundChanged;
        if (Core is { } core)
        {
            try
            {
                core.IsMuted = next.Muted;
                next.PlayingAudio = core.IsDocumentPlayingAudio;
            }
            catch (Exception error) when (error is InvalidOperationException or COMException) { }
        }
    }
}
