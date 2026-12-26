using System.Runtime.InteropServices;
using System.Windows.Automation;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    // Each stack belongs to its opener, including private openers. Only the
    // foreground WebView is attached to the panel, and none are serialized.
    private readonly Dictionary<Guid, List<TabPage>> peekStacks = [];
    private readonly Grid peekLayer = new() { Visibility = Visibility.Collapsed };
    private TabPage? peekInField;
    private TabPage? displayedPeek;
    private TextBlock? peekTitle;
    private bool peekFill;
    private Guid? peekFrom;
    internal TabPage? FrontPeek => peek;
    internal IReadOnlyList<TabPage> PeeksFor(Tab tab) =>
        peekStacks.TryGetValue(tab.Id, out var pages) ? pages : Array.Empty<TabPage>();

    internal void PeekLink(TabPage source, Uri target)
    {
        if (source != peek && (source.Tab != Active || !browser.Space.Tabs.Contains(source.Tab))) return;
        if (target.Scheme is not ("http" or "https") || target.UserInfo.Length != 0) return;
        var page = new TabPage(this, app, new Tab { Url = target.AbsoluteUri, Private = source.Tab.Private },
            source.Profile, isPeek: true);
        PushPeek(source, page);
    }

    internal TabPage? OpenPeekPopup(TabPage source, Uri target, string profile)
    {
        if (source != peek) return null;
        var page = new TabPage(this, app, new Tab { Url = target.AbsoluteUri, Private = source.Tab.Private },
            source.Profile, isPeek: true, popup: true, inheritedProfile: profile);
        PushPeek(source, page);
        return page;
    }

    private void PushPeek(TabPage source, TabPage page)
    {
        var owner = source == peek ? peekFrom!.Value : source.Tab.Id;
        if (source != peek) CloseStack(owner);
        if (!peekStacks.TryGetValue(owner, out var pages)) peekStacks[owner] = pages = [];
        pages.Add(page);
        DismissOverlay();
        CloseDownloadsPopup();
        CloseExtensionPanel();
        if (libraryPanel != null)
        {
            libraryPanel = null;
            accessory.Children.Clear();
            accessory.Width = 0;
        }
        Front(owner, page);
        DrawChrome();
    }

    private void Front(Guid? owner, TabPage? page)
    {
        if (peek == page) return;
        CancelPageCapture();
        if (peekInField != null) DismissOverlay();
        if (findTerm != null) CloseFind();
        if (peek != null && !peek.IsDisposed)
        {
            peek.RememberPreview(overview: true);
            peek.HoldPeek(true);
        }
        DetachPeek();
        peekFill = false;
        peek = page;
        peekFrom = owner;
        if (page == null) return;
        page.HoldPeek(false);
        ShowPeekPanel(page);
    }

    private void DetachPeek()
    {
        if (displayedPeek?.View.Parent is Panel old) old.Children.Remove(displayedPeek.View);
        displayedPeek = null;
        peekTitle = null;
        peekLayer.Children.Clear();
        peekLayer.Visibility = Visibility.Collapsed;
    }

    private void FollowPeeks()
    {
        if (peekStacks.Count == 0) return;
        var active = Active?.Id;
        foreach (var id in peekStacks.Keys.ToArray())
        {
            if (!browser.Space.Tabs.Any(tab => tab.Id == id) ||
                !Prefs.KeepPeeksOpen && (id != peekFrom || !browser.Space.Panes.Contains(id))) CloseStack(id);
        }
        if (active is { } front && peekStacks.TryGetValue(front, out var pages)) Front(front, pages[^1]);
        else if (peekFrom is { } from && !browser.Space.Panes.Contains(from)) Front(null, null);
    }

    private void ForgetPeek(TabPage page)
    {
        privateSites.Remove(page.Tab.Id);
        page.Dispose();
    }

    private void CloseStack(Guid owner)
    {
        if (!peekStacks.Remove(owner, out var pages)) return;
        if (owner == peekFrom)
        {
            if (peekInField != null) DismissOverlay();
            if (findTerm != null && !closed) CloseFind();
            DetachPeek();
            peek = null;
            peekFrom = null;
            peekFill = false;
        }
        foreach (var page in pages) ForgetPeek(page);
    }

    private void ClosePeek()
    {
        if (peekFrom is { } owner) CloseStack(owner);
    }

    private void CloseAllPeeks()
    {
        foreach (var id in peekStacks.Keys.ToArray()) CloseStack(id);
    }

    private void RemovePeek(TabPage page, bool keep = false)
    {
        var stack = peekStacks.FirstOrDefault(entry => entry.Value.Contains(page));
        if (stack.Value == null) return;
        stack.Value.Remove(page);
        if (stack.Value.Count == 0) peekStacks.Remove(stack.Key);
        if (page == peek)
        {
            if (peekInField != null) DismissOverlay();
            if (findTerm != null) CloseFind();
            DetachPeek();
            peek = null;
            peekFrom = null;
            peekFill = false;
            if (stack.Value.Count > 0) Front(stack.Key, stack.Value[^1]);
        }
        if (!keep) ForgetPeek(page);
    }

    private void DismissPeek()
    {
        if (peek == null) return;
        RemovePeek(peek);
        DrawChrome();
        (peek ?? ActivePage)?.FocusPage();
    }

    private void KeepPeek(bool beside)
    {
        if (peek is not { } page || browser.Space.Tabs.Find(tab => tab.Id == peekFrom) is not { } from) return;
        RemovePeek(page, keep: true);
        var tab = page.Tab;
        tab.OpenedFrom = from.Id;
        if (!tab.Private && !from.IsPin) tab.GroupId = from.GroupId;
        var list = browser.Space.Tabs;
        var at = Prefs.NewTabPosition switch
        {
            NewTabPlacement.End => list.Count,
            NewTabPlacement.Top => list.FindLastIndex(item => item.IsPin || item.GroupId != null) + 1,
            _ => list.IndexOf(from) + 1
        };
        if (tab.GroupId != null) at = list.FindLastIndex(item => item.GroupId == tab.GroupId) + 1;
        list.Insert(at, tab);
        web[tab.Id] = page;
        page.PromotePeek();
        if (!beside || !browser.Split(from, tab)) browser.Select(tab);
        DismissOverlay();
        Draw();
        (peek ?? page).FocusPage();
        app.Dirty();
    }

    private void ShowPeekPanel(TabPage target)
    {
        if (displayedPeek == target) return;
        DetachPeek();
        displayedPeek = target;
        peekLayer.Visibility = Visibility.Visible;
        peekLayer.Background = new SolidColorBrush(Color.FromArgb(72, 0, 0, 0));
        peekLayer.RowDefinitions.Clear();
        peekLayer.ColumnDefinitions.Clear();
        foreach (var height in new[] { peekFill ? 0 : 7, peekFill ? 100 : 86, peekFill ? 0 : 7 })
            peekLayer.RowDefinitions.Add(new RowDefinition { Height = new GridLength(height, GridUnitType.Star) });
        foreach (var width in new[] { peekFill ? 0 : 9, peekFill ? 100 : 82, peekFill ? 0 : 9 })
            peekLayer.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(width, GridUnitType.Star) });
        var panel = SidePanel();
        var header = new DockPanel { Margin = new Thickness(5, 3, 5, 3) };
        void Tool(string glyph, string title, Action run, Dock edge = Dock.Right)
        {
            var control = Design.Button(Design.Icon(glyph), title, run);
            DockPanel.SetDock(control, edge);
            header.Children.Add(control);
        }
        Tool("\uE711", "Close peek", DismissPeek, Dock.Left);
        Tool("\uE8A7", "Open peek as tab", () => KeepPeek(false));
        Tool("\uE89F", "Open peek in Split View", () => KeepPeek(true));
        Tool(peekFill ? "\uE73F" : "\uE740", peekFill ? "Smaller peek" : "Fill page with peek", () =>
        {
            peekFill = !peekFill;
            DetachPeek();
            ShowPeekPanel(target);
        });
        if (Prefs.PeekOverview) Tool("\uE80A", "Show all peeks", ShowPeekOverview);
        peekTitle = Design.Text(Address.Display(target.Tab.Url), "Muted", 12);
        peekTitle.TextTrimming = TextTrimming.CharacterEllipsis;
        peekTitle.VerticalAlignment = VerticalAlignment.Center;
        var field = Design.Button(peekTitle, "Peek address", () => FocusAddress(true));
        header.Children.Add(field);
        DockPanel.SetDock(header, Dock.Top);
        panel.Children.Add(header);
        if (target.View.Parent is Panel old) old.Children.Remove(target.View);
        panel.Children.Add(target.View);
        var surface = new Border
        {
            CornerRadius = new CornerRadius(peekFill ? 0 : 13), BorderThickness = new Thickness(1),
            Child = panel, Padding = new Thickness(3)
        };
        Design.Use(surface, Border.BorderBrushProperty, "Hairline");
        Design.Use(surface, Border.BackgroundProperty, "Ground");
        Grid.SetRow(surface, 1);
        Grid.SetColumn(surface, 1);
        AutomationProperties.SetName(surface, "Peek");
        peekLayer.Children.Add(surface);
        target.FocusPage();
    }
}

internal sealed partial class TabPage
{
    private bool heldPeek;
    private bool mutedBeforeHold;

    internal void HoldPeek(bool hold)
    {
        if (disposed || !IsPeek || heldPeek == hold) return;
        heldPeek = hold;
        SetVisible(!hold);
        if (Core is not { } core) return;
        if (hold) mutedBeforeHold = core.IsMuted;
        ApplyPeekHold();
    }

    private void ApplyPeekHold()
    {
        if (Core is not { } core) return;
        var hold = heldPeek;
        try
        {
            core.IsMuted = hold || mutedBeforeHold;
            core.PostWebMessageAsJson(hold ? """{"type":"holdPeek","hold":true}""" : """{"type":"holdPeek","hold":false}""");
        }
        catch (Exception error) when (error is COMException or InvalidOperationException) { }
    }

    internal void PromotePeek()
    {
        IsPeek = false;
        Tab.SoundChanged += PlayerSoundChanged;
        if (Core is { } core)
        {
            core.FrameCreated += MediaFrameCreated;
            pinMode = null;
            UpdatePinMode();
            _ = UpdateDocumentScript();
        }
    }
}
