using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Windows.Data;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class BrowserWindow : Window
{
    private readonly App app;
    private readonly Browser browser;
    private readonly Grid root = new();
    private readonly WindowCorners windowCorners;
    private readonly Grid startingPages = new() { Visibility = Visibility.Hidden, IsHitTestVisible = false };
    private readonly Grid chrome = new();
    private readonly DockPanel sidebar = new() { LastChildFill = true };
    private readonly Grid scene = new();
    private readonly DockPanel page = new();
    private readonly Grid stage = new();
    private readonly Grid stageSurface = new();
    private readonly LoadingLine loadingLine = new();
    private readonly Grid accessory = new();
    private readonly CardEdge stageCard = new();
    private readonly DockPanel cardBody = new();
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
    private readonly ConditionalWeakTable<Tab, WpfSettings> settingsViews = new();
    private WpfSettings? settings => Active is { Url: Address.Settings } tab && settingsViews.TryGetValue(tab, out var view)
        ? view : null;
    private TabPage? peek;
    private bool closed;
    private bool fullScreen;
    private bool little;
    private bool forceClose;
    private bool hiddenRevealed;
    private TextBox? address;
    private bool addressFloating;
    private string? findTerm;

    internal Preferences Prefs => app.Prefs;
    internal bool PrivateWindow => browser.Session.PrivateWindow;
    internal Library Library => app.Library(browser.Space.Profile);
    internal Tab? Active => browser.Active;
    internal bool IsClosed => closed;
    internal bool AllowExit => forceClose || app.IsExiting;

    internal BrowserWindow(App app, WindowSession session)
    {
        this.app = app;
        browser = new Browser(session, Prefs);
        browser.Restore(resetPins: !session.MovingTab);
        browser.SharedPinUsesStore = (space, tab) => !web.TryGetValue(tab.Id, out var page) ||
            page.RuntimeProfile == space.SignInStore(App.ProfileName(space.Profile));
        browser.SharedPinDisplaced += SleepDisplacedSharedPin;
        browser.RefreshSharedPinReuse();
        Title = "Search";
        Icon = IconSource.Window();
        WindowStyle = WindowStyle.None;
        // SceneRoot's minimum for a normal browser. Smaller work areas must still fit the window.
        var workArea = SystemParameters.WorkArea;
        MinWidth = Math.Min(640, workArea.Width);
        MinHeight = Math.Min(420, workArea.Height);
        Width = Math.Clamp(session.Width, MinWidth, workArea.Width);
        Height = Math.Clamp(session.Height, MinHeight, workArea.Height);
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        RestoreOneWindowPlacement(session);
        if (session.Maximized) WindowState = WindowState.Maximized;
        windowCorners = new WindowCorners(this, 6);
        FontFamily = Design.SmallText;
        Content = root;
        SourceInitialized += (_, _) => { WatchGlass(); FrameRateWindows.Watch(this); };
        Design.Use(root, Panel.BackgroundProperty, "Frame");
        Design.Use(this, BackgroundProperty, "Frame");
        Design.Use(this, ForegroundProperty, "Ink");
        root.Children.Add(startingPages);
        root.Children.Add(chrome);
        root.Children.Add(downloadEdge);
        SetupDownloadFlights();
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
        statusTimer.Tick += (_, _) => HideStatus();
        status.MouseLeftButtonUp += (_, args) =>
        {
            if (AnnouncedTab == null) return;
            args.Handled = true;
            GoToAnnouncedTab();
        };
        downloadPulse.Tick += (_, _) => UpdateDownloadDoor();
        app.Fetches.Changed += DownloadsChanged;
        Deactivated += (_, _) =>
        {
            if (cyclingRecent) DismissOverlay();
            ClearHints();
            ActivePage?.ReleasePointer();
            CloseDownloadsPopup();
            HideHoverCards();
        };
        PreviewMouseDown += (_, args) => { if (!OnTileControl(args.OriginalSource)) HideHoverCards(); };
        LocationChanged += (_, _) => HideHoverCards();
        stageSurface.Children.Add(stage);
        stage.SizeChanged += (_, args) =>
        {
            if (args.WidthChanged && !CancelSplitResize()) RefreshSplitStage();
        };
        cardBody.Children.Add(stageSurface);
        System.Windows.Automation.AutomationProperties.SetAutomationId(stageCard, "PageCard");
        stageCard.Child = cardBody;
        EnableMarkdownDrop();
        loadingLine.SetBinding(Border.CornerRadiusProperty, new Binding(nameof(Border.CornerRadius)) { Source = stageCard });
        stageSurface.Children.Add(loadingLine);
        stageSurface.Children.Add(peekLayer);
        InstallCaptivePortalBar();
        peekLayer.MouseLeftButtonDown += (_, args) =>
        {
            if (args.OriginalSource != peekLayer) return;
            args.Handled = true;
            DismissPeek();
        };
        SetupEdgeColumn();
        SetupSleep();
        SetupFloatingVideo();
        sleepTimer.Tick += async (_, _) => await SleepOldTabs();
        Loaded += (_, _) =>
        {
            Draw();
            TidyTitlesRefresh();
            sleepTimer.Start();
            if (!Transient) StartFeedRefresh();
            if (!app.IsTest && !Welcoming && !WebsitePopup && Active?.Url == Address.Blank &&
                browser.Space.Tabs.Count == 1 && !app.HasLaunchTarget)
                _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
                {
                    if (Active?.Url == Address.Blank && IsActive) FocusAddress(true);
                });
        };
        StateChanged += (_, _) =>
        {
            if (closed || changingFullScreenFrame) return;
            DrawChrome();
            app.Dirty();
        };
        SizeChanged += (_, _) => app.Dirty();
        PreviewKeyDown += (_, args) =>
        {
            UpdateHints(Keyboard.Modifiers);
            HideHoverCards();
            if (args.IsRepeat && KeepFullScreenRepeat(args.Key)) { args.Handled = true; return; }
            if (args.IsRepeat && IsSwitcherGesture(args.Key == Key.System ? args.SystemKey : args.Key, Keyboard.Modifiers))
            {
                args.Handled = true;
                return;
            }
            if (args.IsRepeat && args.Key is not (Key.Tab or Key.F3)) return;
            var key = args.Key == Key.System ? args.SystemKey : args.Key;
            if (WebInspectorKeepsKey(key, Keyboard.Modifiers)) return;
            if (RunShortcut(key, Keyboard.Modifiers)) args.Handled = true;
        };
        PreviewKeyUp += (_, args) =>
        {
            UpdateHints(Keyboard.Modifiers);
            if (KeepFullScreenKeyUp(args.Key)) { args.Handled = true; return; }
            if (args.Key is Key.LeftCtrl or Key.RightCtrl && cyclingRecent &&
                !Keyboard.Modifiers.HasFlag(ModifierKeys.Control))
                AcceptSwitcher();
        };
        System.Windows.Interop.ComponentDispatcher.ThreadFilterMessage += SettingsSwitcherMessage;
        Closing += OnClosing;
        Closed += OnClosed;
        SystemEvents.UserPreferenceChanged += OnSystemPreferenceChanged;
        SystemParameters.StaticPropertyChanged += OnContrastChanged;
        Design.Apply(this, Prefs.Look);
        InitFullScreen();
    }

    private void OnContrastChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs args)
    {
        if (args.PropertyName == nameof(SystemParameters.HighContrast))
            Dispatcher.InvokeAsync(() => { if (!closed) RefreshPreferences(); });
    }

    private void OnSystemPreferenceChanged(object sender, UserPreferenceChangedEventArgs args)
        => Dispatcher.BeginInvoke(() => { if (!closed && Prefs.Look == Look.System) RefreshPreferences(); });

    internal WindowSession Capture(bool includeLifted = true)
    {
        var session = browser.Session.Snapshot();
        if (includeLifted) app.CaptureLiftedLittleTabs(this, session);
        var bounds = RestoreBounds;
        if (bounds.Width > 0) session.Width = bounds.Width;
        if (bounds.Height > 0) session.Height = bounds.Height;
        session.Maximized = WindowState == WindowState.Maximized && !fullScreen;
        CaptureFullScreen(session);
        CaptureOneWindowPlacement(session);
        CaptureRegularFrame(session);
        return session;
    }

    private void OnClosing(object? sender, CancelEventArgs args)
    {
        ActivePage?.CancelPermission();
        peek?.CancelPermission();
        if (!PrivateWindow && !Transient && !AllowExit && Prefs.CloseButton == WindowAction.MinimizeToTray)
        {
            args.Cancel = true;
            EndFullScreen();
            Hide();
            return;
        }
        if (!app.IsExiting && !app.IsClosingOneWindowMember(this) && (!ConfirmDocuments() || !app.ConfirmOneWindowClose(this)))
        {
            forceClose = false;
            args.Cancel = true;
        }
        if (!args.Cancel) HandOffLiveTwins();
    }

    private void OnClosed(object? sender, EventArgs args)
    {
        closed = true;
        System.Windows.Interop.ComponentDispatcher.ThreadFilterMessage -= SettingsSwitcherMessage;
        RefreshLoadingLine();
        RemoveCaptivePortalBar();
        CloseWebInspector();
        TidyTitlesClose();
        CloseWebPanel();
        CloseSpacesSpread();
        EndSwitcher();
        ResetShortcutRows();
        CloseFullScreen();
        if (findTerm != null) CloseFind();
        bookmarkRead?.Cancel();
        CloseExtensionPanel();
        CloseExtensionPopup();
        HideHoverCards();
        addressLookup?.Cancel();
        SystemEvents.UserPreferenceChanged -= OnSystemPreferenceChanged;
        SystemParameters.StaticPropertyChanged -= OnContrastChanged;
        sleepTimer.Stop();
        feedTimer.Stop();
        feedRequests.Cancel();
        feedRequests.Dispose();
        statusTimer.Stop();
        downloadPulse.Stop();
        app.Fetches.Changed -= DownloadsChanged;
        CloseDownloadsPopup();
        CloseAllPeeks();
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
        browser.RefreshSharedPinReuse();
        Design.Apply(this, Prefs.Look);
        welcome?.RefreshTints();
        if (!Prefs.EnableLocalAutomation) CancelLocalAutomation();
        RefreshDeveloperLite();
        foreach (var target in web.Values) target.ApplyPreferences();
        foreach (var document in documents.Values) document.UpdateAppearance();
        foreach (var target in peekStacks.Values.SelectMany(stack => stack)) target.ApplyPreferences();
        if (peek != null) DetachPeek();
        Draw();
        RefreshFullScreenMenuBar();
    }

    internal Guid? AnnouncedTab { get; private set; }
    internal string? Announcement => status.Visibility == Visibility.Visible ? status.Text : null;

    private void HideStatus()
    {
        statusTimer.Stop();
        status.Visibility = Visibility.Collapsed;
        AnnouncedTab = null;
    }

    internal void GoToAnnouncedTab()
    {
        if (AnnouncedTab is not { } id) return;
        HideStatus();
        if (browser.Space.Tabs.Find(item => item.Id == id) is { } tab) Select(tab);
    }

    private void AnnounceBehind(Tab tab)
    {
        if (barHidden && !OverPage && !little && !WebsitePopup && Prefs.SaysOpenedBehind && tab != Active)
            ShowStatus("Opened in a new tab", tab.Id);
    }

    internal void Status(string message) => ShowStatus(message, null);

    private void ShowStatus(string message, Guid? target)
    {
        AnnouncedTab = target;
        status.IsHitTestVisible = target != null;
        status.Cursor = target == null ? null : Cursors.Hand;
        statusTimer.Interval = TimeSpan.FromSeconds(target == null ? 4 : 3);
        status.Text = message;
        status.Visibility = Visibility.Visible;
        statusTimer.Stop();
        statusTimer.Start();
    }

    internal Tab OpenTab(string url = Address.Blank, bool isPrivate = false, bool focus = false, bool foreground = true, Uri? guess = null)
    {
        if (WebsitePopup)
            return app.RegularWindow(CurrentProfile).OpenTab(url, isPrivate || PrivateWindow, focus, foreground, guess);
        if (url == Address.Settings) return OpenSettingsTab();
        if (url == Address.Downloads) return OpenDownloadsTab();
        if (url == Address.History) return OpenHistoryTab();
        var previous = Active;
        isPrivate |= PrivateWindow || focus && Prefs.NewTabsPrivate;
        var carry = focus && isPrivate && previous is { Url: not Address.Blank } ? WordsToCarry() ?? "" : "";
        if (foreground) DismissOverlay();
        if (isPrivate && !PrivateWindow && Prefs.PrivateTabsInSeparateWindow)
            return app.OpenPrivateWindow(CurrentProfile, url, focus, carry).Active!;
        var tab = focus && foreground ? browser.LaunchTab(url, isPrivate) : browser.Open(url, isPrivate, foreground);
        if (guess != null) MarkHTTPSGuess(tab, guess);
        if (previous != null && !browser.Space.Tabs.Contains(previous) && web.Remove(previous.Id, out var idle)) idle.Dispose();
        if (carry.Length > 0 && tab.Url == Address.Blank) tab.Draft = carry;
        if (MarkdownFileName(url) is { } name) tab.Title = name;
        Draw();
        if (!foreground && tab != Active && Uri.TryCreate(url, UriKind.Absolute, out var address) &&
            address.Scheme is "http" or "https")
            OpenedInBackground(tab);
        app.Dirty();
        if (focus)
            Dispatcher.BeginInvoke(DispatcherPriority.Input, () => { if (!closed && tab == Active) FocusAddress(tab.Url == Address.Blank || Prefs.FloatingNewTab); });
        return tab;
    }

    internal void FollowAltLink(Tab source, Uri address)
    {
        if (!browser.Space.Tabs.Contains(source) || closed) return;
        if (!Prefs.AltClickSplits || peek != null || WebsitePopup || little)
        {
            if (source == Active) Navigate(address.AbsoluteUri);
            return;
        }
        var other = browser.OpenLink(source, address, controlClick: false, foreground: false);
        PairWithLink(source, other);
    }

    private void PairWithLink(Tab source, Tab other)
    {
        if (browser.PairTabs(source, other, beside: true))
        {
            DismissOverlay();
            ReleaseFind();
            Draw();
            ActivePage?.FocusPage();
        }
        else DrawChrome();
        app.Dirty();
    }

    internal void FollowControlLink(Tab source, Uri address, bool foreground)
    {
        if (!browser.Space.Tabs.Contains(source) || app.RouteLink(address, source)) return;
        OpenPageLink(source, address, foreground, controlClick: true);
    }

    internal Tab OpenPageLink(Tab source, Uri address, bool foreground, bool controlClick)
    {
        if (LittlePreview && !source.Private)
            return app.OpenLittle(Address.WithoutCredentials(address).AbsoluteUri, CurrentProfile, ChosenLinkSpace).Active!;
        var tab = browser.OpenLink(source, address, controlClick, foreground);
        if (foreground) Draw();
        else
        {
            DrawChrome();
            OpenedInBackground(tab);
        }
        app.Dirty();
        return tab;
    }

    private void OpenedInBackground(Tab tab)
    {
        AnnounceBehind(tab);
        if (Prefs.LazyTabs) return;
        var page = GetPage(tab);
        page.SetVisible(false);
        _ = page.StartAsync();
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
        var target = new TabPage(this, app, tab, space.Profile,
            inheritedProfile: tab.Private ? null : space.SignInStore(App.ProfileName(space.Profile)));
        web.Add(tab.Id, target);
        return target;
    }

    private TabPage? ActivePage => Active is { } tab && web.TryGetValue(tab.Id, out var target) ? target : null;
    internal LocalMarkdownView? CurrentMarkdown => Active is { } tab ? documents.GetValueOrDefault(tab.Id) : null;

    internal void SavedMarkdownAs(LocalMarkdownView document, string path)
    {
        var id = documents.FirstOrDefault(pair => ReferenceEquals(pair.Value, document)).Key;
        var tab = browser.Session.Spaces.SelectMany(space => space.Tabs).FirstOrDefault(item => item.Id == id);
        if (tab == null) return;
        tab.Url = new Uri(Path.GetFullPath(path)).AbsoluteUri;
        MarkdownFor(tab).Document = new Uri(tab.Url);
        tab.Title = Path.GetFileName(path);
        tab.Draft = "";
        DrawChrome();
        UpdateTitle();
        app.Dirty();
    }

    internal bool ConfirmDocuments() => documents.Values.All(document => document.ConfirmClose());

    private bool CanCloseDocument(Tab tab) => !documents.TryGetValue(tab.Id, out var document) || document.ConfirmClose();

    private void RemoveDocument(Tab tab)
    {
        markdownStates.Remove(tab);
        if (documents.Remove(tab.Id, out var document)) document.Dispose();
    }

    private string? MarkdownFileName(string url) =>
        Prefs.PreviewMarkdown && Uri.TryCreate(url, UriKind.Absolute, out var address) &&
        address.IsFile && MarkdownDocument.IsMarkdown(address) ? Path.GetFileName(address.LocalPath) : null;

    internal void Select(Tab tab, bool focus = true, bool keepFolded = false)
    {
        if (FrontFullScreenPage(tab)) return;
        var acquired = TakeLiveTwin(tab);
        if (tab == Active)
        {
            if (acquired)
            {
                Draw();
                if (focus) ActivePage?.FocusPage();
            }
            if (browser.Selection.Count > 0) { browser.Selection.Clear(); DrawChrome(); }
            return;
        }
        CancelPageCapture();
        DismissOverlay();
        ReleaseFind();
        browser.Select(tab, keepFolded);
        Draw();
        if (findTerm is not null) _ = FindText();
        app.Dirty();
        if (focus && (peek ?? ActivePage) is { } target) target.FocusPage();
        else if (focus && CurrentMarkdown is { IsEditing: true } document) document.FocusEditor();
        else if (focus && tab.Url == Address.Blank) FocusAddress(true);
    }

    internal void PageFocused(TabPage target)
    {
        if (!target.IsPeek) FocusPane(target.Tab);
    }

    private void FocusPane(Tab tab)
    {
        if (Active == tab || !browser.Space.Panes.Contains(tab.Id)) return;
        CancelPageCapture();
        ActivePage?.ReleasePointer();
        ActivePage?.CancelPermission();
        browser.Select(tab);
        if (soloSplitPane != null) RefreshSplitStage();
        SyncFloatingVideo();
        UpdatePaneOutlines();
        FollowPeeks();
        DrawChrome();
        UpdateTitle();
        app.Dirty();
    }

    internal void Navigate(string url, Uri? guess = null)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var target) || !Address.IsPage(target)) return;
        if (target.AbsoluteUri == Address.Settings) { OpenSettings(); return; }
        if (target.AbsoluteUri == Address.Downloads) { OpenDownloadsTab(); return; }
        if (target.AbsoluteUri == Address.History) { ShowLibrary(LibraryPage.History); return; }
        if (Address.IsInternal(Active?.Url)) { OpenTab(target.AbsoluteUri, guess: guess); return; }
        if (Active is { } current && NavigateMarkdown(current, target)) return;
        DismissOverlay();
        var tab = Active ?? browser.Open();
        TakeLiveTwin(tab);
        if (guess != null) MarkHTTPSGuess(tab, guess);
        tab.Draft = "";
        tab.Url = Address.WithoutCredentials(target).AbsoluteUri;
        tab.Title = MarkdownFileName(tab.Url);
        Draw();
        if (ActivePage is { } engine) engine.Navigate(Address.WithoutCredentials(target));
        app.Dirty();
    }

    private bool chromeRefreshPending;

    // WebView2 can report history, title, loading and icon changes in a single
    // turn. Rebuild once and leave an editor opened since the event intact.
    private void QueuePageChrome()
    {
        if (chromeRefreshPending || EditingChrome) return;
        chromeRefreshPending = true;
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Render, () =>
        {
            if (!chromeRefreshPending) return;
            chromeRefreshPending = false;
            if (!EditingChrome) DrawChrome();
        });
    }

    private bool EditingChrome => nameEditor != null || address?.IsKeyboardFocusWithin == true ||
        findBox?.IsKeyboardFocusWithin == true || overlay.Visibility == Visibility.Visible;

    internal void PageChanged(TabPage target)
    {
        if (closed) return;
        if (target == fullScreenPage && fullScreenVideo != null)
            fullScreenVideo.Title = FullScreenTitle.label(target.Tab.Title, target.Source);
        if (target.IsPeek)
        {
            if (target == peek)
            {
                if (peekTitle != null) peekTitle.Text = Address.Display(target.Tab.Url);
                // Peek skips UpdateTitle, but its Stop/Reload state is shared by the split toolbars.
                RefreshPaneNavigation();
                QueuePageChrome();
            }
            return;
        }
        if (!target.Loading) TidyTitleSaw(target.Tab);
        var space = browser.Session.Spaces.Find(space => space.Tabs.Contains(target.Tab));
        if (space != null && Prefs.SaveHistory && !target.Tab.Private && target.Tab.Title is { Length: > 0 } title && !target.Loading)
            app.VisitLibrary(space).Retitle(target.Tab.Url, title);
        if (space != browser.Space) return;
        QueuePageChrome();
        UpdateTitle();
        app.Dirty();
    }

    internal void RecordVisit(TabPage target)
    {
        if (Prefs.SaveHistory && !target.IsPeek && !target.Tab.Private &&
            browser.Session.Spaces.Find(space => space.Tabs.Contains(target.Tab)) is { } space)
            app.VisitLibrary(space).Record(target.Tab);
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

    private void CloseTab(Tab tab, bool single = false, bool remember = true, bool deletePin = false, bool goingBack = false)
    {
        var keepPin = tab.IsPin && remember && !deletePin;
        if (remember && !deletePin && !single && browser.ClosesWindowWithPage(tab) && !PrivateWindow && !Transient)
        {
            CloseRequested();
            return;
        }
        if (keepPin && !CanCloseTab(tab)) return;
        var candidates = keepPin || deletePin ? browser.PinUnit(tab).ToArray() : [tab];
        if (!candidates.All(CanCloseDocument)) return;
        DismissOverlay();
        ReleaseFind();
        if (keepPin) browser.PutDownPin(tab);
        else if (deletePin && tab.Pinned) browser.DeletePin(tab);
        else browser.CloseOne(tab, remember, goingBack);
        foreach (var item in candidates) ReleasePage(item);
        if (Active is null)
        {
            if (PrivateWindow || Transient || !browser.KeepsEmptyTab && tab.Url == Address.Blank) { CloseRequested(); return; }
            browser.Open();
        }
        Draw();
        if (findTerm is not null) _ = FindText();
        app.Dirty();
    }

    private void UpdateTitle()
    {
        RefreshPaneToolbars();
        var tab = Active;
        Title = tab?.Url is null or Address.Blank ? "Search" : $"{tab.Label} — Search";
        RefreshLoadingLine();
    }

    internal void DocumentLoadingChanged(TabPage target)
    {
        if (target == ActivePage) RefreshLoadingLine();
    }

    private void RefreshLoadingLine() => loadingLine.Watch(
        !closed && Prefs.ShowLoadingLine && fullScreenPage == null ? ActivePage : null,
        !Prefs.InstantMotion && SystemParameters.ClientAreaAnimation);

    private sealed class LoadingLine : Border
    {
        private const double VisibleOpacity = .9;
        private static readonly TimeSpan Travel = TimeSpan.FromSeconds(.2);
        private static readonly TimeSpan Fade = TimeSpan.FromSeconds(.3);
        private static readonly DependencyProperty FractionProperty = DependencyProperty.Register(
            nameof(Fraction), typeof(double), typeof(LoadingLine),
            new FrameworkPropertyMetadata(0d, FrameworkPropertyMetadataOptions.AffectsRender));

        private TabPage? page;
        private (ulong Navigation, double Fraction)? progress;

        internal double Fraction => (double)GetValue(FractionProperty);
        internal double CornerInset => Math.Min(ActualWidth / 2, CornerRadius.TopLeft);

        internal LoadingLine()
        {
            Height = 2;
            VerticalAlignment = VerticalAlignment.Top;
            IsHitTestVisible = false;
            Opacity = 0;
            SetResourceReference(BackgroundProperty, SystemColors.HighlightBrushKey);
        }

        internal void Watch(TabPage? next, bool animate)
        {
            var nextProgress = next?.DocumentLoad;
            var samePage = page == next;
            if (samePage && progress == nextProgress) return;

            var previous = progress;
            page = next;
            progress = nextProgress;
            BeginAnimation(OpacityProperty, null);
            if (progress is { } loading)
            {
                SetFraction(loading.Fraction, animate && samePage && previous?.Navigation == loading.Navigation);
                Opacity = VisibleOpacity;
            }
            else if (animate && samePage && previous.HasValue)
            {
                SetFraction(1, animate: true);
                Opacity = 0;
                var fade = new DoubleAnimationUsingKeyFrames { FillBehavior = FillBehavior.Stop };
                fade.KeyFrames.Add(new DiscreteDoubleKeyFrame(VisibleOpacity, KeyTime.FromTimeSpan(TimeSpan.Zero)));
                fade.KeyFrames.Add(new DiscreteDoubleKeyFrame(VisibleOpacity, KeyTime.FromTimeSpan(Travel)));
                fade.KeyFrames.Add(new LinearDoubleKeyFrame(0, KeyTime.FromTimeSpan(Travel + Fade)));
                BeginAnimation(OpacityProperty, fade);
            }
            else
            {
                SetFraction(0, animate: false);
                Opacity = 0;
            }
        }

        private void SetFraction(double value, bool animate)
        {
            var from = Fraction;
            BeginAnimation(FractionProperty, null);
            SetValue(FractionProperty, value);
            if (animate && from != value)
                BeginAnimation(FractionProperty, new DoubleAnimation(from, value, Travel) { FillBehavior = FillBehavior.Stop });
        }

        protected override void OnRender(DrawingContext drawing)
        {
            var inset = CornerInset;
            drawing.DrawRectangle(Background, null, new Rect(inset, 0, (ActualWidth - 2 * inset) * Fraction, ActualHeight));
        }
    }

    private void Draw()
    {
        if (closed || Welcoming) return;
        browser.LeaveHiddenPin();
        if (AnnouncedTab is { } id && (!Prefs.SaysOpenedBehind || Active?.Id == id ||
            !browser.Space.Tabs.Any(item => item.Id == id))) HideStatus();
        SyncFloatingVideo();
        SyncPageFullScreen();
        browser.VisitActiveRow();
        FollowPeeks();
        if (extensionPanel is { StillEnabled: false }) CloseExtensionPanel();
        if (extensionPopup is { StillEnabled: false }) DismissOverlay();
        foreach (var pane in paneBorders)
            if (pane.Tag is Guid previous && !browser.Space.Panes.Contains(previous))
            {
                web.GetValueOrDefault(previous)?.RememberPreview();
                RememberSwitcherDeparture(previous);
            }
        DrawChrome();
        RenderPanes();
        UpdateTitle();
    }

    private void RenderPanes()
    {
        if (!IsLoaded)
            return;
        ClearPaneToolbars();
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
                stage.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(SplitLayout.Gutter) });
                var divider = MakeSplitDivider(index - 1);
                Grid.SetColumn(divider, stage.ColumnDefinitions.Count - 1);
                stage.Children.Add(divider);
            }
            stage.ColumnDefinitions.Add(new ColumnDefinition
            {
                Width = new GridLength(browser.Space.PaneShare(tab.Id), GridUnitType.Star)
            });
            var border = new Border { BorderThickness = new Thickness(panes.Length > 1 ? 1 : 0), Tag = tab.Id };
            if (!TryShowAwayTwin(tab, border))
                border.Child = tab.Url switch
                {
                    Address.Settings => SettingsView(tab),
                    Address.Downloads => DownloadsTabView(),
                    Address.History => HistoryTabView(tab),
                    Address.Blank when !web.ContainsKey(tab.Id) => MakeHome(tab),
                    _ => MarkdownSurface(tab) ?? GetPage(tab).View
                };
            InstallOwnPageZoom(tab, border);
            var host = SplitPaneHost(tab, border, index, panes.Length);
            Grid.SetColumn(host, stage.ColumnDefinitions.Count - 1);
            stage.Children.Add(host);
            paneBorders.Add(border);
        }
        RefreshSplitStage(syncPages: true);
        if (peek is { } preview) ShowPeekPanel(preview);
        UpdatePaneOutlines();
        stage.AllowDrop = true;
    }

    private void UpdatePaneOutlines()
    {
        foreach (var border in paneBorders)
            Design.Use(border, Border.BorderBrushProperty, Equals(border.Tag, Active?.Id) ? "Muted" : "Hairline");
    }

    internal static Color? ParseColor(string source)
    {
        if (string.IsNullOrWhiteSpace(source)) return null;
        try { return (Color)ColorConverter.ConvertFromString(source); }
        catch (FormatException) { return null; }
    }

    internal void OpenSettings()
    {
        if (Welcoming) FinishWelcome();
        if (!TakeBySpacesSpread(SpreadPlace.Settings)) OpenSettingsTab();
    }

    private WpfSettings SettingsView(Tab tab)
    {
        // The constructor performs the initial render.
        if (!settingsViews.TryGetValue(tab, out var view))
            return settingsViews.GetValue(tab, _ => new WpfSettings(this, app));
        view.Refresh();
        return view;
    }

    private Tab OpenSettingsTab()
    {
        if (PrivateWindow || WebsitePopup) return app.RegularWindow(CurrentProfile).OpenSettingsTab();
        DismissOverlay();
        if (!Prefs.KeepPeeksOpen) ClosePeek();
        if (findTerm is not null) CloseFind();
        var tab = browser.Space.Tabs.Find(item => item.Url == Address.Settings) ?? browser.Open(Address.Settings);
        tab.Title = "Settings";
        browser.Select(tab);
        Draw();
        return tab;
    }

    internal void CloseSettings()
    {
        if (LeaveSpacesSpread(SpreadPlace.Settings)) return;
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
