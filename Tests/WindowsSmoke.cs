using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Interop;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    // WPF resolves Keyboard.Modifiers from the thread's input state even for
    // synthetic routed events. Scope it to the synchronous test dispatch only.
    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool GetKeyboardState([Out] byte[] keys);
    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SetKeyboardState(byte[] keys);

    private static void PlainInput(Action dispatch)
    {
        if (Keyboard.Modifiers == ModifierKeys.None) { dispatch(); return; }
        var state = new byte[256];
        if (!GetKeyboardState(state)) throw new System.ComponentModel.Win32Exception();
        var plain = (byte[])state.Clone();
        foreach (var key in new[] { Key.LeftShift, Key.RightShift, Key.LeftCtrl, Key.RightCtrl,
            Key.LeftAlt, Key.RightAlt, Key.LWin, Key.RWin })
            plain[KeyInterop.VirtualKeyFromKey(key)] = 0;
        plain[0x10] = plain[0x11] = plain[0x12] = 0; // VK_SHIFT, VK_CONTROL, VK_MENU
        if (!SetKeyboardState(plain)) throw new System.ComponentModel.Win32Exception();
        try { dispatch(); }
        finally
        {
            if (!SetKeyboardState(state)) throw new System.ComponentModel.Win32Exception();
        }
    }

    internal static async Task Run(App app)
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(7));
        var port = ((IPEndPoint)listener.LocalEndpoint).Port;
        var baseUrl = $"http://127.0.0.1:{port}";
        var server = Serve(listener, timeout.Token);
        var window = app.OpenWindow();
        try
        {
            await ExerciseWelcome(app, window, timeout.Token);
            app.Prefs.DownloadFolder = Directory.CreateDirectory(Path.Combine(app.DataPath, "downloads")).FullName;
            using (var trayMenu = app.CreateTrayMenu())
            {
                var settings = trayMenu.Items.Cast<System.Windows.Forms.ToolStripItem>().Single(item => item.Text == "Settings");
                settings.PerformClick();
            }
            Check(window.Active?.Url == Address.Settings, "Tray Settings opens an internal tab.");
            await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle, timeout.Token);
            Check(VisualChildren(window).OfType<WpfSettings>().Single().IsVisible, "Settings is hosted in the browser page.");
            Check((await window.BrowserProfile().WaitAsync(timeout.Token))?.ProfileName == "Default",
                "The Settings tab can access its WebView2 profile before a website has been opened.");
            Check(window.Capture().Spaces.SelectMany(space => space.Tabs).All(tab => tab.Url != Address.Settings),
                "Settings is excluded from session capture.");
            app.Prefs.Look = Look.Dark;
            window.RefreshPreferences();
            await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle, timeout.Token);
            SaveSettingsFrame(window, Path.Combine(app.DataPath, "settings.png"));
            app.Prefs.Look = Look.System;
            window.RefreshPreferences();
            await ExerciseFold(window, app, timeout.Token);
            await ExerciseQuitConfirmation(app, window, timeout.Token);
            await ExerciseNarrowStrip(app, timeout.Token);
            await ExerciseSettingsSwitcher(app, timeout.Token);
            await ExercisePlayerRows(app, baseUrl, timeout.Token);
            await ExerciseHistory(app, baseUrl, timeout.Token);
            CheckTypography();
            CheckCapsuleRendering();
            await ExercisePicker(timeout.Token);
            await ExerciseHistoryVisuals(app, baseUrl, timeout.Token);
            await ExerciseHistoryRefresh(app, baseUrl, timeout.Token);
            await ExerciseBookmarkNativeMenu(app, baseUrl, timeout.Token);
            await ExerciseHistoryCache(app, baseUrl, timeout.Token);
            await ExerciseSleepActivity(app, baseUrl, timeout.Token);
            await ExerciseTabCommands(app, baseUrl, timeout.Token);
            await ExerciseTabReadingProgress(app, baseUrl, timeout.Token);
            await ExerciseTabHistory(app, baseUrl, timeout.Token);
            await ExerciseTabShare(app, baseUrl, timeout.Token);
            await ExerciseShortcutHints(app, timeout.Token);
            await ExerciseBookmarkBar(app, baseUrl, timeout.Token);
            await ExerciseBookmarksVisuals(app, baseUrl, timeout.Token);
            await ExerciseHomeTiles(app, baseUrl, timeout.Token);
            await ExerciseFaviconMemory(app, baseUrl, timeout.Token);
            await ExerciseSidebarVisuals(app, timeout.Token);
            await ExerciseColumnDrag(app, timeout.Token);
            await ExerciseTabBar(app, timeout.Token);
            await ExerciseNavigationReload(app, baseUrl, timeout.Token);
            await ExerciseLoadingLine(app, baseUrl, timeout.Token);
            await ExercisePinSleepAppearance(app, baseUrl, timeout.Token);
            await ExerciseTabCloseParity(app, baseUrl, timeout.Token);
            await ExerciseWindowCorners(app, timeout.Token);
            await ExerciseFolderHeadings(app, timeout.Token);
            ExerciseCardEdge();
            ExerciseSymbols();
            ExerciseSiteCardControls();
            ExerciseWelcomeImportFixtures();
            ExerciseRestingLights();
            await ExerciseSettingsScroll(app, timeout.Token);
            await ExerciseSettingsParity(app, timeout.Token);
            await ExerciseExtensionStore(app, timeout.Token);
            await ExerciseSearchMenus(window, timeout.Token);
            await ExerciseMotionSettings(app, timeout.Token);
            await ExerciseGlassSettings(app, timeout.Token);
            await ExerciseGlass(app, baseUrl, timeout.Token);
            await ExerciseTabsSettings(app, timeout.Token);
            await ExerciseAtRest(app, baseUrl, timeout.Token);
            await ExerciseConsumerPrivacy(app, timeout.Token);
            await ExerciseThemesPage(app, timeout.Token);
            await ExerciseAltClick(app, baseUrl, timeout.Token);
            await ExerciseOpenedBehind(app, baseUrl, timeout.Token);
            await ExerciseFoldedColumn(app, baseUrl, timeout.Token);
            await ExercisePeekStacks(app, baseUrl, timeout.Token);
            await ExercisePeekCards(app, baseUrl, timeout.Token);
            await ExerciseWebmail(app, window, timeout.Token);
            await ExerciseFind(window, baseUrl, timeout.Token);
            await ExerciseFindBar(window, baseUrl, timeout.Token);
            await ExercisePageCapture(app, baseUrl, timeout.Token);
            await ExerciseFullScreen(app, baseUrl, timeout.Token);
            await ExerciseFullScreenHelm(app, timeout.Token);
            await ExerciseMenuBarOverPage(app, baseUrl, timeout.Token);
            await ExerciseSplitControls(app, baseUrl, timeout.Token);
            await ExerciseSplitResize(app, baseUrl, timeout.Token);
            await ExerciseTabSleep(app, baseUrl, timeout.Token);
            await ExerciseDusk(app, baseUrl, timeout.Token);
            await ExerciseReader(app, baseUrl, timeout.Token);
            await ExerciseReaderControls(app, baseUrl, timeout.Token);
            await ExerciseHideElements(app, baseUrl, timeout.Token);
            await ExerciseFloatingVideo(app, baseUrl, timeout.Token);
            await ExerciseFloatControls(app, baseUrl, timeout.Token);
            await ExerciseToolbarColours(app, baseUrl, timeout.Token);
            await ExerciseSpacesSpread(app, baseUrl, timeout.Token);
            await ExerciseWebPanel(app, baseUrl, timeout.Token);
            await ExerciseTranslate(app, baseUrl, timeout.Token);
            await ExerciseChromeScrollbars(app, timeout.Token);
            await ExerciseScrollbars(app, baseUrl, timeout.Token);
            await ExerciseTidyTitles(app, baseUrl, timeout.Token);
            await ExercisePullRequestStatus(app, timeout.Token);
            await ExerciseSwipe(app, baseUrl, timeout.Token);
            await ExerciseOpenedIconPills(app, baseUrl, timeout.Token);
            await ExerciseDeveloperMode(app, baseUrl, timeout.Token);
            await ExerciseOneWindow(app, baseUrl, timeout.Token);
            await ExercisePinlessWindow(app, baseUrl, timeout.Token);
            await ExerciseTabDrag(app, baseUrl, timeout.Token);
            await ExerciseTwins(app, baseUrl, timeout.Token);
            await ExerciseProxy(timeout.Token);
            await ExerciseFolderSync(app, baseUrl, timeout.Token);
            CaptivePortalWindowsTests.Run();
            await ExerciseFrameRate(app, baseUrl, timeout.Token);
            await ExerciseSitePanelFrameRate(app, baseUrl, timeout.Token);
            await ExerciseWebInspector(app, baseUrl, timeout.Token);
            await ExerciseDeveloperLite(app, baseUrl, timeout.Token);
            await ExerciseExtensionSiteAccess(app, baseUrl, timeout.Token);
            await ExerciseUpdater();
            await ExerciseWebTyping(app, baseUrl, timeout.Token);
            await ExerciseStrongPasswords(app, timeout.Token);
            await ExerciseSignInSettings(app, timeout.Token);
            await ExercisePasswordProof(app, timeout.Token);
            await ExerciseMessageCodes(app, baseUrl, timeout.Token);
            await ExerciseSharedSignIns(app, baseUrl, timeout.Token);
            await ExerciseSharedSignInsSettings(app, timeout.Token);
            await ExerciseAgentBanner(app, timeout.Token);
            await ExerciseAgentBridge(app, timeout.Token);
            await ExerciseLocalAutomation(app, timeout.Token);
            await ExerciseWebMIDI(app, baseUrl, timeout.Token);
            await CheckOptInSettings(timeout.Token);
            await ExerciseWhatsNew(app, baseUrl, timeout.Token);
            await ExerciseSiteStyles(app, baseUrl, timeout.Token);
            await ExerciseUserScripts(app, baseUrl, timeout.Token);
            await ExerciseTabWheel(app, timeout.Token);
            await ExerciseWebsitePopups(app, baseUrl, timeout.Token);
            await ExercisePopupGestures(app, baseUrl, timeout.Token);
            await ExercisePermissionList(window, app, timeout.Token);

            var normal = window.OpenTab(baseUrl + "/regular");
            var normalPage = window.GetPage(normal);
            await WaitFor(normalPage, "/regular", timeout.Token);
            Check(await normalPage.Execute("document.title") == "\"Search Windows test\"", "WebView2 returns the loaded page title.");
            await ExerciseRendererRecovery(normalPage, timeout.Token);
            await normalPage.Execute("document.cookie='regular=1; Path=/'");
            Check((await normalPage.Execute("document.cookie"))?.Contains("regular=1") == true, "The regular profile stores its cookie.");
            Check(await normalPage.Execute("getComputedStyle(document.querySelector('.adsbygoogle')).display") == "\"none\"",
                "The shipped cosmetic blocker applies at document start.");
            await ExerciseWheelZoom(window, normalPage, app, timeout.Token);
            await ExercisePageZoom(window, normalPage, app, baseUrl, timeout.Token);
            await CheckManualScrollRestoration(normalPage);
            await ExerciseTracking(app, window, baseUrl, timeout.Token);
            await ExercisePageInput(window, baseUrl, timeout.Token);

            var profile = await window.BrowserProfile().WaitAsync(timeout.Token);
            Check(profile?.ProfileName == "Default", "Profile settings reuse the regular page's WebView2 profile.");
            await ExerciseExtensionPopup(app, window, profile!, timeout.Token);

            await ExerciseDownloads(window, normalPage, app, baseUrl, timeout.Token);
            await ExerciseDownloadsVisuals(app, timeout.Token);

            var privateTab = window.OpenTab(baseUrl + "/private", isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await WaitFor(privatePage, "/private", timeout.Token);
            Check(privatePage.Core?.Profile.IsInPrivateModeEnabled == true, "The private tab uses an InPrivate WebView2 profile.");
            await privatePage.CaptureBrowserPreview().WaitAsync(timeout.Token);
            Check(privatePage.PreviewImage is null &&
                !VisualChildren(window.PreviewCard(privateTab)).OfType<Image>().Any(),
                "A private page is never pictured in a hover card.");
            Check(await privatePage.Execute("document.cookie") == "\"\"", "The InPrivate tab cannot see the regular cookie.");
            await privatePage.Execute("document.cookie='private=1; Path=/'");
            await CheckPrivateDownload(window, privatePage, app, baseUrl, timeout.Token);
            Check(window.Capture().Spaces.SelectMany(space => space.Tabs).All(tab => tab.Id != privateTab.Id),
                "Session capture excludes the private tab.");

            var nextPrivate = window.OpenTab(baseUrl + "/another-private", isPrivate: true);
            var nextPrivatePage = window.GetPage(nextPrivate);
            await WaitFor(nextPrivatePage, "/another-private", timeout.Token);
            Check(await nextPrivatePage.Execute("document.cookie") == "\"\"", "Private tabs have separate cookie jars.");

            window.Select(normal);
            Check(await normalPage.Execute("document.cookie") == "\"regular=1\"", "Returning to the first tab preserves its session.");
            app.Prefs.Sidebar = SidebarState.Icons;
            window.RefreshPreferences();
            Check(CaptionOrientation(window) == Orientation.Vertical, "Caption buttons stack in the icons-only sidebar.");
            app.Prefs.Layout = TabLayout.AcrossTop;
            window.RefreshPreferences();
            await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle, timeout.Token);
            Check(CaptionOrientation(window) == Orientation.Horizontal, "Caption buttons are horizontal across the top.");
            if (OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000))
            {
                var button = VisualChildren(window).OfType<Button>().Single(item => AutomationProperties.GetName(item) == "Maximize");
                var point = button.PointToScreen(new Point(button.ActualWidth / 2, button.ActualHeight / 2));
                var encoded = unchecked((int)((ushort)(short)point.X | (uint)(ushort)(short)point.Y << 16));
                var hwnd = new WindowInteropHelper(window).Handle;
                Check(SendMessage(hwnd, 0x0084, IntPtr.Zero, new IntPtr(encoded)).ToInt64() == 9,
                    "Windows sees the maximize glyph as a native caption button for Snap Layouts.");
            }
            app.Prefs.Layout = TabLayout.Sidebar;
            app.Prefs.Sidebar = SidebarState.Full;
            window.RefreshPreferences();
            Check(await normalPage.Execute("document.querySelector('h1').textContent") == "\"Local test page\"",
                "The page remains available after changing tab placement and folding.");

            await normalPage.Screenshot(Path.Combine(app.DataPath, "page.png"));
            Check(new FileInfo(Path.Combine(app.DataPath, "page.png")).Length > 0, "WebView2 captured a PNG.");
            await normalPage.ToggleReader();
            Check(await normalPage.Execute("Boolean(document.getElementById('office-reader'))") == "true",
                "The v1.0.30 reading script renders the article in the native page.");
            await CheckMarkdown(window, app, timeout.Token);
            var remote = window.OpenTab(baseUrl + "/remote.md");
            var remotePage = window.GetPage(remote);
            await WaitFor(remotePage, "/remote.md", timeout.Token);
            while (await remotePage.Execute("document.querySelector('main > h1')?.textContent") != "\"Remote note\"")
                await Task.Delay(60, timeout.Token);
            Check(remote.Url == baseUrl + "/remote.md", "Remote Markdown remains at its original web address.");
            await ExerciseMarkdownRouting(window, baseUrl, timeout.Token);
            await ExerciseVideoKeys(app, baseUrl, timeout.Token);
            window.SubmitAddress("preferences", forceSearch: false);
            Check(window.Active?.Url == Address.Settings, "A complete address alias opens Search settings.");
            Check(!window.SubmitAlternateSearch("settings"), "Shift+Enter falls through when its alternate engine is disabled.");
            app.Prefs.AlternateSearchEngine = new SearchEngine("Fixture", baseUrl + "/alternate?q=%s");
            Check(window.SubmitAlternateSearch("settings & example.test"), "Shift+Enter sends the literal query to its configured engine.");
            Check(window.Active?.Url == baseUrl + "/alternate?q=settings%20%26%20example.test",
                "The alternate engine receives a correctly encoded query instead of an address alias.");
            await WaitFor(window.GetPage(window.Active!), "/alternate?q=settings%20%26%20example.test", timeout.Token);
            await ExerciseSpaces(window, app, baseUrl, timeout.Token);
            await ExercisePins(window, app, baseUrl, timeout.Token);
            await ExercisePreviewCards(window, app, baseUrl, timeout.Token);
            await ExerciseFeed(window, baseUrl, timeout.Token);
            await ExerciseTabPlacement(window, app, baseUrl, timeout.Token);
            await ExerciseSwitcherVisuals(window, app, baseUrl, timeout.Token);
            await ExerciseFilters(window, app, baseUrl, timeout.Token);
            await ExercisePrivateWindow(window, app, baseUrl, timeout.Token);
            await ExerciseSpaceRoutes(window, app, baseUrl, timeout.Token);
            await ExerciseLinkChooser(window, app, baseUrl, timeout.Token);
            await ExerciseRoutingVisuals(window, app, baseUrl, timeout.Token);
            await ExerciseFloatingAddress(window, app, timeout.Token);
            await ExerciseAddressLineLaunch(window, app, baseUrl, timeout.Token);
            await ExerciseAddressFieldVisuals(window, app, baseUrl, timeout.Token);
            await ExerciseSuggestedPlaces(window, app, baseUrl, timeout.Token);
            await ExerciseLittleWindows(window, app, baseUrl, timeout.Token);
            await ExerciseLittleWindowInteractions(window, app, baseUrl, timeout.Token);
            await ExerciseLauncher(window, app, baseUrl, timeout.Token);
            await ExerciseLauncherVisuals(window, app, baseUrl, timeout.Token);
            File.WriteAllText(Path.Combine(app.DataPath, "smoke-test.txt"), "PASS first-run Welcome, skippable setup, profile import, layout choices and tray replay.\n" +
                "PASS native sidebar, resize grip, fresh footer, site icons, page card, address glow and field geometry.\n" +
                "PASS chrome fonts, rounded controls, dropdown selection, keyboard navigation and native overlay scrollbars.\n" +
                "PASS Settings search, keyboard reassignment, quit confirmation, advanced panels, privacy signals and cache clearing.\n" +
                "PASS space transfer, gradients, space buttons, shared pins and profiles.\n" +
                "PASS website pop-ups, profile isolation, origin exceptions, permission cancellation and sizing.\n" +
                "PASS narrow sidebar, icon close buttons, extension pins, action popup sizing and docked panels.\n" +
                "PASS profile history, tab and window recovery, inline rename, media playback and Spotify row layouts.\n" +
                "PASS pin shortcuts, live page retention, trusted link clicks and closing pinned pages.\n" +
                "PASS folded folder choices, unread counts, private and sleeping WebView2 previews.\n" +
                "PASS tab and pin speaker buttons in both layouts.\n" +
                "PASS grouped tab recovery, recent windows, inline renaming and address ownership.\n" +
                "PASS bookmark overflow, folders, sidebar placement, private tabs and split views.\n" +
                "PASS Glass settings, material changes, page backgrounds and frame restoration.\n" +
                "PASS history selection and navigation, local Markdown editing and remote Markdown routing.\n" +
                "PASS Home sites, private icon isolation, themes and background placement.\n" +
                "PASS keyboard navigation, wheel scrolling, link modifiers and live peek stacks.\n" +
                "PASS background link notices, lazy loading, status cards, split pane toolbars, CSS and page scripts.\n" +
                "PASS folded overlays, reader controls, tab sleep, archiving, page drafts and element hiding.\n" +
                "PASS floating video, page-colour toolbars, space overview, website panel and translation controls.\n" +
                "PASS native and page scrollbars, local tab titles and GitHub pull request badges.\n" +
                "PASS history swipe controls, folded tab pills, local developer mode, docked inspector and standalone F12 DevTools.\n" +
                "PASS page Find and mail routing with simulated delivery.\n" +
                "PASS capture selection and PNG output, private tracking settings, clearing cookies and external link choices.\n" +
                "PASS visited tabs, number hints, Ctrl+Tab, browser and video fullscreen, page and frame zoom.\n" +
                "PASS WebView2 media controls, autoplay, keyboard seeking and simulated Spotify playback.\n" +
                "PASS feed discovery, cookie isolation, folding, offline cache and opening posts.\n" +
                "PASS grouped Ctrl-click, Ctrl+T draft retention, blank reuse and Escape loading behavior.\n" +
                  "PASS custom ad filters, local XHR responses, exceptions, Shield pauses and live CSS updates.\n" +
                  "PASS private windows, profile routing, saved session exclusion and Ctrl+L draft transfer.\n" +
                  "PASS Ctrl+S manual folding and floating address field placement beside both sidebar positions.\n" +
                  "PASS space routing across profiles, external defaults, private exclusions and real link clicks.\n" +
                  "PASS independent floating Ctrl+L and click settings, Ctrl+T draft recovery and separate tab submission.\n" +
                  "PASS Unicode address copying, recent places, bookmark order, open tabs, completions and Enter selection.\n" +
                  "PASS external links, little window sizing, tab reuse, Ctrl+O and Escape.\n" +
                  "PASS Win32 hotkey registration, global address field, foreground behavior, Shift+Enter and little window launch.\n" +
                "PASS Dusk automatic and forced colours, native dark pages, nested content, pause and private overrides.\n" +
                "PASS separate space sign-ins, selective cookie sharing and sign-out, saved login proof, verification codes and agent consent over stdio.\n" +
                "PASS tray Settings, native captions, WebView2 navigation, wheel zoom, manual scroll restoration, ad hiding, download presentation, duplicate protection, pause/resume, private transfers, screenshot watching, unpacked extensions, private cookies, session privacy, reading mode, Markdown, and address commands.");
        }
        finally
        {
            await timeout.CancelAsync();
            try { await server; }
            catch (OperationCanceledException) { }
            window.CloseRequested();
        }
        app.Shutdown();
    }

    private static async Task ExerciseRendererRecovery(TabPage page, CancellationToken token)
    {
        var start = DateTimeOffset.UtcNow;
        for (var n = 0; n < 3; n++)
        {
            await page.Execute("window.recoverySentinel = 1");
            page.RendererExited(start.AddSeconds(5 * n));
            if (n == 2) break;
            while (await page.Execute("window.recoverySentinel") == "1") await Task.Delay(20, token);
            await WaitFor(page, "/regular", token);
        }
        Check(VisualChildren(page.View).OfType<TextBlock>().Any(label => label.IsVisible &&
            label.Text.Contains("keeps stopping")) && await page.Execute("window.recoverySentinel") == "1",
            "The third renderer failure waits for a manual reload.");
        page.Reload();
        while (await page.Execute("window.recoverySentinel") == "1") await Task.Delay(20, token);
        await WaitFor(page, "/regular", token);
    }

    private static async Task WaitFor(TabPage page, string path, CancellationToken token)
    {
        await page.StartAsync().WaitAsync(token);
        if (page.Core is not { } core) throw new InvalidOperationException("WebView2 failed to initialize.");
        while (page.Loading || !core.Source.EndsWith(path, StringComparison.Ordinal) ||
               await page.Execute("document.readyState") != "\"complete\"")
            await Task.Delay(60, token);
    }

    private static void Check(bool success, string behavior)
    {
        if (!success) throw new InvalidOperationException(behavior);
    }

    private static async Task ExerciseWheelZoom(BrowserWindow window, TabPage page, App app, CancellationToken token)
    {
        Check(page.Core is { Settings.IsZoomControlEnabled: false, Settings.IsPinchZoomEnabled: true },
            "Search handles page zoom while leaving WebView2 pinch zoom enabled.");
        Check(!page.TryWheelZoom(120, ModifierKeys.Control, phased: false) && page.Tab.Zoom is null,
            "Wheel zoom is off by default.");

        window.OpenSettings();
        await Idle(window, token);
        VisualChildren(window).OfType<WpfSettings>().Single().SwitchTo("Keyboard & Mouse");
        await Idle(window, token);
        var advanced = VisualChildren(window).OfType<Button>().Single(button =>
            AutomationProperties.GetName(button) == "Advanced Keyboard & Mouse settings");
        if (AutomationProperties.GetItemStatus(advanced) == "Collapsed")
            advanced.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        await Idle(window, token);
        var zoom = VisualChildren(window).OfType<CheckBox>().Single(box =>
            AutomationProperties.GetName(box) == "Zoom with Ctrl and the mouse wheel");
        zoom.IsChecked = true;
        zoom.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Primitives.ButtonBase.ClickEvent));
        Check(app.Prefs.WheelZoom, "Keyboard & Mouse Settings turns on Ctrl-wheel zoom.");
        window.Select(page.Tab);
        await Idle(window, token);
        Check(!page.TryWheelZoom(120, ModifierKeys.None, phased: false) &&
            !page.TryWheelZoom(120, ModifierKeys.Control | ModifierKeys.Shift, phased: false) &&
            !page.TryWheelZoom(30, ModifierKeys.Control, phased: false) &&
            !page.TryWheelZoom(120, ModifierKeys.Control, phased: true),
            "Plain scrolling, other modifiers, smooth deltas, and gestures remain available to the page.");
        Check(page.TryWheelZoom(120, ModifierKeys.Control, phased: false) && page.Tab.Zoom == 1.1,
            "A Ctrl-wheel notch changes the tab's actual WebView2 zoom.");
        Check(page.TryWheelZoom(-120, ModifierKeys.Control, phased: false) && Math.Abs(page.Tab.Zoom!.Value - 1) < 0.0001,
            "Turning the wheel back restores the original scale.");
    }

    private static async Task CheckManualScrollRestoration(TabPage page)
    {
        var result = await page.Execute("""
            (() => {
              const height = document.body.style.minHeight;
              const mode = history.scrollRestoration;
              const transition = (name, persisted) => dispatchEvent(new PageTransitionEvent(name, { persisted }));
              const returnTo = (scrollMode, persisted, position) => {
                history.scrollRestoration = scrollMode;
                window.scrollTo(0, 500);
                transition('pagehide', true);
                window.scrollTo(0, position);
                transition('pageshow', persisted);
                return window.scrollY;
              };
              try {
                document.body.style.minHeight = '2400px';
                return [
                  returnTo('manual', true, 0),
                  returnTo('manual', true, 160),
                  returnTo('manual', false, 0),
                  returnTo('auto', true, 0)
                ];
              } finally {
                document.body.style.minHeight = height;
                history.scrollRestoration = mode;
                window.scrollTo(0, 0);
              }
            })()
            """);
        Check(result == "[500,160,0,0]", "Only a cached page in manual mode at the top gets the saved scroll position.");
    }

    private static async Task CheckMarkdown(BrowserWindow window, App app, CancellationToken token)
    {
        var path = Path.Combine(app.DataPath, "note résumé #1 100%.md");
        File.WriteAllText(path, "# Test note\n\n**Emphasis**");
        window.OpenTab();
        window.FocusAddress(true);
        await Idle(window, token);
        AddressEditor(window).Text = path;
        window.AddressKey(Key.Enter);
        Check(new Uri(window.Active!.Url).LocalPath == path, "The committed address opens the literal file name.");
        while (window.CurrentMarkdown == null) await Task.Delay(20, token);
        var view = window.CurrentMarkdown;
        await view.ShowPreview().WaitAsync(token);
        var core = view.PreviewCore ?? throw new InvalidOperationException("The Markdown preview couldn't start.");
        while (await core.ExecuteScriptAsync("document.querySelector('h1')?.textContent") != "\"Test note\"")
            await Task.Delay(60, token);
        Check(!core.Settings.IsScriptEnabled && !core.Settings.IsWebMessageEnabled,
            "The rendered Markdown cannot run scripts or send WebView2 messages.");

        var edit = VisualChildren(view).OfType<Button>().Single(button => AutomationProperties.GetName(button) == "Edit Markdown");
        var peer = new ButtonAutomationPeer(edit);
        ((IInvokeProvider)peer.GetPattern(PatternInterface.Invoke)).Invoke();
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle, token);
        var input = VisualChildren(view).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Markdown source");
        Check(input.IsVisible, "Edit switches the native Markdown view to its editor.");
        input.Text = "# Edited note";
        Check(view.HasChanges && view.Save(), "An edited Markdown document can be saved.");
        Check(await File.ReadAllTextAsync(path, token) == "# Edited note", "Saving writes the edited Markdown to its original file.");
    }

    private static Orientation CaptionOrientation(BrowserWindow window)
    {
        var minimize = VisualChildren(window).OfType<Button>().Single(item => AutomationProperties.GetName(item) == "Minimize");
        return ((StackPanel)minimize.Parent).Orientation;
    }

    private static void SaveSettingsFrame(BrowserWindow window, string file)
    {
        if (window.Content is not FrameworkElement frame || frame.ActualWidth <= 0 || frame.ActualHeight <= 0) return;
        var bitmap = new RenderTargetBitmap((int)frame.ActualWidth, (int)frame.ActualHeight, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(frame);
        using var output = File.Create(file);
        var png = new PngBitmapEncoder();
        png.Frames.Add(BitmapFrame.Create(bitmap));
        png.Save(output);
    }

    [DllImport("user32.dll", EntryPoint = "SendMessageW")]
    private static extern IntPtr SendMessage(IntPtr hwnd, uint message, IntPtr value, IntPtr coordinates);

    private static IEnumerable<DependencyObject> VisualChildren(DependencyObject current)
    {
        for (var index = 0; index < VisualTreeHelper.GetChildrenCount(current); index++)
        {
            var item = VisualTreeHelper.GetChild(current, index);
            yield return item;
            foreach (var child in VisualChildren(item)) yield return child;
        }
    }

    private static async Task Serve(TcpListener listener, CancellationToken token)
    {
        var clients = new List<Task>();
        try
        {
            while (!token.IsCancellationRequested)
            {
                var client = await listener.AcceptTcpClientAsync(token).ConfigureAwait(false);
                clients.RemoveAll(task => task.IsCompletedSuccessfully);
                clients.Add(ServeClient(client, token));
            }
        }
        finally { await Task.WhenAll(clients).ConfigureAwait(false); }
    }

    private static async Task ServeClient(TcpClient client, CancellationToken token)
    {
        const string html = """
            <!doctype html><meta charset="utf-8"><title>Search Windows test</title>
            <main><h1>Local test page</h1><div class="adsbygoogle">Test ad placeholder</div>
            <article><p>Search loaded this page in WebView2. This loopback page exercises navigation and page features in a regular browser profile. It is generated by the test and contains no remote dependencies or real browsing data.</p>
            <p>The reader looks for several paragraphs with substantial text and favors prose over links. This article contains enough separate paragraphs to qualify, so the test can verify that the original Search script recognizes the article and presents it again.</p>
            <p>The same fixture intentionally keeps only one title and an ordinary top-level article. The tests can verify the title, cookie settings, and reader layout without asking an external page to change.</p></article></main>
            """;
        using (client)
        {
            try
            {
                using var stream = client.GetStream();
                using var reader = new StreamReader(stream, Encoding.ASCII, leaveOpen: true);
                var request = await reader.ReadLineAsync(token).ConfigureAwait(false);
                if (request?.StartsWith("GET ", StringComparison.Ordinal) != true) return;
                var offset = 0;
                var hasCookie = false;
                while (await reader.ReadLineAsync(token).ConfigureAwait(false) is { Length: > 0 } line)
                    if (line.StartsWith("Cookie:", StringComparison.OrdinalIgnoreCase)) hasCookie = true;
                    else if (line.StartsWith("Range: bytes=", StringComparison.OrdinalIgnoreCase) &&
                        int.TryParse(line["Range: bytes=".Length..].Split('-', 2)[0], out var rangeOffset) &&
                        rangeOffset >= 0 && rangeOffset < SlowDownload.Length)
                        offset = rangeOffset;
                var route = request.Split(' ', 3)[1];
                if (route == "/loading") await Task.Delay(10000, token).ConfigureAwait(false);
                if (route == "/slow-download")
                {
                    await ServeSlowDownload(stream, offset, token).ConfigureAwait(false);
                    return;
                }
                var downloadName = route switch
                {
                    "/fixture-download" => "fixture.txt",
                    "/saved-one" => "saved-one.txt",
                    "/saved-two" => "saved-two.txt",
                    "/private-download" => "private-download.txt",
                    _ => null
                };
                var downloading = downloadName is not null;
                var markdown = request.StartsWith("GET /remote.md ", StringComparison.Ordinal);
                var content = Encoding.UTF8.GetBytes(route == "/suggest?q=coffeebean" && !hasCookie ?
                    """["coffeebean",["coffeebean roastery","CoffeeBean","coffeebean roastery"]]""" :
                    route == "/dusk-dark" ? "<!doctype html><style>html{background:#121212;color:white}</style><p>Night</p>" :
                    route == "/dusk-light" ? "<!doctype html><p>Day</p><img alt='Photo' src='data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=='>" :
                    route == "/popup-source" ? "<script>window.open('/blocked','_blank')</script>" + html :
                    route == "/pending-source" ? "<script>window.open('/pending','_blank','width=400,height=500')</script>" + html :
                    route == "/allowed-source" ? "<script>window.open('/popup-live','_blank','width=400,height=500')</script>" + html :
                    route == "/feed-site" ?
                    "<link rel='alternate' type='application/rss+xml' href='/feed.xml'>" :
                    route == "/feed.xml" && !hasCookie ?
                    "<rss><channel><title>Local news</title><item><title>Feed article</title><link>/from-feed</link></item></channel></rss>" :
                    downloading ? "Search download fixture" :
                    markdown ? "# Remote note\n\n**Emphasis**" : html);
                var type = downloading ? $"application/octet-stream\r\nContent-Disposition: attachment; filename={downloadName}" :
                    markdown ? "text/plain; charset=utf-8" : "text/html; charset=utf-8";
                var cookie = route == "/feed-site" ? "Set-Cookie: feed-cookie=1; Path=/\r\n" : "";
                var headers = Encoding.ASCII.GetBytes($"HTTP/1.1 200 OK\r\n{cookie}Content-Type: {type}\r\nContent-Length: {content.Length}\r\nConnection: close\r\n\r\n");
                await stream.WriteAsync(headers, token).ConfigureAwait(false);
                await stream.WriteAsync(content, token).ConfigureAwait(false);
            }
            catch (Exception error) when (error is IOException or OperationCanceledException) { }
        }
    }
}
