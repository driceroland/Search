using System.Diagnostics;
using System.IO.Pipes;
using System.Security.Cryptography;
using System.Text;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class App : Application
{
    private readonly Store store;
    private readonly string? initialUrl;
    private readonly List<BrowserWindow> windows = [];
    private readonly Dictionary<string, Library> libraries = new(StringComparer.OrdinalIgnoreCase);
    private readonly HashSet<string> purgeLibraryBackups = new(StringComparer.OrdinalIgnoreCase);
    private readonly CancellationTokenSource stop = new();
    private readonly DispatcherTimer saveTimer = new() { Interval = TimeSpan.FromMilliseconds(750) };
    private readonly DispatcherTimer filterTimer = new() { Interval = TimeSpan.FromHours(1) };
    private CoreWebView2Environment? environment;
    private Forms.NotifyIcon? tray;
    private Screenshots? screenshots;
    private bool exiting;
    private BrowserWindow? front;
    private List<WindowSession> closedWindows = [];
    internal ClosedWindows RecentlyClosedWindows { get; }
    private string? dataFailure;

    internal Preferences Prefs { get; private set; }
    internal Fetches Fetches { get; }
    internal FilterService Filters { get; }
    internal string DataPath => store.DirectoryPath;
    internal bool IsExiting => exiting;
    internal bool IsTest { get; }
    internal bool HasLaunchTarget => initialUrl is not null;

    private App(Store store, string? initialUrl, bool test)
    {
        this.store = store;
        this.initialUrl = initialUrl;
        IsTest = test;
        Prefs = store.Read("preferences", Preferences.FreshInstall);
        InitializeWhatsNew();
        RecentlyClosedWindows = Prefs.SaveHistory ? store.Read("closed-windows", () => new ClosedWindows()) : new();
        if (!Prefs.SaveHistory) RecentlyClosedWindows.Clear();
        if (Prefs.GlobalLauncher && Prefs.LauncherShortcut == null) Prefs.LauncherShortcut = "Ctrl+Alt+Space";
        if (LauncherKey.Parse(Prefs.LauncherShortcut) == null && Prefs.LauncherShortcut != null)
            Prefs.LauncherShortcut = "";
        Filters = new FilterService(DataPath);
        Filters.Changed += () =>
        {
            foreach (var window in windows.ToArray()) window.FiltersChanged();
        };
        filterTimer.Tick += (_, _) => _ = Filters.Update(Prefs, scheduled: true);
        Fetches = new Fetches(this);
        ShutdownMode = ShutdownMode.OnExplicitShutdown;
        saveTimer.Tick += (_, _) => Save();
    }

    [STAThread]
    public static int Main(string[] args)
    {
        var data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Search");
        if (args is ["--mcp"]) return RunAgentBridge(data);
        if (args is ["--mcp", "--data-dir", var directory]) return RunAgentBridge(directory);
        string? target = null;
        var test = false;
        var explicitData = false;
        if (args.FirstOrDefault() == BrowserRegistration.LaunchSwitch)
        {
            target = BrowserRegistration.LaunchTarget(args);
            if (target == null) return 2;
        }
        else for (var index = 0; index < args.Length; index++)
        {
            if (args[index] == "--data-dir" && index + 1 < args.Length)
            {
                data = args[++index];
                explicitData = true;
            }
            else if (args[index] == "--smoke-test")
                test = true;
            else if (MailDraft.IsMailto(args[index]))
                target = args[index];
            else if (Address.LocalFile(args[index]) is { } file)
                target = file.AbsoluteUri;
            else if (Address.TryNavigate(args[index], out var url))
                target = url.AbsoluteUri;
        }

        try
        {
            if (test && !explicitData)
                return 2;
            var store = new Store(data);
            var identity = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(store.DirectoryPath.ToUpperInvariant())));
            var pipe = "Search-" + identity;
            using var instance = new Mutex(true, @"Local\" + pipe, out var first);
            if (!first)
            {
                using var client = new NamedPipeClientStream(".", pipe, PipeDirection.Out);
                client.Connect(2500);
                using var writer = new StreamWriter(client);
                writer.WriteLine(target ?? "");
                return 0;
            }

            var app = new App(store, target, test);
            _ = app.ListenAsync(pipe);
            return app.Run();
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException or TimeoutException)
        {
            MessageBox.Show(error.Message, "Search", MessageBoxButton.OK, MessageBoxImage.Error);
            return 1;
        }
    }

    protected override async void OnStartup(StartupEventArgs args)
    {
        base.OnStartup(args);
        InstallScrollbars();
        try
        {
            Directory.CreateDirectory(DataPath);
            var browserArguments = ProxyWindows.ConfigureAtStartup(Prefs.Proxy, WebMIDIWindows.BrowserArguments);
            await ReloadPageScripts();
            environment = await CoreWebView2Environment.CreateAsync(userDataFolder: Path.Combine(DataPath, "WebView2"),
                options: new CoreWebView2EnvironmentOptions
                {
                    AreBrowserExtensionsEnabled = Prefs.Proxy?.IsEnabled != true,
                    ExclusiveUserDataFolderAccess = Prefs.Proxy?.IsEnabled == true,
                    AdditionalBrowserArguments = browserArguments
                });
            if (IsTest)
            {
                await SmokeTest.Run(this);
                return;
            }

            await Filters.Update(Prefs, cacheOnly: true);
            _ = Filters.Update(Prefs, scheduled: true);
            filterTimer.Start();
            CreateTray();
            UpdateCaptivePortal();
            ConfigureLauncher();
            ConfigureScreenshots();
            var restored = Prefs.RestoreSession
                ? WindowSession.AtLaunch(store.Read("session", () => new List<WindowSession>()), Prefs).ToList()
                : [];
            var showWindows = initialUrl == null ? !Prefs.LaunchInTray :
                !((Prefs.OpenLinksInLittle || Prefs.AsksSpaceForLinks && Prefs.UsesSpaces) && (Address.IsBookmark(initialUrl) ||
                    Prefs.EmailLinks != Webmail.WindowsDefault && MailDraft.IsMailto(initialUrl)));
            if (RestoreOneWindowSessions(restored, showWindows) == null) OpenWindow(show: showWindows);
            StartFolderSync();
            StartUpdates();
            Activated += (_, _) => ScheduleFolderSync();
            if (initialUrl is not null)
                OpenExternal(initialUrl);
            if (store.ReadWarning is { } warning)
                front?.Status(warning);
        }
        catch (Exception error)
        {
            if (IsTest)
            {
                File.WriteAllText(Path.Combine(DataPath, "smoke-test.txt"), error.ToString());
                Shutdown(1);
                return;
            }
            var message = error is WebView2RuntimeNotFoundException
                ? "Search requires the Microsoft Edge WebView2 Evergreen Runtime."
                : error.Message;
            MessageBox.Show(message, "Search could not start", MessageBoxButton.OK, MessageBoxImage.Error);
            Shutdown(1);
        }
    }

    internal CoreWebView2Environment Runtime => environment
        ?? throw new InvalidOperationException("The WebView2 runtime is starting.");

    internal Library Library(string profile)
    {
        profile = ProfileName(profile);
        if (!libraries.TryGetValue(profile, out var library))
        {
            libraries[profile] = library = store.Read("library-" + ProfileName(profile), () => new Library());
            library.LoadHistory();
            var savedSearches = library.LearnedSearches;
            library.LearnedSearches = [];
            if (profile == "Default")
                foreach (var site in savedSearches) library.KeepSearch(site);
            for (var index = 0; index < library.Downloads.Count; index++)
            {
                var item = library.Downloads[index];
                library.Downloads[index] = item with
                {
                    Url = Loot.AddressOf(item.Url),
                    Status = item.Status == "Downloading" ? "Interrupted" : item.Status
                };
            }
        }
        return library;
    }

    internal void ClearHistory(string profile)
    {
        profile = ProfileName(profile);
        var library = Library(profile);
        library.ForgetHistorySince(null);
        TileIcons.Forget(profile);
        Prefs.LinkChoices = LinkChooser.Cleared(Prefs.LinkChoices,
            LinkSpaces().Where(space => space.Profile == profile).Select(space => space.Id));
        ForgetClosedPages(profile, DateTimeOffset.MinValue);
        library.LearnedSearches = [];
        Loot.ForgetAddresses(library.Downloads);
        Fetches.ForgetAddresses(profile);
        purgeLibraryBackups.Add(profile);
        Save();
    }

    internal static string ProfileName(string profile) =>
        profile == "Default" || profile.StartsWith("Profile-", StringComparison.Ordinal) &&
        Guid.TryParseExact(profile[8..], "N", out _) ? profile : "Default";

    internal BrowserWindow OpenWindow(WindowSession? session = null, bool show = true)
    {
        if (session is null && Prefs.NewTabsPrivate && Prefs.PrivateTabsInSeparateWindow)
            return OpenPrivateWindow(front?.CurrentProfile ?? "Default", Address.Blank, focus: true, show: show);
        if (session is null && NextRegularWindow() == null && closedWindows.Count != 0 && Prefs.RestoreSession)
        {
            var saved = closedWindows;
            closedWindows = [];
            foreach (var member in saved) member.FreshOnReopen = Prefs.StartsFresh;
            if (RestoreOneWindowSessions(saved, show) is { } reopened) return reopened;
        }
        if (session is null && Prefs.NewTabsPrivate)
        {
            var tab = new Tab { Private = true };
            session = new WindowSession { Spaces = [new Workspace { Tabs = [tab], ActiveId = tab.Id }] };
        }
        if (session != null)
        {
            LeaveLiveLittleTabsParked(session);
            SpaceRoutes.Migrate(Prefs, session.Spaces);
            PageZoom.Migrate(session, Prefs, Library);
        }
        session ??= NewTwinWindowSession();
        var window = new BrowserWindow(this, session ?? new WindowSession());
        windows.Add(window);
        if (Prefs.MirrorsTabs) Dispatcher.BeginInvoke(window.JoinTwins);
        window.IsVisibleChanged += (_, _) => { if (window.IsVisible) TryShowUpdateNote(window); };
        window.Activated += (_, _) =>
        {
            front = window;
            window.MarkSwitcherActivation();
            RegularWindowActivatedForLittle(window);
        };
        window.Activated += (_, _) => Dispatcher.BeginInvoke(ConfigureLauncher);
        window.Deactivated += (_, _) => Dispatcher.BeginInvoke(ConfigureLauncher);
        front = window;
        if (show) window.Show();
        return window;
    }

    internal SpacesExport.Bundle GatherSpaces() =>
        SpacesExport.Gather(SavedWindows(), Library);

    internal IEnumerable<Workspace> OtherSpaces(BrowserWindow owner) =>
        windows.Where(window => !window.PrivateWindow && !window.Transient && window != owner).SelectMany(window => window.SpaceRows);

    internal void SpacesChanged()
    {
        foreach (var window in windows) window.RefreshSpaceChrome();
        Dirty();
    }

    internal void OpenExternal(string target)
    {
        if (MailDraft.IsMailto(target)) { OpenExternalMail(target); return; }
        if (Uri.TryCreate(target, UriKind.Absolute, out var url) && url.Scheme is "http" or "https")
        {
            if (RouteLink(url, includeFallback: false)) return;
            if (Prefs.LinksFindTabs && GoToExistingPage(target, includeSmall: Prefs.OpenLinksInLittle)) return;
            if (AskSpaceForLink(url)) return;
            if (Prefs.OpenLinksInLittle)
            {
                OpenLittle(target, NextRegularWindow()?.CurrentProfile ?? "Default");
                return;
            }
        }
        var window = ShowFront();
        window.OpenTab(target);
    }

    private BrowserWindow ShowFront(BrowserWindow? preferred = null)
    {
        var window = preferred ?? NextRegularWindow() ?? RestoreRegularWindow("Default");
        window = ShowOneWindowTarget(window);
        if (!window.IsVisible) window.Show();
        if (window.WindowState == WindowState.Minimized) window.WindowState = WindowState.Normal;
        window.Activate();
        return window;
    }

    internal void CloseWindow(BrowserWindow window)
    {
        if (exiting)
            return;
        if (TryCloseOneWindow(window)) return;
        if (!window.PrivateWindow && !window.Transient)
        {
            if (!windows.Any(other => other != window && !other.PrivateWindow && !other.Transient))
                closedWindows = [window.Capture()];
            else if (Prefs.SaveHistory)
                RecentlyClosedWindows.Remember(window.Capture(includeLifted: false), window.CurrentProfile);
        }
        windows.Remove(window);
        if (front == window) front = windows.LastOrDefault(other => !other.PrivateWindow && !other.Transient && !other.IsTucked);
        Dirty();
    }

    internal void PreferencesChanged()
    {
        UnmergeProfileWindows();
        RefreshTwins();
        ConfigureLauncher();
        ConfigureScreenshots();
        Fetches.PreferencesChanged();
        UpdateCaptivePortal();
        RefreshWebInspectors();
        _ = ApplyScrollbarPreference();
        RefreshTidyTitles();
        MediaKeysSettingChanged();
        if (!Prefs.SaveHistory && RecentlyClosedWindows.Entries.Count != 0) RecentlyClosedWindows.Clear();
        _ = Filters.Update(Prefs);
        foreach (var window in windows.ToArray())
            window.RefreshPreferences();
        Dirty();
    }

    private void ConfigureScreenshots()
    {
        if (!Prefs.ScreenshotsInDownloads)
        {
            screenshots?.Dispose();
            screenshots = null;
            return;
        }
        if (screenshots is not null) return;
        var folder = IsTest ? Path.Combine(DataPath, "screenshots") : WindowsFolders.Screenshots;
        try { screenshots = new Screenshots(folder, Dispatcher, AddScreenshot); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException)
        {
            front?.Status("Couldn't watch the Screenshots folder. " + error.Message);
        }
    }

    private void AddScreenshot(string path)
    {
        if (front?.Active?.Private == true) return;
        var profile = front?.CurrentProfile ?? "Default";
        Loot.Add(Library(profile).Downloads, new Download(Path.GetFileName(path), "", path, "Completed", DateTimeOffset.UtcNow));
        Fetches.Refresh(profile);
        Dirty();
    }

    internal void Dirty()
    {
        QueueTwins();
        if (exiting || IsTest)
            return;
        saveTimer.Stop();
        saveTimer.Start();
    }

    private void Save()
    {
        saveTimer.Stop();
        if (IsTest) return;
        try
        {
            store.Write("preferences", Prefs);
            SaveSiteStyles();
            SaveHiddenElements();
            if (RecentlyClosedWindows.Dirty)
            {
                store.Write("closed-windows", RecentlyClosedWindows, keepBackup: !RecentlyClosedWindows.PurgeBackup);
                RecentlyClosedWindows.Saved();
            }
            if (Prefs.RestoreSession)
                store.Write("session", SavedWindows());
            else
                store.Write("session", new List<WindowSession>());
            foreach (var (profile, library) in libraries)
            {
                store.Write("library-" + profile, library, keepBackup: !purgeLibraryBackups.Contains(profile));
                purgeLibraryBackups.Remove(profile);
            }
            dataFailure = null;
            ScheduleFolderSync();
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            if (dataFailure != error.Message)
                front?.Status("Search couldn't save its data. " + error.Message);
            dataFailure = error.Message;
        }
    }

    private void CreateTray()
    {
        tray = new Forms.NotifyIcon { Icon = IconSource.Tray(), Text = "Search", ContextMenuStrip = CreateTrayMenu(), Visible = true };
        tray.DoubleClick += (_, _) => ShowFront();
    }

    internal Forms.ContextMenuStrip CreateTrayMenu()
    {
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add("Open Search", null, (_, _) => ShowFront());
        menu.Items.Add("New tab", null, (_, _) => TrayTab(Prefs.NewTabsPrivate));
        menu.Items.Add("New private tab", null, (_, _) => TrayTab(true));
        menu.Items.Add("New window", null, (_, _) => OpenWindow());
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add("Settings", null, (_, _) => ShowFront().OpenSettings());
        var stopAgent = menu.Items.Add("Stop Agent", null, (_, _) => StopAgent());
        stopAgent.Visible = false;
        menu.Opening += (_, _) => stopAgent.Visible = HasAgent;
        var update = menu.Items.Add("Update Search", null, (_, _) => ShowFront().ShowSettingsCategory("About"));
        menu.Opening += (_, _) =>
        {
            update.Visible = Updates.ShouldShowNotice;
            update.Text = Updates.State.Stage == UpdateStage.Ready ? "Update ready" : "Update available";
        };
        menu.Items.Add("Bookmarks", null, (_, _) => ShowFront().ShowLibrary(LibraryPage.Bookmarks));
        menu.Items.Add("History", null, (_, _) => ShowFront().ShowLibrary(LibraryPage.History));
        menu.Items.Add("Downloads", null, (_, _) => ShowFront().ShowDownloads());
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add("Exit Search", null, (_, _) => ExitSearch());
        return menu;
    }

    internal void ExitSearch()
    {
        if (Prefs.ConfirmQuit || Fetches.ActiveCount > 0)
        {
            var count = Fetches.ActiveCount;
            var text = count == 0 ? "Exit Search and close its browser windows?" :
                count == 1 ? "Exit Search and stop the current download?" : $"Exit Search and stop {count} downloads?";
            const MessageBoxButton keys = MessageBoxButton.YesNo;
            const MessageBoxImage icon = MessageBoxImage.Question;
            var answer = front is { IsVisible: true } owner
                ? MessageBox.Show(owner, text, "Search", keys, icon, MessageBoxResult.No)
                : MessageBox.Show(text, "Search", keys, icon, MessageBoxResult.No);
            if (answer != MessageBoxResult.Yes) return;
        }
        if (!windows.All(window => window.ConfirmDocuments())) return;
        Save();
        exiting = true;
        Shutdown();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        SetAgentsEnabled(false);
        sharedSignInTimer?.Stop();
        StopUpdates();
        StopFolderSync();
        StopCaptivePortal();
        stop.Cancel();
        filterTimer.Stop();
        Filters.Dispose();
        launcherKey?.Dispose();
        screenshots?.Dispose();
        Fetches.Dispose();
        if (tray is not null)
        {
            tray.Visible = false;
            tray.ContextMenuStrip?.Dispose();
            tray.Dispose();
        }
        base.OnExit(e);
    }

    private async Task ListenAsync(string name)
    {
        while (!stop.IsCancellationRequested)
        {
            try
            {
                using var server = new NamedPipeServerStream(name, PipeDirection.In, 1, PipeTransmissionMode.Byte,
                    PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                await server.WaitForConnectionAsync(stop.Token).ConfigureAwait(false);
                using var reader = new StreamReader(server);
                using var timeout = CancellationTokenSource.CreateLinkedTokenSource(stop.Token);
                timeout.CancelAfter(TimeSpan.FromSeconds(2));
                var buffer = new char[16_385];
                var length = await reader.ReadBlockAsync(buffer.AsMemory(), timeout.Token).ConfigureAwait(false);
                if (length == buffer.Length || Dispatcher.HasShutdownStarted) continue;
                var text = new string(buffer, 0, length).TrimEnd('\r', '\n');
                _ = Dispatcher.BeginInvoke(() =>
                {
                    if (environment is null || IsTest) return;
                    if (text.Length == 0) ShowFront();
                    else if (MailDraft.IsMailto(text)) OpenExternal(text);
                    else if (Address.TryNavigate(text, out var url)) OpenExternal(url.AbsoluteUri);
                });
            }
            catch (OperationCanceledException) { }
            catch (IOException) when (!stop.IsCancellationRequested) { }
        }
    }

    internal static async Task<bool> OpenTypedProtocol(Uri link)
    {
        try
        {
            var supported = await global::Windows.System.Launcher.QueryUriSupportAsync(link,
                global::Windows.System.LaunchQuerySupportType.Uri);
            if (supported != global::Windows.System.LaunchQuerySupportStatus.Available) return false;
            // A cancellation after handing the URI to Windows must not send it to the search engine.
            await global::Windows.System.Launcher.LaunchUriAsync(link);
            return true;
        }
        catch (OperationCanceledException) { return true; }
        catch (Exception error) when (error is ArgumentException or InvalidOperationException or
            System.Runtime.InteropServices.COMException or UnauthorizedAccessException) { return false; }
    }

    internal static void OpenSystem(string target) =>
        Process.Start(new ProcessStartInfo(target) { UseShellExecute = true });
}
