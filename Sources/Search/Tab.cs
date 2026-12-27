using System.Net.Http;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class TabPage : IDisposable
{
    private BrowserWindow owner;
    private readonly App app;
    private readonly string channel = Guid.NewGuid().ToString("N");
    private readonly string runtimeProfile;
    private readonly bool popup;
    private readonly Grid container = new();
    private readonly WebView2CompositionControl control = new();
    private readonly TextBlock notice = Design.Text("");
    private readonly CrashCount rendererFailures = new();
    internal PopupGesture Gesture { get; } = new();
    private bool pointerLocked;
    private Task? initialization;
    private string? script;
    private string? currentScript;
    private long scriptRevision;
    private Uri? pending;
    private Uri? navigationSite;
    private ulong currentNavigationId;
    private ulong readingNavigation;
    private bool disposed;
    private bool visible = true;
    private bool picking;
    private bool navigateWhenReady;
    private bool pendingRestore;
    private string? pinMode;
    private BitmapSource? lastPreview;
    private Task? browserCapture;
    private FilterRules? appliedRules;
    private Uri? filteredPage;

    internal Tab Tab { get; private set; }
    internal bool IsDisposed => disposed;
    internal string RuntimeProfile => runtimeProfile;
    internal string Profile { get; }
    internal bool IsPeek { get; private set; }
    internal FrameworkElement View => container;
    internal CoreWebView2? Core => disposed ? null : control.CoreWebView2;
    internal bool Loading { get; private set; }
    internal (ulong Navigation, double Fraction)? DocumentLoad { get; private set; }
    internal double ReadingProgress { get; private set; }
    internal event Action? ReadingProgressChanged;
    internal ImageSource? Favicon { get; private set; }
    private bool siteIconsEnabled;
    private int iconRevision;
    internal Uri? Source => Uri.TryCreate(Core?.Source, UriKind.Absolute, out var url) ? url : null;

    internal TabPage(BrowserWindow owner, App app, Tab tab, string profile, bool isPeek = false, bool popup = false,
        string? inheritedProfile = null)
    {
        this.owner = owner;
        this.app = app;
        this.popup = popup;
        Tab = tab;
        AttachPullRequestStatus();
        Profile = App.ProfileName(profile);
        IsPeek = isPeek;
        AttachSwipe();
        if (!IsPeek) Tab.SoundChanged += PlayerSoundChanged;
        runtimeProfile = inheritedProfile ?? (tab.Private ? "Private-" + tab.Id.ToString("N") : Profile);
        navigateWhenReady = !popup;
        pendingRestore = tab.ScrollX != 0 || tab.ScrollY != 0;
        control.AllowExternalDrop = false;
        control.DefaultBackgroundColor = Design.WebBackground(app.Prefs.Look);
        control.GotKeyboardFocus += (_, _) => this.owner.PageFocused(this);
        control.MouseDown += (_, _) => this.owner.PageFocused(this);
        control.PreviewMouseWheel += (_, args) =>
        {
            if (TryWheelZoom(args.Delta, Keyboard.Modifiers, args.StylusDevice is not null)) args.Handled = true;
            else if (TryGlide(args)) args.Handled = true;
        };
        container.Children.Add(control);
        notice.TextWrapping = TextWrapping.Wrap;
        notice.HorizontalAlignment = HorizontalAlignment.Center;
        notice.VerticalAlignment = VerticalAlignment.Center;
        notice.Padding = new Thickness(18);
        notice.Visibility = Visibility.Collapsed;
        Design.Use(notice, TextBlock.BackgroundProperty, "Ground");
        container.Children.Add(notice);
        if (!popup) control.Loaded += async (_, _) => await StartAsync();
    }

    internal Task StartAsync() => initialization ??= InitializeAsync();

    private async Task InitializeAsync()
    {
        try
        {
            if (disposed) return;
            owner.AttachForStartup(View);
            var options = app.Runtime.CreateCoreWebView2ControllerOptions();
            options.ProfileName = runtimeProfile;
            options.IsInPrivateModeEnabled = Tab.Private;
            await control.EnsureCoreWebView2Async(app.Runtime, options);
            if (disposed || Core is not { } core) return;
            core.Settings.AreHostObjectsAllowed = false;
            if (!Tab.Private) await owner.PrepareSharedSignInsAsync(Profile, runtimeProfile);
            if (disposed) return;
            core.Settings.IsWebMessageEnabled = true;
            core.Settings.AreBrowserAcceleratorKeysEnabled = false;
            await InstallLinkStatus(core);
            if (disposed) return;
            core.IsMuted = heldPeek || Tab.Muted;
            core.ContextMenuRequested += (_, args) => owner.AddBookmarkMenu(this, core, args);
            core.ContextMenuRequested += (_, args) => AddCleanLinkMenu(core, args);
            core.ContextMenuRequested += (_, args) => owner.AddAddressMenu(this, core, args);
            HookWebInspector(core);
            ObserveCaptivePortal(core);
            InstallTranslationMenu(core);
            await app.AttachScrollbars(core);
            if (disposed) return;
            await app.AttachWebTyping(core);
            if (disposed) return;
            await InstallStrongPasswordMenu(core);
            if (disposed) return;
            await InstallPasswordProof(core);
            if (disposed) return;
            await InstallMessageCodesAsync(core);
            if (disposed) return;
            await InstallSwipe(core);
            if (disposed) return;
            core.IsDocumentPlayingAudioChanged += (_, _) => { if (!disposed) Tab.PlayingAudio = core.IsDocumentPlayingAudio; };
            await InstallPlayer(core);
            if (disposed) return;
            if (!IsPeek) await InstallSleepGuard(core);
            if (disposed) return;
            if (!IsPeek) await InstallFloatObserver(core);
            if (disposed) return;
            core.IsMutedChanged += (_, _) => { if (!disposed) Tab.Muted = core.IsMuted; };
            RemoteMarkdown.Observe(this, core);
            ObserveZoom(core);
            core.NavigationStarting += NavigationStarting;
            core.NavigationCompleted += NavigationCompleted;
            core.FrameNavigationCompleted += (_, _) => { if (DuskShown) UpdateDuskFrames(); };
            core.ContentLoading += (_, args) =>
            {
                if (args.NavigationId == currentNavigationId && args.NavigationId != readingNavigation)
                {
                    readingNavigation = args.NavigationId;
                    SetReadingProgress(0);
                }
                if (!IsPeek) ForgetPlayer();
                else if (mainMedia is { } media) ClearMediaDocument(media);
                privacyNavigation.DocumentLoaded(args.NavigationId);
                StartKnownDusk();
                // WebView2 reports milestones for the main document and has no estimated progress value.
                if (DocumentLoad?.Navigation == args.NavigationId) SetDocumentLoad((args.NavigationId, .33));
            };
            core.DOMContentLoaded += (_, args) =>
            {
                if (DocumentLoad?.Navigation == args.NavigationId) SetDocumentLoad(null);
                owner.LittleNavigationCommitted(this);
                if (heldPeek) ApplyPeekHold();
                RefreshMediaSettings();
                RefreshInputSettings();
                appliedRules = null;
                _ = ApplyCustomFilters();
                UpdateWebCanvas();
                RefreshDusk(again: true);
            };
            core.SourceChanged += (_, args) =>
            {
                RefreshDeveloperMode();
                if (args.IsNewDocument)
                {
                    ResetDusk();
                    iconRevision++;
                    Favicon = null;
                    InvalidatePullRequestDocument();
                    Gesture.Clear();
                    pointerLocked = false;
                    if (Tab.Popups.Requests.Count == 0) return;
                    Tab.Popups.Committed();
                    owner.PageChanged(this);
                }
                else
                {
                    SyncAddress();
                    RefreshDusk(again: true);
                    UpdatePullRequestSource();
                    _ = ApplyCustomFilters();
                }
            };
            core.HistoryChanged += (_, _) => owner.PageChanged(this);
            core.DocumentTitleChanged += (_, _) =>
            {
                Tab.Title = Address.Clean(core.DocumentTitle);
                if (Tab.Title.Length == 0) Tab.Title = null;
                owner.PageChanged(this);
            };
            core.FaviconChanged += async (_, _) => await UpdateIcon();
            ObservePageTint(core);
            core.NewWindowRequested += NewWindowRequested;
            core.PermissionRequested += PermissionRequested;
            core.BasicAuthenticationRequested += (_, args) =>
            {
                if (ProxyWindows.IsProxyAuthentication(args.Uri)) { args.Cancel = true; return; }
                // A background resource on another server cannot put a sign-in
                // prompt over the foreground tab. WebView2 owns interactive auth.
                if (!visible && (!Uri.TryCreate(args.Uri, UriKind.Absolute, out var server) ||
                    !HTTPAuthentication.forPage((navigationSite ?? Source)?.IdnHost, server.IdnHost)))
                    args.Cancel = true;
            };
            core.DownloadStarting += DownloadStarting;
            core.WebMessageReceived += Message;
            core.WebMessageReceived += InputMessage;
            core.WindowCloseRequested += (_, _) => owner.PageAskedToClose(this);
            core.ContainsFullScreenElementChanged += (_, _) => owner.OnWebFullscreen(this, core.ContainsFullScreenElement);
            core.ProcessFailed += (_, args) =>
            {
                if (disposed) return;
                if (args.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited)
                {
                    if (!IsPeek) ForgetPlayer();
                    RendererExited(DateTimeOffset.UtcNow);
                }
                else if (args.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited)
                    Fail("The page stopped responding. Reload it to try again.");
            };
            core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
                CoreWebView2WebResourceRequestSourceKinds.All);
            core.WebResourceRequested += ResourceRequested;
            await privacyNavigation.ObserveTLS(core);
            if (disposed) return;
            await InstallWebMIDI(core);
            if (disposed) return;
            await UpdateDocumentScript();
            if (disposed) return;
            await InstallPageCustomizations();
            if (disposed) return;
            await InstallHiddenElements();
            if (disposed) return;
            ApplyPreferences(refreshScript: false);
            if (navigateWhenReady && Uri.TryCreate(Tab.Url, UriKind.Absolute, out var uri))
                Go(pending ?? uri);
            if (!visible) control.Visibility = Visibility.Hidden;
        }
        catch (Exception error) when (error is InvalidOperationException or ArgumentException or COMException)
        {
            if (!disposed)
                Fail("Search couldn't start this page. " + error.Message);
        }
        finally { owner.FinishStartup(View); }
    }

    // A site with an unstyled transparent canvas assumes white behind its black text.
    // Keep the frame colour for the initial empty view and internal surfaces.
    private void UpdateWebCanvas() => control.DefaultBackgroundColor =
        !SystemParameters.HighContrast && Source is { Scheme: "http" or "https" }
            ? owner.PagesOnGlass ? System.Drawing.Color.Transparent : System.Drawing.Color.White
            : Design.WebBackground(app.Prefs.Look);

    internal void ApplyPreferences(bool refreshScript = true)
    {
        if (!app.Prefs.ShowsReading) SetReadingProgress(0);
        RefreshWebMIDI();
        if (!app.Prefs.SiteNotifications && notificationPrompt) CancelPermission();
        if (Core is not { } core) return;
        RefreshPullRequestStatus();
        RefreshDeveloperMode();
        var prefs = app.Prefs;
        if (siteIconsEnabled != prefs.SiteIcons)
        {
            siteIconsEnabled = prefs.SiteIcons;
            iconRevision++;
            if (!siteIconsEnabled) Favicon = null;
            else if (!Loading && Source is { Scheme: "https" or "http" }) _ = UpdateIcon();
        }
        UpdateWebCanvas();
        core.Profile.PreferredColorScheme = prefs.Look switch
        {
            Look.Dark => CoreWebView2PreferredColorScheme.Dark,
            Look.Light => CoreWebView2PreferredColorScheme.Light,
            _ => CoreWebView2PreferredColorScheme.Auto
        };
        Tracking.Apply(core.Profile, prefs);
        RefreshDusk();
        core.Profile.IsPasswordAutosaveEnabled = !Tab.Private && prefs.SavePasswords;
        core.Profile.IsGeneralAutofillEnabled = !Tab.Private && prefs.NativeAutofill;
        core.Settings.AreDevToolsEnabled = prefs.EnableDeveloperTools;
        core.Settings.IsZoomControlEnabled = false;
        SetZoom();
        if (refreshScript)
        {
            UpdatePinMode();
            RefreshMediaSettings();
            RefreshInputSettings();
            _ = UpdateDocumentScript();
            _ = ApplyCustomFilters();
        }
        RefreshReader();
    }

    internal async Task UpdateDocumentScript()
    {
        if (Core is not { } core) return;
        var location = pending ?? navigationSite ?? Source;
        var privateHost = Tab.Private ? location?.IdnHost ?? "" : "";
        var privateSite = Tab.Private && location is not null ? owner.Site(this, location) : null;
        var config = PageScripts.DocumentStart(app.Prefs, app.Library(Profile), privateHost, privateSite, channel, IsPeek, Tab.Private);
        config += MediaDocumentStart(location);
        config += InputDocumentStart();
        config += WebMIDIDocumentStart();
        if (OffersStoreInstall) config += ExtensionStore.DocumentStart(channel);
        if (!IsPeek) config += PictureEvents() + WatchMediaKeys();
        if (config == currentScript) return;
        var revision = ++scriptRevision;
        try
        {
            var next = await core.AddScriptToExecuteOnDocumentCreatedAsync(config);
            if (disposed) return;
            if (revision != scriptRevision)
            {
                core.RemoveScriptToExecuteOnDocumentCreated(next);
                return;
            }
            if (script is not null) core.RemoveScriptToExecuteOnDocumentCreated(script);
            script = next;
            currentScript = config;
        }
        catch (Exception error) when (error is InvalidOperationException or COMException) { }
    }

    internal void SetVisible(bool show)
    {
        if (owner.PageFillsScreen(this)) show = true;
        if (visible && !show) Tab.LeftScreen = DateTimeOffset.UtcNow;
        visible = show;
        if (!show) ClearLinkDestination();
        if (!show) StopWheelGlide();
        if (show && !IsPeek) PutAwayPlayer();
        if (!show || owner.Active != Tab) ReleasePointer();
        if (!show || !IsPeek && owner.Active != Tab) CancelPermission();
        if (!show || !IsPeek && owner.Active != Tab) CancelPicker();
        if (show) UpdatePinMode();
        control.Visibility = show || owner.IsFloating(this) ? Visibility.Visible : Visibility.Hidden;
        if (show) WakeIfNeeded();
        if (show) RefreshReader();
    }

    internal void UpdatePinMode()
    {
        if (Core is not { } core) return;
        var mode = IsPeek || !Tab.IsPin ? "off" : app.Prefs.PinLinksOpenTabs ? "tab" : app.Prefs.PinsPeek ? "peek" : "off";
        var prefs = app.Prefs;
        var options = JsonSerializer.Serialize(new { type = "searchPinMode", mode, reading = prefs.ShowsReading,
            peek = prefs.PeekLinks, peekWindow = IsPeek, modifier = PageScripts.LinkModifier(prefs.PeekModifier),
            split = !IsPeek && prefs.AltClickSplits });
        if (options == pinMode) return;
        try
        {
            core.PostWebMessageAsJson(options);
            pinMode = options;
        }
        catch (Exception error) when (error is InvalidOperationException or COMException) { }
    }

    internal void FocusPage()
    {
        if (!disposed && control.IsVisible)
            _ = control.Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
            {
                if (!disposed && control.IsVisible && owner.IsActive && !owner.AddressEditorOpen && app.GlobalField == null &&
                    (IsPeek || owner.Active == Tab)) control.Focus();
            });
    }

    internal void Navigate(Uri url)
    {
        pending = url;
        navigateWhenReady = true;
        if (Core is not null && initialization?.IsCompletedSuccessfully == true) Go(url);
    }

    internal void AcceptFileDrop(bool enabled)
    {
        if (!disposed) control.AllowExternalDrop = enabled;
    }

    private void Go(Uri url)
    {
        if (Core is not { } core) return;
        notice.Visibility = Visibility.Collapsed;
        pending = PrepareHTTPSNavigation(Address.Reachable(url));
        core.Navigate(pending.AbsoluteUri);
    }

    private void NavigationStarting(object? sender, CoreWebView2NavigationStartingEventArgs args)
    {
        ClearLinkDestination();
        if (MailDraft.IsMailto(args.Uri))
        {
            args.Cancel = true;
            var raw = args.Uri;
            var initiated = args.IsUserInitiated;
            _ = owner.Dispatcher.BeginInvoke(() => owner.FollowEmailLink(raw, Tab, initiated));
            return;
        }
        if (!Uri.TryCreate(args.Uri, UriKind.Absolute, out var url) || !Address.IsWebContent(url))
        {
            if (url?.Scheme == "blob") return;
            args.Cancel = true;
            return;
        }
        if (url.IsFile && pending?.IsFile != true && Source?.IsFile != true)
        {
            args.Cancel = true;
            return;
        }
        if (RoutePinNavigation(url, args)) return;
        if (pending == null && !args.IsRedirected && !args.IsUserInitiated &&
            args.NavigationKind == CoreWebView2NavigationKind.NewDocument && owner.FollowsPeek(this, url))
        {
            args.Cancel = true;
            return;
        }
        TrackHTTPSNavigation(url, args);
        pending = null;
        inputRevision++;
        StopWheelGlide();
        if (url.IsFile && owner.InterceptMarkdown(this, url))
        {
            args.Cancel = true;
            return;
        }
        if (!IsPeek && currentNavigationId != 0 && !args.IsRedirected &&
            args.NavigationKind == CoreWebView2NavigationKind.NewDocument)
            owner.StartedNewPage(Tab);
        if (PopupGesture.LeavesDocument(url, Source, reload: false, method: null)) Gesture.Clear();
        CancelPermission();
        lastPreview = null;
        browserCapture = null;
        navigationSite = url;
        currentNavigationId = args.NavigationId;
        Loading = true;
        if (!args.IsRedirected && url.AbsoluteUri != Address.Blank)
            SetDocumentLoad((args.NavigationId, .08));
        StartPullRequestNavigation(args.NavigationId);
        CancelPicker();
        ResetReader();
        notice.Visibility = Visibility.Collapsed;
        owner.PageChanged(this);
    }

    private async void NavigationCompleted(object? sender, CoreWebView2NavigationCompletedEventArgs args)
    {
        if (disposed) return;
        if (pinLinkNavigation?.Id == args.NavigationId) pinLinkNavigation = null;
        if (args.NavigationId == currentNavigationId) Loading = false;
        if (DocumentLoad?.Navigation == args.NavigationId) SetDocumentLoad(null);
        if (!args.IsSuccess) CompletePullRequestNavigation(args.NavigationId, false);
        if (CompleteNetworkNavigation(args)) return;
        if (args.IsSuccess)
        {
            owner.LittleNavigationCommitted(this);
            SyncAddress();
            if (Favicon == null && args.NavigationId == currentNavigationId && Core?.FaviconUri is { Length: > 0 })
                _ = UpdateIcon();
            CompletePullRequestNavigation(args.NavigationId, true);
            pinMode = null;
            UpdatePinMode();
            if (app.Prefs.PreviewMarkdown && Source is { } source && args.HttpStatusCode is >= 200 and < 300)
                await RemoteMarkdown.Display(this, source, Design.IsDark(app.Prefs.Look), args.HttpStatusCode);
            if (disposed || args.NavigationId != currentNavigationId) return;
            SetZoom();
            owner.RecordVisit(this);
            if (!Tab.Private && !IsPeek && Profile == "Default" && app.Prefs.SaveHistory && Source is { Scheme: "https" } home)
                _ = LearnSiteSearch(home, args.NavigationId);
            if (pendingRestore)
            {
                pendingRestore = false;
                await Execute($"window.scrollTo({JsonSerializer.Serialize(Tab.ScrollX)}, {JsonSerializer.Serialize(Tab.ScrollY)})");
            }
        }
        else if (args.WebErrorStatus != CoreWebView2WebErrorStatus.OperationCanceled)
        {
            if (args.WebErrorStatus is CoreWebView2WebErrorStatus.ConnectionAborted or CoreWebView2WebErrorStatus.HostNameNotResolved)
                owner.Status("This page couldn't be reached.");
        }
        owner.PageChanged(this);
    }

    private void SetDocumentLoad((ulong Navigation, double Fraction)? progress)
    {
        if (DocumentLoad == progress) return;
        DocumentLoad = progress;
        owner.DocumentLoadingChanged(this);
    }

    private void SyncAddress()
    {
        if (Source is { } url && Address.IsWebContent(url))
        {
            Tab.Url = Address.WithoutCredentials(url).AbsoluteUri;
            owner.PageChanged(this);
        }
    }

    private void SetReadingProgress(double fraction)
    {
        if (ReadingProgress == fraction) return;
        ReadingProgress = fraction;
        ReadingProgressChanged?.Invoke();
    }

    private bool ShieldEnabled(Uri page) => !Shield.Paused(app.Prefs.PausedShieldSites, page.IdnHost) &&
        (owner.Site(this, page)?.BlockAds ?? app.Prefs.Shield);

    internal async Task ApplyCustomFilters()
    {
        if (Core is not { IsSuspended: false } || Source is not { Scheme: "http" or "https" } url) return;
        var rules = app.Prefs.UsesCustomFilters && ShieldEnabled(url) ? app.Filters.Rules : null;
        if (rules == appliedRules && (rules == null || filteredPage == url)) return;
        var selectors = rules?.Selectors(url) ?? [];
        filteredPage = url;
        appliedRules = rules;
        await Execute($$"""
            (() => {
              if (location.origin !== {{JsonSerializer.Serialize(url.GetLeftPart(UriPartial.Authority))}}) return;
              const next = document.adoptedStyleSheets.filter(sheet => !sheet.__searchCustomFilters);
              const selectors = {{JsonSerializer.Serialize(selectors)}};
              if (selectors.length) {
                const sheet = new CSSStyleSheet();
                sheet.__searchCustomFilters = true;
                for (const selector of selectors) {
                  try { sheet.insertRule(selector + '{display:none!important}', sheet.cssRules.length); } catch {}
                }
                next.push(sheet);
              }
              document.adoptedStyleSheets = next;
            })()
            """);
    }

    private void ResourceRequested(object? sender, CoreWebView2WebResourceRequestedEventArgs args)
    {
        if (disposed || !Uri.TryCreate(args.Request.Uri, UriKind.Absolute, out var uri) || uri.Scheme is not ("http" or "https"))
            return;
        PrivacyNavigation.ApplySignal(args.Request.Headers, app.Prefs.GlobalPrivacyControl || Tab.Private);
        // A shared or service worker can be routed through any view in its profile.
        // Its request has no relationship to this tab's first-party address.
        if (args.RequestedSourceKind != CoreWebView2WebResourceRequestSourceKinds.Document) return;
        if (privacyNavigation.Redirect(args, uri, app.Runtime, app.Prefs, Tab.Private)) return;
        ObserveDownloadRequest(args);
        var firstParty = navigationSite ?? Source;
        if (args.ResourceContext == CoreWebView2WebResourceContext.Document && uri == firstParty) return;
        if (firstParty is not { Scheme: "http" or "https" } || !ShieldEnabled(firstParty)) return;
        var blocked = Shield.Blocks(uri, firstParty);
        if (!blocked && app.Prefs.UsesCustomFilters)
        {
            var resource = args.ResourceContext switch
            {
                CoreWebView2WebResourceContext.Document => "subdocument",
                CoreWebView2WebResourceContext.XmlHttpRequest or CoreWebView2WebResourceContext.Fetch => "xhr",
                CoreWebView2WebResourceContext.Script => "script",
                CoreWebView2WebResourceContext.Image => "image",
                CoreWebView2WebResourceContext.Stylesheet => "stylesheet",
                CoreWebView2WebResourceContext.Media => "media",
                CoreWebView2WebResourceContext.Font => "font",
                CoreWebView2WebResourceContext.Ping => "ping",
                CoreWebView2WebResourceContext.Websocket => "websocket",
                _ => "other"
            };
            var decision = app.Filters.Rules.Evaluate(uri, firstParty, resource);
            if (decision.Response is { } response)
            {
                var bytes = System.Text.Encoding.UTF8.GetBytes(args.Request.Method == "HEAD" ? "" : response.Body);
                args.Response = app.Runtime.CreateWebResourceResponse(new MemoryStream(bytes, writable: false),
                    200, "OK", $"Content-Type: {response.Mime}\r\nCache-Control: no-store");
                return;
            }
            blocked = decision.Blocked;
        }
        if (blocked)
            args.Response = app.Runtime.CreateWebResourceResponse(null, 403, "Blocked by Search", "Cache-Control: no-store");
    }

    private async void NewWindowRequested(object? sender, CoreWebView2NewWindowRequestedEventArgs args)
    {
        args.Handled = true;
        if (MailDraft.IsMailto(args.Uri))
        {
            var raw = args.Uri;
            var initiated = args.IsUserInitiated;
            _ = owner.Dispatcher.BeginInvoke(() => owner.FollowEmailLink(raw, Tab, initiated));
            return;
        }
        if (!Uri.TryCreate(args.Uri, UriKind.Absolute, out var link) || link.Scheme is not ("http" or "https") &&
            link.AbsoluteUri != Address.Blank) return;
        if (app.Prefs.UsesCustomFilters && Source is { Scheme: "http" or "https" } page &&
            link.Scheme is "http" or "https" && ShieldEnabled(page) && app.Filters.Rules.Evaluate(link, page, "popup").Blocked)
            return;
        var frame = PopupSource(args);
        var now = PopupGesture.Now;
        // The script supplies modifiers and deduplication. Windows remains the
        // authority on whether a site actually received user activation.
        var clicked = args.IsUserInitiated && Gesture.Take(PopupGesture.Origin(frame), now,
            mainFrame: frame != null && FormRelay.SameOrigin(frame, Source));
        if (!clicked && Gesture.Spent(now)) return;
        var behind = clicked && Gesture.Behind;
        var allowed = Tab.Popups.Allows(app.Prefs, Source, frame);
        if (!allowed && (!args.IsUserInitiated && app.Prefs.BlockPopups ||
            clicked && Gesture.Pointer && !behind && Source is { Scheme: "https" or "http" } current &&
            ShieldEnabled(current) && PopUnders.Refuses(link, current, frame, Gesture.Link, args.WindowFeatures.HasSize)))
        {
            owner.RememberPopup(Tab, link);
            return;
        }
        // A scripted child from a pin needs the opener's controller and profile.
        var linkClick = clicked && Gesture.Link?.AbsoluteUri == link.AbsoluteUri;
        if (!IsPeek && args.IsUserInitiated && (!Tab.IsPin || linkClick) &&
            !args.WindowFeatures.HasSize && !args.WindowFeatures.HasPosition &&
            app.RouteLink(link, Tab, defer: true)) return;
        var small = !behind && app.Prefs.PopupWindows && args.WindowFeatures.HasSize;
        var pinPeek = !IsPeek && !owner.LittlePreview && Tab.IsPin && Tab == owner.Active && owner.FrontPeek == null &&
            args.IsUserInitiated && !behind && !(clicked && Gesture.Held) &&
            !args.WindowFeatures.HasSize && !args.WindowFeatures.HasPosition &&
            Peek.Route(link, Source, true, app.Prefs.PinsPeek, app.Prefs.PinLinksOpenTabs) == PinWay.Peek;

        // Only a matching link gesture can wait. A scripted child may need
        // its controller immediately for postMessage, form data or an opener.
        if (!IsPeek && !owner.LittlePreview && behind && app.Prefs.LazyTabs && owner.Active == Tab &&
            link.Scheme is "http" or "https" && linkClick &&
            !args.WindowFeatures.HasSize && !args.WindowFeatures.HasPosition)
        {
            Gesture.Opened(owner.OpenPageLink(Tab, link, false, controlClick: false).Id);
            return;
        }
        using var deferral = args.GetDeferral();
        try
        {
            var target = IsPeek || pinPeek ? owner.OpenPeekPopup(this, link, runtimeProfile) : owner.LittlePreview
                ? owner.OpenLittlePopup(this, link, runtimeProfile) : small
                    ? owner.OpenWebsitePopup(this, link, runtimeProfile, args.WindowFeatures.Width, args.WindowFeatures.Height)
                    : owner.OpenPopup(this, link, runtimeProfile, foreground: !behind);
            if (target == null) return;
            if (clicked) Gesture.Opened(target.Tab.Id);
            await target.StartAsync();
            if (!disposed && target.Core is { } popupCore)
                args.NewWindow = popupCore;
        }
        catch (Exception error) when (error is InvalidOperationException or COMException)
        {
            owner.Status("The pop-up couldn't be opened.");
        }
    }

    private static Uri? PopupSource(CoreWebView2NewWindowRequestedEventArgs args)
    {
        try
        {
            return Uri.TryCreate(args.OriginalSourceFrameInfo?.Source, UriKind.Absolute, out var frame) ? frame : null;
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or NotImplementedException)
        {
            return null;
        }
    }

    private void DownloadStarting(object? sender, CoreWebView2DownloadStartingEventArgs args)
    {
        args.Handled = true;
        app.Fetches.Start(owner, this, owner.SpaceFor(Tab), args);
    }

    internal bool ReleasePointer()
    {
        if (!pointerLocked) return false;
        pointerLocked = false;
        try { Core?.PostWebMessageAsJson("""{"type":"releasePointer"}"""); }
        catch (Exception error) when (error is COMException or InvalidOperationException) { }
        return true;
    }

    private void Message(object? sender, CoreWebView2WebMessageReceivedEventArgs args)
    {
        if (disposed || !Uri.TryCreate(args.Source, UriKind.Absolute, out var from) ||
            !FormRelay.SameOrigin(from, Source) ||
            args.WebMessageAsJson.Length > 8192) return;
        try
        {
            using var json = JsonDocument.Parse(args.WebMessageAsJson);
            var data = json.RootElement;
            if (data.ValueKind != JsonValueKind.Object || !data.TryGetProperty("channel", out var check) ||
                check.ValueKind != JsonValueKind.String || check.GetString() != channel ||
                !data.TryGetProperty("kind", out var kind) || kind.ValueKind != JsonValueKind.String ||
                !data.TryGetProperty("value", out var body) || body.ValueKind != JsonValueKind.String) return;
            var value = body.GetString()!;
            if (kind.GetString() == "readingProgress")
            {
                if (!IsPeek && app.Prefs.ShowsReading && from == Source &&
                    int.TryParse(value, System.Globalization.NumberStyles.None, System.Globalization.CultureInfo.InvariantCulture,
                        out var percent) && percent is >= 0 and <= 100)
                    SetReadingProgress(percent / 100d);
                return;
            }
            if (!IsPeek && kind.GetString() == "picture")
            {
                owner.Players.Picture(Tab.Id, value == "entered");
                app.MediaKeysSettingChanged();
                owner.RefreshPlayers();
                return;
            }
            if (kind.GetString() == "pointer")
            {
                pointerLocked = value == "held";
                if (!pointerLocked) return;
                var front = visible && owner.IsActive && !IsPeek && owner.Active == Tab;
                if (PointerLock.refusal(false, front, Gesture.Recent(PopupGesture.Now)) != null) ReleasePointer();
                else owner.Status("Press Esc to release the pointer.");
                return;
            }
            if (!visible) return;
            if (kind.GetString() == "storeAdd" && OffersStoreInstall && ExtensionStore.ListingId(Source, from) is { } id)
            {
                var storeOwner = owner;
                var navigation = currentNavigationId;
                // Leave the WebView2 callback before opening a modal confirmation.
                _ = storeOwner.Dispatcher.BeginInvoke(() => _ = storeOwner.InstallStoreExtension(this, id, navigation));
            }
            else if (kind.GetString() == "press" && PopupGestureRelay.Read(value) is { } press)
                Gesture.Record(PopupGesture.Origin(from), press.Kind, PopupGesture.Now, true,
                    press.Command, press.Shift, press.Mouse, press.Link);
            else if (kind.GetString() == "peek" && app.Prefs.PeekLinks &&
                Uri.TryCreate(value, UriKind.Absolute, out var link) && link.Scheme is "http" or "https" && link.UserInfo.Length == 0)
                owner.PeekLink(this, link);
            else if (kind.GetString() is "splitLink" or "followLink" && !IsPeek &&
                     Uri.TryCreate(value, UriKind.Absolute, out var beside) && beside.Scheme is "http" or "https" && beside.UserInfo.Length == 0)
            {
                if (Gesture.Claim(PopupGesture.Now) is not null) return;
                owner.FollowAltLink(Tab, beside);
            }
            else if (kind.GetString() is "controlLink" or "frontLink" && !IsPeek &&
                     Uri.TryCreate(value, UriKind.Absolute, out var opened) && opened.Scheme is "http" or "https" && opened.UserInfo.Length == 0)
            {
                if (Gesture.Claim(PopupGesture.Now) is not null) return;
                owner.FollowControlLink(Tab, opened, kind.GetString() == "frontLink");
            }
            else if (kind.GetString() == "pinLink" && !IsPeek && Tab.IsPin && Tab == owner.Active &&
                     Uri.TryCreate(value, UriKind.Absolute, out var pinned) && pinned.Scheme is "http" or "https" && pinned.UserInfo.Length == 0)
                pinLinkClick = (from, pinned, PopupGesture.Now);
        }
        catch (Exception error) when (error is JsonException or InvalidOperationException or COMException) { }
    }

    private async Task LearnSiteSearch(Uri page, ulong navigation)
    {
        var library = app.Library(Profile);
        var learned = library.LearnedSearches;
        if (!SiteSearch.CanDiscover(page, learned)) return;
        try
        {
            var json = await Execute("""
                document.querySelector('link[rel~="search"][type="application/opensearchdescription+xml"][href]')?.href ?? null
                """);
            if (disposed || navigation != currentNavigationId || json == null ||
                !Uri.TryCreate(JsonSerializer.Deserialize<string>(json), UriKind.Absolute, out var link)) return;
            var site = await SiteSearch.Discover(page, link, CancellationToken.None);
            if (site == null || disposed || navigation != currentNavigationId || app.IsExiting || !app.Prefs.SaveHistory ||
                learned != library.LearnedSearches) return;
            library.KeepSearch(site);
            app.Dirty();
        }
        catch (Exception error) when (error is JsonException or IOException or HttpRequestException or
            OperationCanceledException or UriFormatException) { }
    }

    internal async Task<string?> Execute(string code)
    {
        if (Core is not { } core) return null;
        try { return await core.ExecuteScriptAsync(code); }
        catch (Exception error) when (error is InvalidOperationException or COMException) { return null; }
    }

    internal bool TryWheelZoom(int delta, ModifierKeys modifiers, bool phased)
    {
        if (Core is null || BrowserWindow.WheelFactor(delta, modifiers, phased, app.Prefs.WheelZoom) is not { } factor)
            return false;
        ZoomBy(factor);
        return true;
    }

    internal void Back() { if (Core?.CanGoBack == true) Core.GoBack(); }
    internal void Forward() { if (Core?.CanGoForward == true) Core.GoForward(); }

    internal void RendererExited(DateTimeOffset now)
    {
        if (disposed) return;
        ResetPullRequestStatus();
        if (!rendererFailures.Another(now))
        {
            Fail("This page keeps stopping. Reload it to try again.");
            return;
        }
        var navigation = currentNavigationId;
        _ = owner.Dispatcher.BeginInvoke(() =>
        {
            if (disposed || rendererFailures.GaveUp || navigation != currentNavigationId) return;
            try { Core?.Reload(); }
            catch (Exception error) when (error is InvalidOperationException or COMException)
            {
                Fail("Search couldn't reload this page. Reload it to try again.");
            }
        });
    }

    internal async void Reload() => await ReloadWithDeveloperMode();

    internal async Task ReloadFromOrigin()
    {
        if (Core is not { } core) return;
        await UpdateDocumentScript();
        if (!disposed) await core.CallDevToolsProtocolMethodAsync("Page.reload", "{\"ignoreCache\":true}");
    }

    internal BitmapSource? PreviewImage => disposed || Tab.Private ? null : lastPreview;

    // A hidden or suspended composition controller may wait indefinitely for its next frame.
    // Copy the current composition surface while it is still attached to the visible pane.
    internal void RememberPreview(bool overview = false)
    {
        var groupPreview = Tab.GroupId.HasValue && app.Prefs.PinPreviews && app.Prefs.TabPreviews;
        if (!overview && !app.Prefs.Previews(Tab) && !groupPreview) return;
        var preview = CaptureVisiblePreview(520);
        if (preview != null && (IsPeek || HasPagePixels(preview)))
        {
            lastPreview = preview;
            // A capture started for the older frame can no longer publish
            // (Capture checks previous). A new request must not join it.
            browserCapture = null;
            return;
        }
        // A composition surface can briefly be blank during a tab change. Keep the
        // last frame for this document until the browser has a replacement.
        if (!IsPeek) _ = CaptureBrowserPreview();
    }

    private static bool HasPagePixels(BitmapSource frame)
    {
        // The WPF copy is Pbgra32. Sample a few scan lines without copying the entire bitmap.
        var pixels = new int[frame.PixelWidth];
        int? first = null;
        for (var i = 1; i <= 3; i++)
        {
            var line = new Int32Rect(0, frame.PixelHeight * i / 4, frame.PixelWidth, 1);
            frame.CopyPixels(line, pixels, pixels.Length * sizeof(int), 0);
            first ??= pixels[0];
            if (pixels.AsSpan().ContainsAnyExcept(first.Value)) return true;
        }
        return false;
    }

    internal Task CaptureBrowserPreview()
    {
        if (disposed || Tab.Private || !visible || !View.IsVisible || Loading || currentNavigationId == 0 ||
            Core is not { IsSuspended: false } core) return Task.CompletedTask;
        if (browserCapture is { IsCompleted: false }) return browserCapture;
        return browserCapture = Capture(core, currentNavigationId, Source, IsPeek, lastPreview);
    }

    private async Task Capture(CoreWebView2 core, ulong navigation, Uri? source, bool peek, BitmapSource? previous)
    {
        try
        {
            using var png = new MemoryStream();
            await core.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, png);
            if (disposed || IsPeek != peek || Tab.Private || currentNavigationId != navigation || Source != source ||
                !ReferenceEquals(previous, lastPreview) ||
                png.Length == 0) return;
            png.Position = 0;
            var image = new BitmapImage();
            image.BeginInit();
            image.StreamSource = png;
            image.DecodePixelWidth = 520;
            image.CacheOption = BitmapCacheOption.OnLoad;
            image.EndInit();
            image.Freeze();
            lastPreview = image;
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or IOException or
            NotSupportedException or ArgumentException) { }
    }

    private BitmapSource? CaptureVisiblePreview(int maxSide)
    {
        if (disposed || Tab.Private || !visible || Loading || Core is not { IsSuspended: false } ||
            control.ActualWidth < 1 || control.ActualHeight < 1) return null;
        try
        {
            var width = Math.Min(maxSide, (int)control.ActualWidth);
            var height = Math.Clamp((int)(width * control.ActualHeight / control.ActualWidth), 1, maxSide);
            var brush = new VisualBrush(control) { Stretch = Stretch.UniformToFill, AlignmentY = AlignmentY.Top };
            var drawing = new DrawingVisual();
            using (var context = drawing.RenderOpen())
                context.DrawRectangle(brush, null, new Rect(0, 0, width, height));
            var image = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
            image.Render(drawing);
            image.Freeze();
            return image;
        }
        catch (Exception error) when (error is InvalidOperationException or COMException or ArgumentException) { return null; }
    }

    internal async Task Screenshot(string file)
    {
        if (Core is not { } core) return;
        await using var target = File.Create(file);
        await core.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, target);
    }

    private async Task UpdateIcon()
    {
        if (!app.Prefs.SiteIcons || Core is not { } core) return;
        var revision = ++iconRevision;
        var generation = app.TileIcons.Generation(Profile);
        try
        {
            using var stream = await core.GetFaviconAsync(CoreWebView2FaviconImageFormat.Png);
            if (disposed || revision != iconRevision || !app.Prefs.SiteIcons || stream == null) return;
            // WPF exposes a temporary 1×1 image when decoding a non-seekable stream.
            // Publish the full favicon so its contrast and colour field are measured once from real pixels.
            using var png = new MemoryStream();
            await stream.CopyToAsync(png);
            if (disposed || revision != iconRevision || !app.Prefs.SiteIcons || png.Length == 0) return;
            png.Position = 0;
            Favicon = BitmapFrame.Create(png, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
            if (!Tab.Private && !IsPeek && generation == app.TileIcons.Generation(Profile))
                owner.CacheHomeIcon(this);
            owner.PageChanged(this);
        }
        catch (Exception error) when (error is IOException or ArgumentException or InvalidOperationException or
            NotSupportedException or FormatException or COMException) { }
    }

    private void Fail(string message)
    {
        ResetPullRequestStatus();
        Loading = false;
        SetDocumentLoad(null);
        notice.Text = message;
        notice.Visibility = Visibility.Visible;
        owner.PageChanged(this);
    }

    public void Dispose()
    {
        if (disposed) return;
        owner.ForgetFullScreen(this);
        ResetReader();
        DiscardTranslation();
        ReleaseWebInspector();
        ReleaseDeveloperLite();
        DetachSwipe();
        ResetWebMIDI();
        DetachPullRequestStatus();
        disposed = true;
        ClearLinkDestination();
        StopWheelGlide();
        if (!IsPeek)
        {
            Tab.SoundChanged -= PlayerSoundChanged;
            ForgetPlayer();
            mediaFrames.Clear();
        }
        owner.FinishStartup(View);
        CancelPermission();
        Tab.PlayingAudio = false;
        lastPreview = null;
        control.Dispose();
    }
}
