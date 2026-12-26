using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private WebsitePanel? websitePanel;

    private bool CanUseWebPanel => !closed && !Transient && !PrivateWindow && !little && Active is { Private: false };

    internal bool CanShowWebPanel(Tab tab) => CanUseWebPanel && !tab.Private &&
        browser.Space.Tabs.Contains(tab) && WebPanelSites.OpenAddress(tab.Url) != null;

    internal void ShowWebPanel(Tab tab)
    {
        if (CanShowWebPanel(tab) && WebPanelSites.OpenAddress(tab.Url) is { } address)
            ShowWebPanel(address);
    }

    internal bool CloseWebPanel()
    {
        if (websitePanel is not { } panel) return false;
        websitePanel = null;
        if (panel.View.Parent is Panel parent) parent.Children.Remove(panel.View);
        panel.Dispose();
        return true;
    }

    internal IReadOnlyList<(string, Action?)> WebPanelCommands()
    {
        if (!CanUseWebPanel) return websitePanel == null ? [] : [("Close Side Panel", () => CloseWebPanel())];

        var profile = CurrentProfile;
        var library = Library;
        var own = library.OwnPanelSites ?? [];
        Action InProfile(Action run) => () => { if (CanUseWebPanel && profile == CurrentProfile) run(); };
        void Open(string? url) { if (WebPanelSites.OpenAddress(url) is { } target) ShowWebPanel(target); }

        var commands = new List<(string, Action?)>
        {
            websitePanel == null
                ? ("Show Side Panel", InProfile(() => Open(WebPanelSites.OpenAddress(library.LastPanelSite)?.AbsoluteUri ??
                    WebPanelSites.Offered[0].Url)))
                : ("Close Side Panel", () => CloseWebPanel()),
            ("", null)
        };
        foreach (var site in WebPanelSites.Offered.Concat(own))
        {
            if (WebPanelSites.OpenAddress(site?.Url) is not { } target) continue;
            // WPF's menu treats underscores as access keys.
            var name = WebPanelSites.Name(site!.Name, target).Replace("_", "__", StringComparison.Ordinal);
            commands.Add((name, InProfile(() => ShowWebPanel(target))));
        }

        if (Active is { } tab && CanShowWebPanel(tab) && WebPanelSites.Keep(tab.Url, tab.Title, own) != null)
        {
            commands.Add(("", null));
            commands.Add(("Keep This Page in Side Panel", InProfile(() =>
            {
                if (Active != tab || !CanShowWebPanel(tab) ||
                    WebPanelSites.Keep(tab.Url, tab.Title, library.OwnPanelSites ?? []) is not { } kept) return;
                (library.OwnPanelSites ??= []).Add(kept);
                app.Dirty();
                Status("Saved in Side Panel");
            })));
        }
        if (websitePanel is { } panel)
        {
            var removal = own.FirstOrDefault(site => WebPanelSites.SameSite(WebPanelSites.OpenAddress(site?.Url), panel.Arrived)) ??
                own.FirstOrDefault(site => WebPanelSites.SameSite(WebPanelSites.OpenAddress(site?.Url), panel.First));
            if (removal != null)
                commands.Add(("Remove This Site from Side Panel", InProfile(() =>
                {
                    if (library.OwnPanelSites?.Remove(removal) == true) app.Dirty();
                })));
        }
        return commands;
    }

    private void ShowWebPanel(Uri address)
    {
        if (!CanUseWebPanel) return;
        if (websitePanel is { } existing && existing.Store == CurrentSignInStore &&
            WebPanelSites.SameSite(existing.Arrived ?? existing.First, address))
        {
            CloseWebPanel();
            return;
        }
        DismissOverlay();
        ClosePeek();
        CloseDownloadsPopup();
        CloseExtensionPanel();
        CloseWebPanel();
        libraryPanel = null;
        accessory.Children.Clear();
        accessory.Width = 0;
        var panel = websitePanel = new WebsitePanel(this, address, CurrentProfile);
        Library.LastPanelSite = address.AbsoluteUri;
        app.Dirty();
        DrawChrome();
        _ = panel.Start();
    }

    private void DockWebPanel(bool beforeToolbar)
    {
        if (websitePanel is not { } panel) return;
        if (panel.Store != CurrentSignInStore || Transient || PrivateWindow)
        {
            CloseWebPanel();
            return;
        }

        var presented = CanUseWebPanel && fullScreenPage == null;
        if (beforeToolbar) panel.SetPresented(presented);
        var beside = Prefs.PanelBeside && Prefs.Toolbar && !PaneToolbarsShown;
        if (!presented || beside != beforeToolbar) return;
        var onLeft = !top && Prefs.SidebarOnRight;
        var card = Prefs.DrawPageCard(top, barHidden, fullScreen);
        panel.Arrange(onLeft, card, beside, beside && Prefs.PanelToolbar);
        DockPanel.SetDock(panel.View, onLeft ? Dock.Left : Dock.Right);
        if (beside) page.Children.Add(panel.View);
        else cardBody.Children.Insert(cardBody.Children.Count - 1, panel.View);
    }

    private void OpenPanelLink(WebsitePanel panel, Uri address, bool promote = false)
    {
        if (panel != websitePanel || !CanUseWebPanel || panel.Store != CurrentSignInStore || fullScreenPage != null) return;
        if (promote) CloseWebPanel();
        OpenTab(address.AbsoluteUri);
    }

    private sealed class WebsitePanel : IDisposable
    {
        private readonly BrowserWindow owner;
        private readonly WebView2CompositionControl control = new() { AllowExternalDrop = false };
        private readonly DockPanel content = new();
        private readonly Border card = new();
        private readonly TextBlock notice = Design.Text("", "Ink");
        private readonly TextBlock site = Design.Text("", "Ink", 13);
        private readonly DockPanel heading = new();
        private readonly DockPanel toolbar = new();
        private readonly TextBox input = Design.Entry("Side panel address");
        private readonly Button back;
        private readonly Button forward;
        private readonly Button reload;
        private readonly Thumb grip = new() { Width = 5, Cursor = Cursors.SizeWE, Background = Brushes.Transparent };
        private readonly CrashCount failures = new();
        private bool disposed;
        private bool presented;
        private bool onLeft;
        private double? draggingWidth;
        private Uri? pending;
        private ulong navigation;
        private readonly PrivacyNavigation privacyNavigation = new();
        private string? documentScript;
        private bool? scriptSignal;
        private Task documentScriptUpdate = Task.CompletedTask;
        private long scriptRevision;

        internal DockPanel View { get; } = new();
        internal Uri First { get; }
        internal Uri? Arrived { get; private set; }
        internal string Profile { get; }
        internal string Store { get; }
        private CoreWebView2? Core => disposed ? null : control.CoreWebView2;

        internal WebsitePanel(BrowserWindow owner, Uri first, string profile)
        {
            this.owner = owner;
            First = first;
            Profile = profile;
            Store = owner.CurrentSignInStore;
            AutomationProperties.SetAutomationId(View, "WebsiteSidePanel");
            AutomationProperties.SetName(control, "Side panel website");
            AutomationProperties.SetAutomationId(heading, "WebsiteSidePanelHeading");
            AutomationProperties.SetAutomationId(toolbar, "WebsiteSidePanelToolbar");
            AutomationProperties.SetAutomationId(input, "WebsiteSidePanelAddress");
            AutomationProperties.SetName(grip, "Resize website side panel");

            site.FontWeight = FontWeights.SemiBold;
            site.TextTrimming = TextTrimming.CharacterEllipsis;
            site.VerticalAlignment = VerticalAlignment.Center;
            site.Margin = new Thickness(5, 0, 0, 0);
            Add(heading, Command("\uE8BB", "Close side panel", () => owner.CloseWebPanel()), Dock.Right);
            Add(heading, Command("\uE8A7", "Open side panel page in a tab", Promote), Dock.Right);
            heading.Children.Add(site);

            back = Command("\uE72B", "Side panel back", () => Run(core => { if (core.CanGoBack) core.GoBack(); }));
            forward = Command("\uE72A", "Side panel forward", () => Run(core => { if (core.CanGoForward) core.GoForward(); }));
            reload = Command("\uE72C", "Reload side panel", () => Run(core => core.Reload()));
            Add(toolbar, back, Dock.Left);
            Add(toolbar, forward, Dock.Left);
            Add(toolbar, reload, Dock.Left);
            Add(toolbar, Command("\uE8BB", "Close side panel", () => owner.CloseWebPanel()), Dock.Right);
            Add(toolbar, Command("\uE8A7", "Open side panel page in a tab", Promote), Dock.Right);
            input.Margin = new Thickness(3, 0, 3, 0);
            input.VerticalAlignment = VerticalAlignment.Center;
            input.HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden;
            input.GotKeyboardFocus += (_, _) => { input.Text = WebPanelSites.Editable(Arrived); input.SelectAll(); };
            input.LostKeyboardFocus += (_, _) => RefreshAddress();
            input.SizeChanged += (_, _) => ShowAddressEnd();
            input.PreviewKeyDown += (_, args) =>
            {
                if (args.Key != Key.Enter) return;
                args.Handled = true;
                if (WebPanelSites.Target(input.Text) is not { } target)
                {
                    owner.Status("Enter a website address for the Side Panel.");
                    return;
                }
                Navigate(target);
                control.Focus();
            };
            toolbar.Children.Add(input);

            var header = new Grid();
            header.Children.Add(heading);
            header.Children.Add(toolbar);
            var line = new Border { Child = header, BorderThickness = new Thickness(0, 0, 0, 1) };
            Design.Use(line, Border.BorderBrushProperty, "Hairline");
            Add(content, line, Dock.Top);
            var surface = new Grid();
            surface.Children.Add(control);
            notice.TextWrapping = TextWrapping.Wrap;
            notice.Margin = new Thickness(16);
            notice.VerticalAlignment = VerticalAlignment.Center;
            notice.HorizontalAlignment = HorizontalAlignment.Center;
            notice.Visibility = Visibility.Collapsed;
            Design.Use(notice, TextBlock.BackgroundProperty, "Ground");
            surface.Children.Add(notice);
            content.Children.Add(surface);
            card.Child = content;
            Design.Use(card, Border.BackgroundProperty, "Ground");
            Design.Use(card, Border.BorderBrushProperty, "Hairline");

            grip.DragStarted += (_, _) => draggingWidth = owner.Prefs.SidePanelWidth;
            grip.DragDelta += (_, args) =>
            {
                if (draggingWidth is not { } width) return;
                draggingWidth = WebPanelSites.KeptWidth(width + (onLeft ? args.HorizontalChange : -args.HorizontalChange));
                SizeToRoom();
            };
            grip.DragCompleted += (_, args) =>
            {
                if (!args.Canceled && draggingWidth is { } width) HoldWidth(width);
                draggingWidth = null;
                SizeToRoom();
            };
            grip.MouseDoubleClick += (_, args) => { args.Handled = true; HoldWidth(WebPanelSites.DefaultWidth); };
            View.Children.Add(grip);
            View.Children.Add(card);
            owner.page.SizeChanged += PageSizeChanged;
            RefreshAddress();
        }

        internal void Arrange(bool left, bool asCard, bool beside, bool withToolbar)
        {
            onLeft = left;
            DockPanel.SetDock(grip, left ? Dock.Right : Dock.Left);
            // Inside the page, the outer card already supplies the inset and clip.
            // A separate panel beside the toolbar needs its own matching edge.
            var separate = asCard && beside;
            var gutter = separate ? Design.CardGap : 0;
            card.Margin = new Thickness(left ? gutter : 0, gutter, left ? 0 : gutter, gutter);
            card.BorderThickness = separate ? new Thickness(1) : left ? new Thickness(0, 0, 1, 0) : new Thickness(1, 0, 0, 0);
            card.CornerRadius = new CornerRadius(separate ? Design.CardRadius : 0);
            toolbar.Height = heading.Height = beside ? Toolbar.RowHeight(owner.Prefs, owner.fullScreen, owner.barHidden, asCard) : 34;
            toolbar.Visibility = withToolbar ? Visibility.Visible : Visibility.Collapsed;
            heading.Visibility = withToolbar ? Visibility.Collapsed : Visibility.Visible;
            control.DefaultBackgroundColor = Design.WebBackground(owner.Prefs.Look);
            _ = UpdateDocumentScript();
            SizeToRoom();
        }

        internal void SetPresented(bool show)
        {
            if (presented == show) return;
            presented = show;
            Run(core => core.IsMuted = !show);
        }

        private static Button Command(string glyph, string label, Action run)
        {
            var button = Design.Button(Design.Icon(glyph), label, run);
            button.Padding = new Thickness(5, 2, 5, 2);
            button.VerticalAlignment = VerticalAlignment.Center;
            return button;
        }

        private static void Add(DockPanel parent, FrameworkElement child, Dock side)
        {
            DockPanel.SetDock(child, side);
            parent.Children.Add(child);
        }

        private void PageSizeChanged(object sender, SizeChangedEventArgs args) => SizeToRoom();

        private void SizeToRoom() => View.Width = WebPanelSites.VisibleWidth(draggingWidth ?? owner.Prefs.SidePanelWidth, owner.page.ActualWidth);

        private void HoldWidth(double width)
        {
            owner.Prefs.SidePanelWidth = WebPanelSites.KeptWidth(width);
            SizeToRoom();
            owner.app.Dirty();
        }

        internal async Task Start()
        {
            try
            {
                var app = owner.app;
                var options = app.Runtime.CreateCoreWebView2ControllerOptions();
                options.ProfileName = Store;
                await control.EnsureCoreWebView2Async(app.Runtime, options);
                if (Core is not { } core) return;

                core.Settings.AreHostObjectsAllowed = false;
                core.Settings.IsWebMessageEnabled = false;
                core.Settings.AreBrowserAcceleratorKeysEnabled = false;
                core.Settings.AreDevToolsEnabled = app.Prefs.EnableDeveloperTools;
                await app.AttachScrollbars(core);
                if (disposed) return;
                await app.AttachWebTyping(core);
                if (disposed) return;
                await WebMIDIWindows.HideNative(core);
                if (disposed) return;
                core.IsMuted = !presented;
                Tracking.Apply(core.Profile, app.Prefs);
                core.Profile.IsPasswordAutosaveEnabled = app.Prefs.SavePasswords;
                core.Profile.IsGeneralAutofillEnabled = app.Prefs.NativeAutofill;
                core.PermissionRequested += (_, args) =>
                {
                    args.SavesInProfile = false;
                    args.State = CoreWebView2PermissionState.Deny;
                };
                core.ScreenCaptureStarting += (_, args) => args.Cancel = true;
                core.DownloadStarting += (_, args) => { args.Cancel = true; args.Handled = true; };
                core.LaunchingExternalUriScheme += (_, args) => args.Cancel = true;
                core.BasicAuthenticationRequested += (_, args) =>
                {
                    if (ProxyWindows.IsProxyAuthentication(args.Uri)) { args.Cancel = true; return; }
                    if (!presented || pending?.IdnHost != WebPanelSites.OpenAddress(args.Uri)?.IdnHost)
                        args.Cancel = true;
                };
                core.NewWindowRequested += (_, args) =>
                {
                    args.Handled = true;
                    if (args.IsUserInitiated && WebPanelSites.OpenAddress(args.Uri) is { } address)
                        _ = owner.Dispatcher.BeginInvoke(() => owner.OpenPanelLink(this, address));
                };
                core.WindowCloseRequested += (_, _) =>
                {
                    _ = owner.Dispatcher.BeginInvoke(() => { if (owner.websitePanel == this) owner.CloseWebPanel(); });
                };
                core.NavigationStarting += NavigationStarting;
                core.ServerCertificateErrorDetected += (_, args) =>
                {
                    if (Uri.TryCreate(args.RequestUri, UriKind.Absolute, out var address))
                        privacyNavigation.CertificateError(address);
                };
                core.ContentLoading += (_, args) =>
                {
                    privacyNavigation.DocumentLoaded(args.NavigationId);
                    if (args.NavigationId == navigation && !args.IsErrorPage) CommitAddress(core);
                };
                core.SourceChanged += (_, args) => { if (!args.IsNewDocument && Arrived != null) CommitAddress(core); };
                core.HistoryChanged += (_, _) => RefreshAddress();
                core.DOMContentLoaded += (_, args) =>
                {
                    if (args.NavigationId == navigation && Arrived is { } address) _ = AddCustomCosmetics(core, address);
                };
                core.NavigationCompleted += (_, args) =>
                {
                    if (disposed || args.NavigationId != navigation) return;
                    var failure = args.IsSuccess ? NavigationFailure.Other : WindowsCaptivePortal.WebFailure(args.WebErrorStatus);
                    if (privacyNavigation.Complete(args.NavigationId, pending, args.HttpStatusCode, failure) is { } fallback)
                    {
                        Run(current => current.Navigate(fallback.AbsoluteUri));
                        return;
                    }
                    if (args.IsSuccess ||
                        args.WebErrorStatus == CoreWebView2WebErrorStatus.OperationCanceled) return;
                    Fail("Search couldn't load this website.");
                };
                core.ProcessFailed += (_, args) =>
                {
                    if (disposed || args.ProcessFailedKind != CoreWebView2ProcessFailedKind.RenderProcessExited) return;
                    if (failures.Another(DateTimeOffset.UtcNow)) Run(current => current.Reload());
                    else Fail("This website stopped responding.");
                };
                core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
                    CoreWebView2WebResourceRequestSourceKinds.All);
                core.WebResourceRequested += ResourceRequested;
                await privacyNavigation.ObserveTLS(core);
                if (disposed) return;
                await UpdateDocumentScript();
                if (!disposed) Navigate(First);
            }
            catch (Exception error) when (Unavailable(error))
            {
                if (!disposed) Fail("Search couldn't open this website in the Side Panel.");
            }
        }

        private void Navigate(Uri target) => Run(core =>
            core.Navigate(privacyNavigation.Prepare(Address.Reachable(target), owner.Prefs).AbsoluteUri));

        private Task UpdateDocumentScript()
        {
            if (Core is not { } core) return Task.CompletedTask;
            var signal = owner.Prefs.GlobalPrivacyControl;
            if (scriptSignal == signal) return documentScriptUpdate;
            scriptSignal = signal;
            var revision = ++scriptRevision;
            return documentScriptUpdate = ReplaceDocumentScript(core, revision);
        }

        private async Task ReplaceDocumentScript(CoreWebView2 core, long revision)
        {
            try
            {
                var next = await core.AddScriptToExecuteOnDocumentCreatedAsync(PageScripts.DocumentStart(
                    owner.Prefs, owner.app.Library(Profile), "", null, "", peekWindow: true));
                if (disposed) return;
                if (revision != scriptRevision)
                {
                    core.RemoveScriptToExecuteOnDocumentCreated(next);
                    return;
                }
                if (documentScript != null) core.RemoveScriptToExecuteOnDocumentCreated(documentScript);
                documentScript = next;
            }
            catch (Exception error) when (Unavailable(error))
            {
                if (revision == scriptRevision) scriptSignal = null;
            }
        }

        private void NavigationStarting(object? sender, CoreWebView2NavigationStartingEventArgs args)
        {
            if (disposed || !Uri.TryCreate(args.Uri, UriKind.Absolute, out var address) ||
                !WebPanelSites.Allowed(address) || address.UserInfo.Length != 0)
            {
                args.Cancel = true;
                return;
            }
            privacyNavigation.Starting(address, args.NavigationId, args.IsRedirected,
                args.NavigationKind == CoreWebView2NavigationKind.NewDocument);
            pending = address;
            navigation = args.NavigationId;
            notice.Visibility = Visibility.Collapsed;
        }

        private void ResourceRequested(object? sender, CoreWebView2WebResourceRequestedEventArgs args)
        {
            if (disposed || WebPanelSites.OpenAddress(args.Request.Uri) is not { } url) return;
            var prefs = owner.Prefs;
            PrivacyNavigation.ApplySignal(args.Request.Headers, prefs.GlobalPrivacyControl);
            if (args.RequestedSourceKind != CoreWebView2WebResourceRequestSourceKinds.Document) return;
            if (privacyNavigation.Redirect(args, url, owner.app.Runtime, prefs)) return;
            if ((pending ?? Arrived) is not { } firstParty || url == firstParty && args.ResourceContext == CoreWebView2WebResourceContext.Document ||
                !ShieldEnabled(firstParty)) return;
            var blocked = Shield.Blocks(url, firstParty);
            if (!blocked && prefs.UsesCustomFilters)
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
                var decision = owner.app.Filters.Rules.Evaluate(url, firstParty, resource);
                if (decision.Response is { } response)
                {
                    var bytes = Encoding.UTF8.GetBytes(args.Request.Method == "HEAD" ? "" : response.Body);
                    args.Response = owner.app.Runtime.CreateWebResourceResponse(new MemoryStream(bytes, writable: false),
                        200, "OK", $"Content-Type: {response.Mime}\r\nCache-Control: no-store");
                    return;
                }
                blocked = decision.Blocked;
            }
            if (blocked)
                args.Response = owner.app.Runtime.CreateWebResourceResponse(null, 403, "Blocked by Search", "Cache-Control: no-store");
        }

        private bool ShieldEnabled(Uri firstParty) => !Shield.Paused(owner.Prefs.PausedShieldSites, firstParty.IdnHost) &&
            (owner.app.Library(Profile).Sites.GetValueOrDefault(firstParty.IdnHost)?.BlockAds ?? owner.Prefs.Shield);

        private async Task AddCustomCosmetics(CoreWebView2 core, Uri address)
        {
            if (disposed || !owner.Prefs.UsesCustomFilters || !ShieldEnabled(address)) return;
            var selectors = owner.app.Filters.Rules.Selectors(address);
            if (selectors.Count == 0) return;
            try
            {
                await core.ExecuteScriptAsync($$"""
                    (() => {
                        if (location.href !== {{JsonSerializer.Serialize(address.AbsoluteUri)}}) return;
                        const sheet = new CSSStyleSheet();
                        for (const selector of {{JsonSerializer.Serialize(selectors)}}) {
                            try { sheet.insertRule(selector + '{display:none!important}', sheet.cssRules.length); } catch {}
                        }
                        document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
                    })()
                    """);
            }
            catch (Exception error) when (Unavailable(error)) { }
        }

        private void CommitAddress(CoreWebView2 core)
        {
            if (disposed || WebPanelSites.OpenAddress(core.Source) is not { } address) return;
            Arrived = address;
            RefreshAddress();
        }

        private void RefreshAddress()
        {
            if (disposed) return;
            back.IsEnabled = Core?.CanGoBack == true;
            forward.IsEnabled = Core?.CanGoForward == true;
            reload.IsEnabled = Core != null;
            site.Text = WebPanelSites.Label(Arrived);
            site.ToolTip = WebPanelSites.Editable(Arrived);
            if (input.IsKeyboardFocusWithin) return;
            input.Text = site.Text;
            input.ToolTip = site.ToolTip;
            ShowAddressEnd();
        }

        private void ShowAddressEnd()
        {
            if (!input.IsKeyboardFocusWithin) input.ScrollToHorizontalOffset(double.MaxValue);
        }

        private void Promote() => owner.OpenPanelLink(this, Arrived ?? First, promote: true);

        private void Run(Action<CoreWebView2> run)
        {
            if (Core is not { } core) return;
            try { run(core); }
            catch (Exception error) when (Unavailable(error)) { if (!disposed) Fail("This website is unavailable."); }
        }

        private void Fail(string message)
        {
            notice.Text = message;
            notice.Visibility = Visibility.Visible;
        }

        private static bool Unavailable(Exception error) => error is InvalidOperationException or ArgumentException or
            COMException or NotImplementedException;

        public void Dispose()
        {
            if (disposed) return;
            disposed = true;
            owner.page.SizeChanged -= PageSizeChanged;
            control.Dispose();
        }
    }
}
