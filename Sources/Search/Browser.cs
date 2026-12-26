using System.ComponentModel;
using System.Windows.Controls.Primitives;
using System.Windows.Shell;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class BrowserWindow : Window
{
    private readonly App app;
    private readonly Browser browser;
    private readonly Grid root = new();
    private readonly Grid startingPages = new() { Visibility = Visibility.Hidden, IsHitTestVisible = false };
    private readonly Grid chrome = new();
    private readonly DockPanel sidebar = new() { LastChildFill = true };
    private readonly Grid scene = new();
    private readonly DockPanel page = new();
    private readonly Grid stage = new();
    private readonly Grid stageSurface = new();
    private readonly ProgressBar loadingLine = new();
    private readonly Grid accessory = new();
    private readonly Border stageCard = new();
    private readonly Grid overlay = new();
    private readonly Grid downloadEdge = new()
    {
        HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Bottom,
        Margin = new Thickness(0, 0, 13, 12)
    };
    private readonly TextBlock status = Design.Text("");
    private readonly Dictionary<Guid, TabPage> web = [];
    private readonly Dictionary<Guid, LocalMarkdownView> documents = [];
    private readonly Dictionary<Guid, SitePreferences> privateSites = [];
    private readonly DispatcherTimer sleepTimer = new() { Interval = TimeSpan.FromMinutes(1) };
    private readonly DispatcherTimer statusTimer = new() { Interval = TimeSpan.FromSeconds(4) };
    private readonly List<Border> paneBorders = [];
    private WpfSettings? settings;
    private TabPage? peek;
    private bool closed;
    private bool fullScreen;
    private bool little;
    private bool forceClose;
    private WindowState previousWindowState;
    private WindowStyle previousWindowStyle;
    private bool hiddenRevealed;
    private TextBox? address;
    private bool addressFloating;
    private CheckBox? matchCase;
    private string? findTerm;

    internal Preferences Prefs => app.Prefs;
    internal bool PrivateWindow => browser.Session.PrivateWindow;
    internal Library Library => app.Library(browser.Space.Profile);
    internal Tab? Active => browser.Active;
    internal string? PreviousPageUrl => browser.Space.Tabs
        .Where(tab => !tab.Private && Address.IsBookmark(tab.Url)).OrderByDescending(tab => tab.LastUsed)
        .FirstOrDefault()?.Url;
    internal bool IsClosed => closed;
    internal bool AllowExit => forceClose || app.IsExiting;

    internal BrowserWindow(App app, WindowSession session)
    {
        this.app = app;
        browser = new Browser(session, Prefs);
        browser.Restore(resetPins: !session.MovingTab);
        Title = "Search";
        Icon = IconSource.Window();
        Width = Math.Clamp(session.Width, 520, Math.Max(520, SystemParameters.WorkArea.Width));
        Height = Math.Clamp(session.Height, 380, Math.Max(380, SystemParameters.WorkArea.Height));
        MinWidth = 480;
        MinHeight = 340;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        if (session.Maximized) WindowState = WindowState.Maximized;
        WindowChrome.SetWindowChrome(this, new WindowChrome
        {
            CaptionHeight = 0, ResizeBorderThickness = new Thickness(6),
            GlassFrameThickness = new Thickness(0), UseAeroCaptionButtons = false, CornerRadius = new CornerRadius(10)
        });
        FontFamily = new FontFamily("Segoe UI");
        Content = root;
        Design.Use(root, Panel.BackgroundProperty, "Frame");
        Design.Use(this, BackgroundProperty, "Frame");
        Design.Use(this, ForegroundProperty, "Ink");
        root.Children.Add(startingPages);
        root.Children.Add(chrome);
        root.Children.Add(downloadEdge);
        root.Children.Add(overlay);
        overlay.Visibility = Visibility.Collapsed;
        root.Children.Add(status);
        status.HorizontalAlignment = HorizontalAlignment.Left;
        status.VerticalAlignment = VerticalAlignment.Bottom;
        status.Margin = new Thickness(15, 5, 15, 13);
        status.Padding = new Thickness(8, 4, 8, 4);
        status.IsHitTestVisible = false;
        status.Visibility = Visibility.Collapsed;
        Design.Use(status, TextBlock.BackgroundProperty, "Ground");
        statusTimer.Tick += (_, _) => { statusTimer.Stop(); status.Visibility = Visibility.Collapsed; };
        downloadPulse.Tick += (_, _) => UpdateDownloadDoor();
        app.Fetches.Changed += DownloadsChanged;
        Deactivated += (_, _) => { ActivePage?.ReleasePointer(); CloseDownloadsPopup(); HideHoverCards(); };
        PreviewMouseDown += (_, args) => { if (!OnTileControl(args.OriginalSource)) HideHoverCards(); };
        LocationChanged += (_, _) => HideHoverCards();
        stageSurface.Children.Add(stage);
        loadingLine.Height = 2;
        loadingLine.VerticalAlignment = VerticalAlignment.Top;
        loadingLine.IsIndeterminate = true;
        loadingLine.IsHitTestVisible = false;
        loadingLine.BorderThickness = new Thickness(0);
        Design.Use(loadingLine, Control.ForegroundProperty, "Muted");
        stageSurface.Children.Add(loadingLine);
        PreviewMouseMove += (_, args) => TrackFoldPointer(args.GetPosition(this));
        MouseLeave += (_, args) =>
        {
            TrackFoldPointer(args.GetPosition(this));
            lastFoldPoint = null;
        };
        Deactivated += (_, _) => lastFoldPoint = null;
        sidebar.MouseLeave += async (_, _) =>
        {
            if (!hiddenRevealed) return;
            await Task.Delay(180);
            if (!closed && hiddenRevealed && !sidebar.IsMouseOver && !chrome.IsMouseCaptured &&
                overlay.Visibility != Visibility.Visible && folderPopup is null)
            {
                hiddenRevealed = false;
                DrawChrome();
            }
        };
        sleepTimer.Tick += async (_, _) => await SleepOldTabs();
        Loaded += (_, _) =>
        {
            Draw();
            sleepTimer.Start();
            if (!Transient) StartFeedRefresh();
            if (!app.IsTest && !WebsitePopup && Active?.Url == Address.Blank &&
                browser.Space.Tabs.Count == 1 && !app.HasLaunchTarget)
                _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
                {
                    if (Active?.Url == Address.Blank && IsActive) FocusAddress(true);
                });
        };
        StateChanged += (_, _) => { if (!closed) { DrawChrome(); app.Dirty(); } };
        SizeChanged += (_, _) => app.Dirty();
        PreviewKeyDown += (_, args) =>
        {
            HideHoverCards();
            if (args.IsRepeat && args.Key is not (Key.Tab or Key.F3)) return;
            var key = args.Key == Key.System ? args.SystemKey : args.Key;
            if (RunShortcut(key, Keyboard.Modifiers)) args.Handled = true;
        };
        PreviewKeyUp += (_, args) =>
        {
            if (args.Key is Key.LeftCtrl or Key.RightCtrl && cyclingRecent &&
                !Keyboard.Modifiers.HasFlag(ModifierKeys.Control))
                AcceptSwitcher();
        };
        Closing += OnClosing;
        Closed += OnClosed;
        SystemEvents.UserPreferenceChanged += OnSystemPreferenceChanged;
        Design.Apply(this, Prefs.Look);
    }

    private void OnSystemPreferenceChanged(object sender, UserPreferenceChangedEventArgs args)
        => Dispatcher.BeginInvoke(() => { if (!closed && Prefs.Look == Look.System) RefreshPreferences(); });

    internal WindowSession Capture()
    {
        var session = browser.Session.Snapshot();
        var bounds = RestoreBounds;
        if (bounds.Width > 0) session.Width = bounds.Width;
        if (bounds.Height > 0) session.Height = bounds.Height;
        session.Maximized = WindowState == WindowState.Maximized && !fullScreen;
        return session;
    }

    private void OnClosing(object? sender, CancelEventArgs args)
    {
        ActivePage?.CancelPermission();
        peek?.CancelPermission();
        if (!PrivateWindow && !Transient && !AllowExit && Prefs.CloseButton == WindowAction.MinimizeToTray)
        {
            args.Cancel = true;
            Hide();
            return;
        }
        if (!app.IsExiting && !ConfirmDocuments())
        {
            forceClose = false;
            args.Cancel = true;
        }
    }

    private void OnClosed(object? sender, EventArgs args)
    {
        closed = true;
        CloseExtensionPanel();
        CloseExtensionPopup();
        HideHoverCards();
        addressLookup?.Cancel();
        SystemEvents.UserPreferenceChanged -= OnSystemPreferenceChanged;
        sleepTimer.Stop();
        feedTimer.Stop();
        feedRequests.Cancel();
        feedRequests.Dispose();
        statusTimer.Stop();
        downloadPulse.Stop();
        app.Fetches.Changed -= DownloadsChanged;
        CloseDownloadsPopup();
        peek?.Dispose();
        foreach (var document in documents.Values) document.Dispose();
        documents.Clear();
        foreach (var controller in settingsProfiles.Values)
            if (controller.IsCompletedSuccessfully) controller.Result.Close();
        foreach (var target in web.Values) target.Dispose();
        web.Clear();
        app.CloseWindow(this);
    }

    internal void CloseRequested()
    {
        forceClose = true;
        Close();
    }

    internal void RefreshPreferences()
    {
        Design.Apply(this, Prefs.Look);
        foreach (var target in web.Values) target.ApplyPreferences();
        foreach (var document in documents.Values) document.UpdateAppearance();
        peek?.ApplyPreferences();
        Draw();
    }

    internal void Status(string message)
    {
        status.Text = message;
        status.Visibility = Visibility.Visible;
        statusTimer.Stop();
        statusTimer.Start();
    }

    internal Tab OpenTab(string url = Address.Blank, bool isPrivate = false, bool focus = false, bool foreground = true)
    {
        if (WebsitePopup)
            return app.RegularWindow(CurrentProfile).OpenTab(url, isPrivate || PrivateWindow, focus, foreground);
        if (url == Address.Settings) return OpenSettingsTab();
        if (url == Address.Downloads) return OpenDownloadsTab();
        var previous = Active;
        isPrivate |= PrivateWindow || focus && Prefs.NewTabsPrivate;
        var carry = focus && isPrivate && previous is { Url: not Address.Blank } ? WordsToCarry() ?? "" : "";
        if (foreground) DismissOverlay();
        if (isPrivate && !PrivateWindow && Prefs.PrivateTabsInSeparateWindow)
            return app.OpenPrivateWindow(CurrentProfile, url, focus, carry).Active!;
        var tab = focus && foreground ? browser.LaunchTab(url, isPrivate) : browser.Open(url, isPrivate, foreground);
        if (previous != null && !browser.Space.Tabs.Contains(previous) && web.Remove(previous.Id, out var idle)) idle.Dispose();
        if (carry.Length > 0 && tab.Url == Address.Blank) tab.Draft = carry;
        if (MarkdownFileName(url) is { } name) tab.Title = name;
        Draw();
        app.Dirty();
        if (focus)
            Dispatcher.BeginInvoke(DispatcherPriority.Input, () => { if (!closed && tab == Active) FocusAddress(tab.Url == Address.Blank || Prefs.FloatingNewTab); });
        return tab;
    }

    internal void FollowControlLink(Tab source, Uri address, bool foreground)
    {
        if (!browser.Space.Tabs.Contains(source) || app.RouteLink(address, source)) return;
        var tab = browser.OpenLink(source, address, controlClick: true, foreground);
        if (foreground) Draw();
        else
        {
            DrawChrome();
            var page = GetPage(tab);
            page.SetVisible(false);
            _ = page.StartAsync();
        }
        app.Dirty();
    }

    internal bool HasLivePage(Tab tab) => web.ContainsKey(tab.Id);

    // Composition controls need a presentation source while creating their
    // controller, including popups born in a background tab.
    internal void AttachForStartup(FrameworkElement view)
    {
        if (!closed && view.Parent == null) startingPages.Children.Add(view);
    }

    internal void FinishStartup(FrameworkElement view)
    {
        if (view.Parent == startingPages) startingPages.Children.Remove(view);
    }

    internal TabPage GetPage(Tab tab)
    {
        tab.Waiting = tab.PutDown = false;
        if (web.TryGetValue(tab.Id, out var existing)) return existing;
        var space = browser.Session.Spaces.First(space => space.Tabs.Contains(tab));
        var target = new TabPage(this, app, tab, space.Profile);
        web.Add(tab.Id, target);
        return target;
    }

    private TabPage? ActivePage => Active is { } tab && web.TryGetValue(tab.Id, out var target) ? target : null;
    internal LocalMarkdownView? CurrentMarkdown => Active is { } tab ? documents.GetValueOrDefault(tab.Id) : null;

    internal bool ConfirmDocuments() => documents.Values.All(document => document.ConfirmClose());

    private bool CanCloseDocument(Tab tab) => !documents.TryGetValue(tab.Id, out var document) || document.ConfirmClose();

    private void RemoveDocument(Tab tab)
    {
        if (documents.Remove(tab.Id, out var document)) document.Dispose();
    }

    private LocalMarkdownView? LocalDocument(Tab tab)
    {
        if (documents.TryGetValue(tab.Id, out var existing)) return existing;
        if (!Prefs.PreviewMarkdown || !Uri.TryCreate(tab.Url, UriKind.Absolute, out var uri) ||
            !uri.IsFile || !MarkdownDocument.IsMarkdown(uri)) return null;
        try
        {
            var file = LocalText.Read(uri.LocalPath);
            var document = new LocalMarkdownView(this, app, file);
            documents.Add(tab.Id, document);
            tab.Title = Path.GetFileName(file.Path);
            if (web.Remove(tab.Id, out var page)) page.Dispose();
            return document;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            Status(error.Message);
            return null;
        }
    }

    private string? MarkdownFileName(string url) =>
        Prefs.PreviewMarkdown && Uri.TryCreate(url, UriKind.Absolute, out var address) &&
        address.IsFile && MarkdownDocument.IsMarkdown(address) ? Path.GetFileName(address.LocalPath) : null;

    internal void Select(Tab tab, bool focus = true, bool keepFolded = false)
    {
        if (tab == Active)
        {
            if (browser.Selection.Count > 0) { browser.Selection.Clear(); DrawChrome(); }
            return;
        }
        DismissOverlay();
        ReleaseFind();
        browser.Select(tab, keepFolded);
        Draw();
        if (findTerm is not null) _ = FindText();
        app.Dirty();
        if (focus && ActivePage is { } target) target.FocusPage();
        else if (focus && tab.Url == Address.Blank) FocusAddress(true);
    }

    internal void PageFocused(TabPage target)
    {
        if (target.IsPeek || Active == target.Tab || !browser.Space.Panes.Contains(target.Tab.Id)) return;
        ActivePage?.ReleasePointer();
        ActivePage?.CancelPermission();
        browser.Select(target.Tab);
        UpdatePaneOutlines();
        DrawChrome();
        UpdateTitle();
        app.Dirty();
    }

    internal void Navigate(string url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var target) || !Address.IsPage(target)) return;
        if (target.AbsoluteUri == Address.Settings) { OpenSettings(); return; }
        if (target.AbsoluteUri == Address.Downloads) { OpenDownloadsTab(); return; }
        if (Address.IsInternal(Active?.Url)) { OpenTab(target.AbsoluteUri); return; }
        if (CurrentMarkdown is { } document && Active is { } current)
        {
            if (current.Url == target.AbsoluteUri)
            {
                DismissOverlay();
                _ = document.Reload();
                return;
            }
            if (!document.ConfirmClose()) return;
            RemoveDocument(current);
        }
        DismissOverlay();
        var tab = Active ?? browser.Open();
        tab.Draft = "";
        tab.Url = Address.WithoutCredentials(target).AbsoluteUri;
        tab.Title = MarkdownFileName(tab.Url);
        Draw();
        if (ActivePage is { } engine) engine.Navigate(Address.WithoutCredentials(target));
        app.Dirty();
    }

    internal void PageChanged(TabPage target)
    {
        if (closed || target.IsPeek) return;
        if (!browser.Space.Tabs.Contains(target.Tab)) return;
        if (address?.IsKeyboardFocusWithin != true && findBox?.IsKeyboardFocusWithin != true &&
            overlay.Visibility != Visibility.Visible)
            DrawChrome();
        UpdateTitle();
        app.Dirty();
    }

    internal void RecordVisit(TabPage target)
    {
        if (Prefs.SaveHistory && !target.IsPeek && !target.Tab.Private)
            app.Library(target.Profile).Record(target.Tab);
        if (findTerm is not null && target == (peek ?? ActivePage)) _ = FindText();
        app.Dirty();
    }

    internal SitePreferences? Site(TabPage target, Uri uri, bool create = false)
    {
        if (uri.Scheme is not ("http" or "https")) return null;
        if (target.Tab.Private)
        {
            return privateSites.TryGetValue(target.Tab.Id, out var local) ? local :
                create ? privateSites[target.Tab.Id] = new SitePreferences() : null;
        }
        var library = app.Library(target.Profile);
        return create ? library.Site(uri) : library.Sites.GetValueOrDefault(uri.IdnHost);
    }

    private bool CanCloseTab(Tab tab) => browser.CanClose(tab, member =>
        web.GetValueOrDefault(member.Id)?.Core?.IsSuspended == true);

    private void CloseTab(Tab tab, bool single = false, bool remember = true, bool deletePin = false)
    {
        var keepPin = tab.IsPin && remember && !deletePin;
        if (keepPin && !CanCloseTab(tab)) return;
        var candidates = !tab.IsPin && !single && Prefs.CloseGroupedTabs && tab.GroupId is Guid group
            ? browser.Space.Tabs.Where(candidate => candidate.GroupId == group).ToArray()
            : keepPin || deletePin ? browser.PinUnit(tab).ToArray() : [tab];
        if (!candidates.All(CanCloseDocument)) return;
        DismissOverlay();
        ReleaseFind();
        if (keepPin) browser.PutDownPin(tab);
        else if (deletePin && tab.Pinned) browser.DeletePin(tab);
        else if (single) browser.CloseOne(tab, remember);
        var removed = single || keepPin || deletePin ? candidates : browser.Close(tab);
        foreach (var item in removed)
        {
            RemoveDocument(item);
            if (web.Remove(item.Id, out var target)) target.Dispose();
            privateSites.Remove(item.Id);
            item.Popups.Close();
        }
        if (Active is null)
        {
            if (PrivateWindow || Transient || !Prefs.KeepWindowOpen) { CloseRequested(); return; }
            browser.Open();
        }
        Draw();
        if (findTerm is not null) _ = FindText();
        app.Dirty();
    }

    private void UpdateTitle()
    {
        var tab = Active;
        Title = tab?.Url is null or Address.Blank ? "Search" : $"{tab.Label} — Search";
        loadingLine.Visibility = Prefs.ShowLoadingLine && ActivePage?.Loading == true
            ? Visibility.Visible : Visibility.Collapsed;
    }

    private void Draw()
    {
        if (closed) return;
        if (extensionPanel is { StillEnabled: false }) CloseExtensionPanel();
        if (extensionPopup is { StillEnabled: false }) DismissOverlay();
        foreach (var pane in paneBorders)
            if (pane.Tag is Guid previous && !browser.Space.Panes.Contains(previous))
                web.GetValueOrDefault(previous)?.RememberPreview();
        DrawChrome();
        RenderPanes();
        UpdateTitle();
    }

    private void RenderPanes()
    {
        if (!IsLoaded)
            return;
        foreach (var border in paneBorders) border.Child = null;
        paneBorders.Clear();
        stage.Children.Clear();
        stage.ColumnDefinitions.Clear();
        if (Active is not { } selected)
            return;
        var panes = browser.Space.Panes.Select(id => browser.Space.Tabs.Find(tab => tab.Id == id)).OfType<Tab>().ToArray();
        for (var index = 0; index < panes.Length; index++)
        {
            var tab = panes[index];
            if (web.TryGetValue(tab.Id, out var loading)) FinishStartup(loading.View);
            if (index > 0)
            {
                stage.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(5) });
                var divider = new GridSplitter
                {
                    Width = 5, HorizontalAlignment = HorizontalAlignment.Stretch, VerticalAlignment = VerticalAlignment.Stretch,
                    ResizeDirection = GridResizeDirection.Columns, ResizeBehavior = GridResizeBehavior.PreviousAndNext,
                    Background = Brushes.Transparent
                };
                Grid.SetColumn(divider, stage.ColumnDefinitions.Count - 1);
                stage.Children.Add(divider);
            }
            stage.ColumnDefinitions.Add(new ColumnDefinition { MinWidth = 62 });
            var border = new Border { BorderThickness = new Thickness(panes.Length > 1 ? 1 : 0), Tag = tab.Id };
            border.Child = tab.Url switch
            {
                Address.Settings => SettingsView(),
                Address.Downloads => DownloadsTabView(),
                Address.Blank when !web.ContainsKey(tab.Id) => MakeHome(tab),
                _ => (FrameworkElement?)LocalDocument(tab) ?? GetPage(tab).View
            };
            Grid.SetColumn(border, stage.ColumnDefinitions.Count - 1);
            stage.Children.Add(border);
            paneBorders.Add(border);
        }
        foreach (var (id, target) in web)
            target.SetVisible(browser.Space.Panes.Contains(id));
        if (peek is { } preview) ShowPeekPanel(preview);
        UpdatePaneOutlines();
        stage.AllowDrop = true;
    }

    private void UpdatePaneOutlines()
    {
        foreach (var border in paneBorders)
            Design.Use(border, Border.BorderBrushProperty, Equals(border.Tag, Active?.Id) ? "Muted" : "Hairline");
    }

    private FrameworkElement MakeHome(Tab tab)
    {
        var home = new Grid();
        Design.Use(home, Panel.BackgroundProperty, "Ground");
        if (!tab.Private)
        {
            if (Paint(Prefs.HomeColor) is { } color) home.Background = color;
            if (Design.ImageFile(Prefs.HomeImage) is { } image)
                home.Children.Add(new Image { Source = image, Stretch = Stretch.UniformToFill });
        }
        var resting = Design.Button(Design.Text(tab.Draft.Length > 0 ? tab.Draft : "Search or enter an address", "Muted", 17),
            "New tab field", () => { Select(tab, focus: false); FocusAddress(true); }, "Tile");
        resting.Height = Omnibox.FieldHeight;
        resting.HorizontalAlignment = HorizontalAlignment.Center;
        resting.HorizontalContentAlignment = HorizontalAlignment.Left;
        resting.VerticalAlignment = VerticalAlignment.Top;
        resting.Padding = new Thickness(18, 0, 12, 0);
        home.Tag = resting;
        if (tab == Active && FloatingAddressVisible) resting.Visibility = Visibility.Hidden;
        home.Children.Add(resting);
        WrapPanel? tiles = null;
        home.SizeChanged += (_, _) =>
        {
            var y = Omnibox.FieldTop(home.ActualHeight, Prefs.NewTabFieldHigh);
            resting.Width = Omnibox.Width(home.ActualWidth);
            resting.Margin = new Thickness(0, y, 0, 0);
            if (tiles != null) tiles.Margin = new Thickness(0, y + Omnibox.FieldHeight + 12, 0, 0);
        };
        if (tab.Private || Prefs.HomeBookmarks && Library.Bookmarks.Count > 0)
        {
            tiles = new WrapPanel { MaxWidth = 440, VerticalAlignment = VerticalAlignment.Top,
                HorizontalAlignment = HorizontalAlignment.Center };
            if (tab.Private)
                tiles.Children.Add(Design.Text("Private tab", "Muted", 18));
            else
                foreach (var item in Library.Bookmarks.Take(12))
                    tiles.Children.Add(Design.Button(Design.Text(item.Title), item.Title, () => Navigate(item.Url), "Tile"));
            home.Children.Add(tiles);
        }
        return home;
    }

    internal static Color? ParseColor(string source)
    {
        if (string.IsNullOrWhiteSpace(source)) return null;
        try { return (Color)ColorConverter.ConvertFromString(source); }
        catch (FormatException) { return null; }
    }

    private async Task SleepOldTabs()
    {
        if (closed) return;
        var days = TimeSpan.FromHours(Math.Clamp(Prefs.CloseAfterHours, 0, 720));
        if (days > TimeSpan.Zero)
        {
            foreach (var tab in browser.Space.Tabs.Where(tab => !Address.IsInternal(tab.Url) && !tab.Pinned && tab.SharedPinUrl is null &&
                         !tab.Awake && tab.GroupId is null && !browser.Space.Panes.Contains(tab.Id) &&
                         DateTimeOffset.UtcNow - tab.LastUsed >= days).ToArray())
                if (!web.TryGetValue(tab.Id, out var playing) || playing.Core?.IsDocumentPlayingAudio != true)
                    CloseTab(tab, single: true);
        }
        if (!Prefs.SleepTabs) return;
        foreach (var target in web.Values.ToArray())
        {
            if (browser.Space.Panes.Contains(target.Tab.Id) || target.Tab.Awake ||
                target.Tab.IsPin && browser.Space.Tabs.Contains(target.Tab) ||
                DateTimeOffset.UtcNow - target.Tab.LastUsed < TimeSpan.FromMinutes(Math.Clamp(Prefs.SleepAfterMinutes, 1, 1440)))
                continue;
            try { await target.Suspend(); }
            catch (InvalidOperationException) { }
        }
    }

    internal void OpenSettings() => OpenSettingsTab();

    private WpfSettings SettingsView()
    {
        settings ??= new WpfSettings(this, app);
        settings.Refresh();
        return settings;
    }

    private Tab OpenSettingsTab()
    {
        if (PrivateWindow || WebsitePopup) return app.RegularWindow(CurrentProfile).OpenSettingsTab();
        DismissOverlay();
        ClosePeek();
        if (findTerm is not null) CloseFind();
        var tab = browser.Space.Tabs.Find(item => item.Url == Address.Settings) ?? browser.Open(Address.Settings);
        tab.Title = "Settings";
        browser.Select(tab);
        Draw();
        return tab;
    }

    internal void CloseSettings()
    {
        if (Active is { Url: Address.Settings } tab) CloseTab(tab, single: true);
    }

    internal void EditSpaceRoutes()
    {
        var space = browser.Space;
        var existing = Prefs.SpaceRoutes.Where(rule => rule.Space == space.Id).Select(rule => rule.Site);
        if (AskText("Send links to " + space.Name, string.Join(Environment.NewLine, existing), multiline: true) is not { } input)
            return;
        var hosts = new List<string>();
        foreach (var item in input.Split(['\r', '\n', ',', ' '], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
        {
            if (SpaceRoutes.Site(item) is not { } host) { Status("Enter one web domain per line."); return; }
            hosts.Add(host);
        }
        Prefs.SpaceRoutes.RemoveAll(rule => rule.Space == space.Id);
        foreach (var host in hosts) SpaceRoutes.Set(Prefs, host, space.Id);
        if (hosts.Count > 0) Prefs.UsesSpaces = Prefs.SendsLinksToSpaces = true;
        app.PreferencesChanged();
        Status("Space link routing saved.");
    }
}
