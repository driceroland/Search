using System.Globalization;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Documents;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class App
{
    private bool purgeSessionBackup;

    internal Library VisitLibrary(Workspace space) =>
        Library(space.Profile).HistoryFor(space.SeparateSignIns ? space.Id : null);

    private void SeedLegacySpaceHistories(List<WindowSession> savedSession)
    {
        var savedSpaces = savedSession.Concat(RecentlyClosedWindows.Entries.Select(entry => entry.Session))
            .SelectMany(OneWindow.Members).SelectMany(window => window.Spaces);
        foreach (var group in savedSpaces.Where(space => space.SeparateSignIns).GroupBy(space => ProfileName(space.Profile)))
            Library(group.Key).SeedSpaceHistories(group.Select(space => space.Id).Distinct());
    }

    internal void ClearHistorySince(string profile, DateTimeOffset cutoff)
    {
        if (cutoff > DateTimeOffset.UtcNow) return;
        profile = ProfileName(profile);
        var library = Library(profile);
        library.ForgetHistorySince(cutoff);
        ForgetClosedPages(profile, cutoff);
        ForgetRecentDownloadAddresses(profile, cutoff);
        SaveHistoryRemoval(profile, forgetSessionBackup: true);
    }

    internal void ClearSpaceHistory(string profile, Workspace space, DateTimeOffset? cutoff)
    {
        if (ProfileName(space.Profile) != profile || cutoff > DateTimeOffset.UtcNow) return;
        VisitLibrary(space).ForgetVisitsSince(cutoff);
        if (cutoff is { } since) ForgetRecentDownloadAddresses(profile, since);
        else
        {
            IEnumerable<Guid> spaces = space.SeparateSignIns ? [space.Id] :
                ProfileSpaces(profile).Where(item => !item.SeparateSignIns).Select(item => item.Id);
            Prefs.LinkChoices = LinkChooser.Cleared(Prefs.LinkChoices, spaces);
            TileIcons.Forget(profile);
            var library = Library(profile);
            library.LearnedSearches = [];
            Loot.ForgetAddresses(library.Downloads);
            Fetches.ForgetAddresses(profile);
        }
        SaveHistoryRemoval(profile, forgetSessionBackup: true);
    }

    private void ForgetRecentDownloadAddresses(string profile, DateTimeOffset cutoff)
    {
        var library = Library(profile);
        Loot.ForgetAddresses(library.Downloads, cutoff);
        foreach (var item in Fetches.Listed(profile))
            if (item.Record.At >= cutoff) item.Record = item.Record with { Url = "" };
        Fetches.Refresh(profile);
    }

    internal void SaveHistoryRemoval(string profile, bool forgetSessionBackup = false)
    {
        // A recovery copy made just before deletion must not bring the forgotten pages back.
        purgeSessionBackup |= forgetSessionBackup;
        purgeLibraryBackups.Add(ProfileName(profile));
        Save();
    }

    private IEnumerable<Workspace> ProfileSpaces(string profile) => windows
        .Where(window => !window.PrivateWindow && !window.Transient && !window.IsClosed)
        .SelectMany(window => window.SpaceRows)
        .Concat(closedWindows.Concat(RecentlyClosedWindows.Entries.Select(entry => entry.Session))
            .SelectMany(OneWindow.Members).SelectMany(window => window.Spaces))
        .Where(space => ProfileName(space.Profile) == profile);

    internal string[] BrowsingDataStores(string profile) => ProfileSpaces(profile)
        .Select(space => space.SignInStore(profile)).Prepend(profile).Distinct(StringComparer.Ordinal).ToArray();
}

internal sealed partial class BrowserWindow
{
    private sealed record HistoryTabSurface(Library History, Grid View);
    private readonly ConditionalWeakTable<Tab, HistoryTabSurface> historyTabs = new();
    internal Library VisitLibrary => app.VisitLibrary(browser.Space);

    private Tab OpenHistoryTab()
    {
        if (PrivateWindow || Transient) return app.RegularWindow(CurrentProfile).OpenHistoryTab();
        CloseDownloadsPopup();
        CloseDownloadSidePanel();
        if (libraryPanel == LibraryPage.Bookmarks)
        {
            libraryPanel = null;
            accessory.Children.Clear();
            accessory.Width = 0;
        }
        DismissOverlay();
        ClosePeek();
        if (findTerm is not null) CloseFind();
        var tab = browser.Space.Tabs.Find(item => item.Url == Address.History) ?? browser.Open(Address.History);
        tab.Title = "History";
        browser.Select(tab);
        Draw();
        return tab;
    }

    private Grid HistoryTabView(Tab tab)
    {
        var history = VisitLibrary;
        if (historyTabs.TryGetValue(tab, out var saved))
        {
            if (saved.History == history) return saved.View;
            historyTabs.Remove(tab);
        }
        var panel = SidePanel();
        panel.Margin = new Thickness(0, 35, 0, 0);
        var header = new DockPanel { Margin = new Thickness(22, 18, 22, 14) };
        var close = Design.Button(Symbols.Draw("xmark", "Muted", 11), "Close history", () => CloseTab(tab, single: true));
        close.MinHeight = close.Width = 22;
        close.Padding = new Thickness(0);
        DockPanel.SetDock(close, Dock.Right);
        header.Children.Add(close);
        var title = Design.Text("History", "Ink", 17);
        title.FontWeight = FontWeights.SemiBold;
        header.Children.Add(title);
        DockPanel.SetDock(header, Dock.Top);
        panel.Children.Add(header);
        ShowHistoryPanel(panel);

        var page = new Grid();
        AutomationProperties.SetName(page, "History page");
        Design.Use(page, Panel.BackgroundProperty, "Ground");
        page.Children.Add(panel);
        page.SizeChanged += (_, args) => panel.MaxWidth = OwnPageMetrics.listWidth(600, args.NewSize.Width);
        historyTabs.Add(tab, new(history, page));
        return page;
    }

    internal async void ImportHistory()
    {
        if (PrivateWindow) { app.RegularWindow(CurrentProfile).ImportHistory(); return; }
        var library = Library;
        var dialog = new OpenFileDialog { Title = "Import History", Filter = Search.Core.ImportHistory.FileFilter, Multiselect = true };
        if (dialog.ShowDialog(this) != true) return;
        try
        {
            var paths = dialog.FileNames;
            var visits = await Task.Run(() => Search.Core.ImportHistory.ReadMany(paths));
            if (closed || Library != library) return;
            var count = library.ImportHistory(visits);
            app.Dirty();
            Status(count == 1 ? "1 page imported." : $"{count:N0} pages imported.");
        }
        catch (Exception error) when (error is JsonException or IOException or UnauthorizedAccessException or InvalidDataException
            or ArgumentException or FormatException or NotSupportedException)
        {
            if (!closed) Status("Couldn't import history. " + error.Message);
        }
    }

    internal async void ExportHistory()
    {
        if (PrivateWindow) { app.RegularWindow(CurrentProfile).ExportHistory(); return; }
        var library = Library;
        var several = SpaceRows.Concat(app.OtherSpaces(this)).Any(space => App.ProfileName(space.Profile) != CurrentProfile);
        var name = library.ProfileLabel ?? (CurrentProfile == "Default" ? "Personal" : browser.Space.Name);
        var dialog = new SaveFileDialog
        {
            Filter = "Search history|*.json", Title = "Export History", DefaultExt = ".json",
            InitialDirectory = app.Fetches.FolderFor(this), FileName = HistoryExport.FileName(name, several)
        };
        if (dialog.ShowDialog(this) != true) return;
        var visits = library.HistoryAcrossSpaces().ToArray();
        var path = dialog.FileName;
        try
        {
            var count = await Task.Run(() => HistoryExport.Write(path, visits));
            if (!closed) Status(count == 1 ? "1 page exported." : $"{count:N0} pages exported.");
        }
        catch (Exception error) when (error is JsonException or IOException or UnauthorizedAccessException or InvalidDataException
            or ArgumentException or FormatException or NotSupportedException)
        {
            if (!closed) Status("Couldn't save history. " + error.Message);
        }
    }

    internal void ShowClearHistory()
    {
        if (PrivateWindow || Transient) { app.RegularWindow(CurrentProfile).ShowClearHistory(); return; }
        var profile = CurrentProfile;
        DismissOverlay();
        if (OpenClearing()) return;
        ShowLibrary(LibraryPage.History);
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Background, () =>
        {
            if (!closed && CurrentProfile == profile) OpenClearing();
        });

        bool OpenClearing() => historyClearingPanels.FindLast(open => open()) != null;
    }

    private FrameworkElement HistoryClearing(string profile, Library library, Action back, out ComboBox range)
    {
        var content = new StackPanel();
        var card = new Border { Child = content, CornerRadius = new CornerRadius(10), BorderThickness = new Thickness(1) };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        var controls = new StackPanel();
        controls.Children.Add(card);
        var backButton = HistoryPill("Back", "Back to history", back);
        backButton.HorizontalAlignment = HorizontalAlignment.Right;
        backButton.Margin = new Thickness(0, 8, 0, 0);
        controls.Children.Add(backButton);

        var dates = new StackPanel();
        var scope = new ComboBox
        {
            DisplayMemberPath = nameof(HistoryScope.Name), MinHeight = 28, Margin = new Thickness(0, 0, 0, 5)
        };
        AutomationProperties.SetName(scope, "Clear history scope");
        dates.Children.Add(scope);
        var span = new ComboBox
        {
            ItemsSource = Enum.GetValues<HistorySpan>().Select(History.Title).ToArray(),
            SelectedIndex = (int)HistorySpan.All, MinHeight = 28, VerticalContentAlignment = VerticalAlignment.Center
        };
        range = span;
        AutomationProperties.SetName(span, "Clear history time range");
        dates.Children.Add(span);
        var custom = new DockPanel { Margin = new Thickness(0, 7, 0, 0) };
        var start = DateTime.Today;
        var date = new DatePicker { SelectedDate = start.Date, DisplayDateEnd = DateTime.Today };
        var time = Design.Entry("Clear history start time", start.ToShortTimeString());
        time.Width = 105;
        time.Margin = new Thickness(6, 0, 0, 0);
        AutomationProperties.SetName(date, "Clear history start date");
        DockPanel.SetDock(time, Dock.Right);
        custom.Children.Add(time);
        custom.Children.Add(date);
        dates.Children.Add(custom);

        var detail = Design.Text("", "Muted", 12);
        var clear = HistoryPill("Clear", "Confirm clear history", Confirm, destructive: true);
        AddRow("History", detail, clear, dates);
        content.Children.Add(Design.Line());
        var signOut = HistoryPill("Sign out of everything", "Sign out of everything", () => _ = ClearSiteKind(signingOut: true));
        AddRow("Cookies and sign-ins", Design.Text("Signs you out of every site", "Muted", 12), signOut);
        content.Children.Add(Design.Line());
        var cache = HistoryPill("Clear", "Clear cache", () => _ = ClearSiteKind(signingOut: false));
        AddRow("Cache", Design.Text("Only what was fetched to draw pages", "Muted", 12), cache);

        scope.SelectionChanged += (_, _) => Update();
        span.SelectionChanged += (_, _) => Update();
        date.SelectedDateChanged += (_, _) => Update();
        time.TextChanged += (_, _) => Update();
        var scroller = new ScrollViewer
        {
            Content = controls, MaxHeight = 320,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled
        };
        scroller.IsVisibleChanged += (_, _) => { if (scroller.IsVisible) UpdateScopes(); };
        UpdateScopes();
        return scroller;

        void UpdateScopes()
        {
            var choices = new List<HistoryScope> { new(null, "All Spaces") };
            if (Prefs.UsesSpaces)
            {
                var spaces = SpaceRows.Where(space => App.ProfileName(space.Profile) == profile).ToArray();
                var apart = spaces.Where(space => space.SeparateSignIns).ToArray();
                if (apart.Length > 0)
                {
                    var shared = spaces.Where(space => !space.SeparateSignIns).ToArray();
                    if (shared.Length > 0) choices.Add(new(shared[0], string.Join(", ", shared.Select(space => space.Name))));
                    choices.AddRange(apart.Select(space => new HistoryScope(space, space.Name)));
                }
            }
            var selected = (scope.SelectedItem as HistoryScope)?.Space?.Id;
            scope.ItemsSource = choices;
            scope.SelectedItem = choices.FirstOrDefault(choice => choice.Space?.Id == selected) ?? choices[0];
            scope.Visibility = choices.Count > 1 ? Visibility.Visible : Visibility.Collapsed;
            Update();
        }

        void AddRow(string title, TextBlock caption, Button action, FrameworkElement? options = null)
        {
            var row = new DockPanel { Margin = new Thickness(12, 8, 12, 8) };
            action.VerticalAlignment = VerticalAlignment.Center;
            DockPanel.SetDock(action, Dock.Right);
            row.Children.Add(action);
            var labels = new StackPanel { Margin = new Thickness(0, 0, 6, 0) };
            labels.Children.Add(Design.Text(title, "Ink", 13));
            caption.Margin = new Thickness(0, 2, 0, 0);
            caption.TextWrapping = TextWrapping.Wrap;
            labels.Children.Add(caption);
            if (options != null)
            {
                options.Margin = new Thickness(0, 5, 0, 0);
                labels.Children.Add(options);
            }
            row.Children.Add(labels);
            content.Children.Add(row);
        }

        bool Choice(out DateTimeOffset? cutoff)
        {
            cutoff = null;
            if (span.SelectedIndex < 0) return false;
            var choice = (HistorySpan)span.SelectedIndex;
            var now = DateTimeOffset.Now;
            if (choice == HistorySpan.Custom)
            {
                if (!History.TryCustom(date.SelectedDate, time.Text, now, out var from)) return false;
                cutoff = from;
                return true;
            }
            cutoff = History.Cutoff(choice, now);
            return true;
        }

        void Update()
        {
            var choice = (HistorySpan)span.SelectedIndex;
            custom.Visibility = choice == HistorySpan.Custom ? Visibility.Visible : Visibility.Collapsed;
            clear.IsEnabled = Choice(out var cutoff);
            if (!clear.IsEnabled) { detail.Text = "Choose a valid date and time in the past."; return; }
            var selected = (scope.SelectedItem as HistoryScope);
            var place = selected?.Space == null ? "" : $" in {selected.Name}";
            var period = choice switch
            {
                HistorySpan.Custom => $"since {cutoff:g}",
                HistorySpan.Today => "today",
                HistorySpan.TodayAndYesterday => "today and yesterday",
                HistorySpan.LastHour => "in the last hour",
                _ => $"in the {History.Title(choice).ToLowerInvariant()}"
            };
            detail.Text = choice == HistorySpan.All
                ? (selected?.Space == null ? "Everywhere you have been" : $"Where you have been{place}")
                : $"Pages visited{place} {period}, and their earlier visits";
        }

        bool IsCurrent() => !closed && profile == CurrentProfile && library == VisitLibrary;

        void Confirm()
        {
            if (!IsCurrent() || !Choice(out var cutoff)) return;
            if ((scope.SelectedItem as HistoryScope)?.Space is { } space) app.ClearSpaceHistory(profile, space, cutoff);
            else if (cutoff != null) app.ClearHistorySince(profile, cutoff.Value);
            else app.ClearHistory(profile);
            scope.SelectedIndex = 0;
            back();
            Status("History cleared.");
        }

        async Task ClearSiteKind(bool signingOut)
        {
            if (!IsCurrent() || !content.IsEnabled) return;
            content.IsEnabled = false;
            try
            {
                if (signingOut) await ClearBrowsingSitesAsync(profile);
                else await ClearBrowsingCacheAsync();
                if (IsCurrent()) Status(signingOut ? "Signed out of everything." : "Cache cleared.");
            }
            catch (Exception error) when (error is InvalidOperationException or COMException or NotImplementedException)
            {
                if (IsCurrent()) Status("Couldn't clear browsing data. " + error.Message);
            }
            finally { content.IsEnabled = true; }
        }
    }

    private sealed record HistoryScope(Workspace? Space, string Name);

    internal Task ClearBrowsingCacheAsync() => ClearBrowsingStoresAsync(CurrentProfile,
        CoreWebView2BrowsingDataKinds.DiskCache | CoreWebView2BrowsingDataKinds.CacheStorage);

    private async Task ClearBrowsingSitesAsync(string profile)
    {
        await app.SignInGate.WaitAsync();
        try
        {
            await ClearBrowsingStoresAsync(profile,
                CoreWebView2BrowsingDataKinds.AllSite | CoreWebView2BrowsingDataKinds.DiskCache);
        }
        finally
        {
            foreach (var key in app.SignInVersions.Keys.Where(key => key.Profile == profile).ToArray())
                app.SignInVersions.Remove(key);
            app.SignInGate.Release();
        }
    }

    private async Task ClearBrowsingStoresAsync(string profile, CoreWebView2BrowsingDataKinds kinds)
    {
        if (PrivateWindow || Transient)
        {
            await app.RegularWindow(profile).ClearBrowsingStoresAsync(profile, kinds);
            return;
        }
        var stores = app.BrowsingDataStores(profile);
        await Task.WhenAll(stores.Select(async name =>
        {
            var target = await StoreProfileAsync(name);
            if (target.IsInPrivateModeEnabled || !target.ProfileName.Equals(name, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("The selected browsing data store changed.");
            await target.ClearBrowsingDataAsync(kinds);
        }));
    }

    internal void FollowHistory(Visit item, ModifierKeys modifiers)
    {
        if (History.Kept(item.Url) is not { } link) return;
        var other = modifiers.HasFlag(ModifierKeys.Control);
        var foreground = !other || modifiers.HasFlag(ModifierKeys.Shift);
        if (foreground && spreadPlace == SpreadPlace.History) CloseSpacesSpread();
        if (other) OpenTab(link.AbsoluteUri, Active?.Private == true, foreground: foreground);
        else if (Active is { Url: Address.History } tab)
        {
            var state = MarkdownFor(tab);
            state.Back.Push(new Uri(Address.History));
            state.Forward.Clear();
            ReplaceSurface(tab, state, link);
        }
        else Navigate(link.AbsoluteUri);
    }

    private Func<Key, ModifierKeys, bool>? historyPickKeys;
    private readonly List<Func<bool>> historyClearingPanels = [];

    private IEnumerable<ClosedWindows.Entry> ClosedWindowEntries => PrivateWindow || Transient ? [] :
        app.OneWindowClosedEntries(CurrentProfile).Where(entry => entry.Profile == CurrentProfile ||
            OneWindow.Members(entry.Session).Any(window => window.Spaces.Any(space => space.Profile == CurrentProfile)));

    private sealed record RecentlyClosedRow(string Title, Action Open);

    private static Expander RecentlyClosedExpander(IEnumerable<RecentlyClosedRow> entries, bool expanded)
    {
        var list = new StackPanel();
        foreach (var entry in entries)
        {
            var title = Design.Text(entry.Title);
            title.TextTrimming = TextTrimming.CharacterEllipsis;
            var row = Design.Button(title, "Reopen " + entry.Title, entry.Open);
            row.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            list.Children.Add(row);
        }
        var expander = new Expander
        {
            Header = Design.Text("Recently Closed", "Ink", 14), IsExpanded = expanded,
            Content = new ScrollViewer { Content = list, MaxHeight = 155, VerticalScrollBarVisibility = ScrollBarVisibility.Auto },
            Margin = new Thickness(3, 5, 3, 8)
        };
        AutomationProperties.SetName(expander, "Recently Closed");
        return expander;
    }

    internal bool TakeHistoryPickKey(Key key, ModifierKeys modifiers) => historyPickKeys?.Invoke(key, modifiers) == true;

    private void ShowHistoryPanel(DockPanel panel)
    {
        var library = VisitLibrary;
        var profileLibrary = Library;
        var profile = CurrentProfile;
        var selection = new HistoryPick();
        var list = new HistoryPageList<Visit>("History visits", item => item.At);
        var filter = HistorySearch(panel, "Search history", "Search everywhere you have been", "Clear history search");
        var recent = new StackPanel { Margin = new Thickness(22, 0, 22, 0) };
        var closedPages = new StackPanel();
        var archiveLink = new StackPanel();
        recent.Children.Add(closedPages);
        recent.Children.Add(archiveLink);
        DockPanel.SetDock(recent, Dock.Top);
        panel.Children.Add(recent);
        Guid[] closedIds = [];
        bool? offersArchive = null;
        WatchHistorySurface(panel, RefreshRecent);

        var count = Design.Text("", "Muted", 12);
        var normal = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right };
        var picking = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right, Visibility = Visibility.Collapsed };
        var actions = new Grid();
        actions.Children.Add(normal);
        actions.Children.Add(picking);
        var footer = HistoryFooter(panel, count, actions);
        FrameworkElement? clearingControls = null;
        ComboBox? clearRange = null;
        var clearing = false;
        var previousOffset = 0d;
        string[] order = [];
        Action? selectionChanged = null;
        var select = HistoryPill("Select", "Select history", () => { selection.Begin(); selectionChanged?.Invoke(); list.Focus(); });
        var all = HistoryPill("Select All", "Select all history", SelectAll);
        var remove = HistoryPill("Remove", "Remove selected history", () => Remove(selection.Picked), destructive: true);
        normal.Children.Add(select);
        normal.Children.Add(HistoryPill("Import…", "Import History", ImportHistory));
        normal.Children.Add(HistoryPill("Export…", "Export History", ExportHistory));
        normal.Children.Add(HistoryPill("Clear…", "Clear history", () => OpenClearing()));
        picking.Children.Add(all);
        picking.Children.Add(remove);
        picking.Children.Add(HistoryPill("Cancel", "Cancel history selection", Cancel));
        var empty = HistoryResults(panel, list);
        selectionChanged = UpdateSelection;

        bool IsCurrent() => !closed && profile == CurrentProfile && VisitLibrary == library;
        filter.TextChanged += (_, _) =>
        {
            previousOffset = 0;
            Reload(resetScroll: true);
        };
        panel.Loaded += (_, _) =>
        {
            historyPickKeys = Keys;
            historyClearingPanels.Add(OpenFromCommand);
            library.HistoryChanged += HistoryChanged;
            Reload();
        };
        panel.Unloaded += (_, _) =>
        {
            library.HistoryChanged -= HistoryChanged;
            historyClearingPanels.Remove(OpenFromCommand);
            if (historyPickKeys == Keys) historyPickKeys = null;
        };
        panel.PreviewKeyDown += (_, args) =>
        {
            if (Keys(args.Key, Keyboard.Modifiers)) args.Handled = true;
        };

        bool Keys(Key key, ModifierKeys modifiers)
        {
            if (!panel.IsKeyboardFocusWithin || Keyboard.FocusedElement is TextBoxBase) return false;
            if (clearing) return false;
            if (key == Key.A && modifiers == ModifierKeys.Control && order.Length > 0) SelectAll();
            else if (!selection.Picking) return false;
            else if (key is Key.Delete or Key.Back) Remove(selection.Picked);
            else if (key == Key.Escape) Cancel();
            else return false;
            return true;
        }

        bool OpenFromCommand()
        {
            if (!panel.IsVisible || !IsCurrent()) return false;
            if (spreadSurface != null && CanShowSpacesSpread && Prefs.SpacesSpreadPages && spreadOwnPage?.Child != panel)
                return false;
            OpenClearing();
            return true;
        }

        void OpenClearing()
        {
            if (!IsCurrent()) return;
            if (!clearing)
            {
                previousOffset = list.ScrollOffset;
                clearing = true;
                selection.Cancel();
                UpdateSelection();
                if (clearingControls == null)
                {
                    clearingControls = HistoryClearing(profile, library, BackFromClearing, out var range);
                    clearRange = range;
                    clearingControls.Margin = new Thickness(22, 12, 22, 12);
                    DockPanel.SetDock(clearingControls, Dock.Bottom);
                    panel.Children.Insert(panel.Children.IndexOf(footer), clearingControls);
                }
                footer.Visibility = Visibility.Collapsed;
                clearingControls.Visibility = Visibility.Visible;
            }
            _ = Dispatcher.BeginInvoke(DispatcherPriority.Background, () =>
            {
                if (clearing && clearRange?.IsVisible == true && IsActive) clearRange.Focus();
            });
        }

        void BackFromClearing()
        {
            clearing = false;
            if (clearingControls != null) clearingControls.Visibility = Visibility.Collapsed;
            footer.Visibility = Visibility.Visible;
            list.ScrollTo(previousOffset);
            RefreshRecent();
            filter.Focus();
        }

        void RefreshRecent()
        {
            if (!IsCurrent() || PrivateWindow || Transient) return;
            var windows = ClosedWindowEntries.Take(10).ToArray();
            var tabs = browser.RecentlyClosed.Take(10).ToArray();
            var ids = windows.Select(item => item.Id).Concat(tabs.Select(item => item.Id)).ToArray();
            if (!closedIds.SequenceEqual(ids))
            {
                var expanded = closedPages.Children.OfType<Expander>().FirstOrDefault()?.IsExpanded == true;
                closedIds = ids;
                closedPages.Children.Clear();
                if (ids.Length > 0)
                {
                    var rows = windows.Select(item => new RecentlyClosedRow($"Multiple Tabs ({item.TabCount})",
                        () => app.ReopenWindow(item.Id, profile))).Concat(tabs.Select(item =>
                        new RecentlyClosedRow(item.Title, () => ReopenPages(item.Id))));
                    closedPages.Children.Add(RecentlyClosedExpander(rows, expanded));
                }
            }
            var enabled = Prefs.CloseAfterHours > 0;
            if (offersArchive == enabled) return;
            offersArchive = enabled;
            archiveLink.Children.Clear();
            AddArchive(archiveLink);
        }

        void HistoryChanged() => Reload();

        void Reload(bool resetScroll = false)
        {
            if (!IsCurrent()) return;
            var rows = History.Everything(library.History, filter.Text).ToArray();
            order = rows.Select(row => row.Key).ToArray();
            selection.RetainVisible(order);
            list.SetRows(rows, MakeRow, resetScroll);
            empty.Label.Text = string.IsNullOrWhiteSpace(filter.Text) ? "Nothing yet." : "Nothing matches.";
            empty.Parent.Visibility = rows.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
            UpdateSelection();
        }

        void UpdateSelection()
        {
            var changed = selection.Picking != (picking.Visibility == Visibility.Visible);
            normal.Visibility = selection.Picking ? Visibility.Collapsed : Visibility.Visible;
            picking.Visibility = selection.Picking ? Visibility.Visible : Visibility.Collapsed;
            select.Visibility = order.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
            all.Visibility = selection.Picked.Count < order.Length ? Visibility.Visible : Visibility.Collapsed;
            remove.IsEnabled = selection.Picked.Count != 0;
            count.Text = selection.Picking ? $"{selection.Picked.Count:N0} selected" :
                order.Length == 1 ? "1 page" : $"{order.Length:N0} pages";
            foreach (var row in list.RealizedRows)
                row.Select(selection.Picking, selection.Picked.Contains(row.Key), animate: true);
            if (changed) HistoryFade(selection.Picking ? picking : normal, 1, from: 0);
        }

        void Cancel() { selection.Cancel(); selectionChanged?.Invoke(); list.Focus(); }
        void SelectAll() { selection.SelectAll(order); selectionChanged?.Invoke(); list.Focus(); }

        void Remove(IEnumerable<string> keys)
        {
            if (!IsCurrent()) return;
            var chosen = keys.ToArray();
            if (chosen.Length == 0) return;
            selection.Cancel();
            if (library.ForgetHistory(chosen) > 0) app.SaveHistoryRemoval(profile);
            selectionChanged?.Invoke();
            list.Focus();
        }

        HistoryPageRow MakeRow(Visit item, bool first, bool last)
        {
            var address = HistoryAddress(item.Url);
            var row = new HistoryPageRow(item.Key, item.Title.Length == 0 ? address : item.Title, address, item.At,
                HistoryMark(item.Url, address, profile, profileLibrary), first, last, mods => Open(item, mods),
                () => Remove([item.Key]), HistoryFade);
            row.Open.ToolTip = item.Url;
            row.Open.ContextMenu = Design.Menu([
                ("Open in a new tab", () => Open(item, ModifierKeys.Control | ModifierKeys.Shift, follow: true)),
                ("Open in a background tab", () => Open(item, ModifierKeys.Control, follow: true)),
                ("Copy address", () => CopyAddress(item.Url)),
                ("Copy clean address", () => CopyAddress(item.Url, true)),
                ("Remove from history", () => Remove([item.Key]))
            ]);
            row.MouseDown += (_, args) =>
            {
                if (args.ChangedButton != MouseButton.Middle) return;
                args.Handled = true;
                Open(item, ModifierKeys.Control | (Keyboard.Modifiers & ModifierKeys.Shift), follow: true);
            };
            row.Select(selection.Picking, selection.Picked.Contains(item.Key), animate: false);
            return row;
        }

        void Open(Visit item, ModifierKeys modifiers, bool follow = false)
        {
            if (!IsCurrent()) return;
            var control = modifiers.HasFlag(ModifierKeys.Control);
            var shift = modifiers.HasFlag(ModifierKeys.Shift);
            if (!follow && !clearing && (selection.Picking || shift && !control))
            {
                selection.Click(order, item.Key, control, shift);
                UpdateSelection();
                return;
            }
            selection.RememberAnchor(item.Key);
            FollowHistory(item, modifiers);
        }
    }

    private DockPanel BuildArchiveListing(Action dismiss, Action beforeOpen)
    {
        var library = Library;
        var profile = CurrentProfile;
        var body = new DockPanel();
        var header = new DockPanel { Margin = new Thickness(22, 18, 22, 14) };
        var close = Design.Button(Symbols.Draw("xmark", "Muted", 11), "Close archive", dismiss);
        close.MinHeight = close.Width = 22;
        close.Padding = new Thickness(0);
        DockPanel.SetDock(close, Dock.Right);
        header.Children.Add(close);
        var title = Design.Text("Archived Tabs", "Ink", 17);
        title.FontWeight = FontWeights.SemiBold;
        header.Children.Add(title);
        DockPanel.SetDock(header, Dock.Top);
        body.Children.Add(header);
        var filter = HistorySearch(body, "Search the tabs Search closed", "Search the tabs Search closed", "Clear archive search");

        var count = Design.Text("", "Muted", 12);
        var summary = new StackPanel { Orientation = Orientation.Horizontal };
        summary.Children.Add(count);
        var retention = Design.Text($"· kept for {Archive.Lifetime.TotalDays:0} days", "Faint", 12);
        retention.Margin = new Thickness(6, 0, 0, 0);
        summary.Children.Add(retention);
        Action? clearArchive = null;
        var clear = HistoryPill("Clear", "Clear archived tabs", () => clearArchive?.Invoke());
        clear.HorizontalAlignment = HorizontalAlignment.Right;
        HistoryFooter(body, summary, clear);
        var list = new HistoryPageList<Archived>("Archived tabs list", item => item.Closed);
        var empty = HistoryResults(body, list);
        clearArchive = Clear;
        filter.TextChanged += (_, _) => Reload(resetScroll: true);
        Reload();
        WatchArchive(body, library, IsCurrent, () => Reload());
        return body;

        bool IsCurrent() => !closed && !PrivateWindow && !Transient && profile == CurrentProfile && library == Library;

        void Reload(bool resetScroll = false)
        {
            if (!IsCurrent()) return;
            var rows = Archive.Listed(library.ArchivedTabs, filter.Text, DateTimeOffset.UtcNow).ToArray();
            list.SetRows(rows, MakeRow, resetScroll);
            empty.Label.Text = !string.IsNullOrWhiteSpace(filter.Text) ? "Nothing matches." : Prefs.CloseAfterHours == 0
                ? "Tabs never close by themselves (Settings › Tabs)." : "Nothing yet. Tabs Search closes for you land here.";
            empty.Parent.Visibility = rows.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
            count.Text = rows.Length == 1 ? "1 tab" : $"{rows.Length:N0} tabs";
            clear.Visibility = library.ArchivedTabs.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        }

        void Clear()
        {
            if (!IsCurrent() || library.ArchivedTabs.Count == 0) return;
            library.ClearArchive();
            app.Dirty();
            Reload();
            filter.Focus();
        }

        HistoryPageRow MakeRow(Archived item, bool first, bool last)
        {
            var address = HistoryAddress(item.Url);
            var site = Uri.TryCreate(item.Url, UriKind.Absolute, out var url) && url.Host.Length > 0
                ? WithoutWww(url.IdnHost) : address;
            var label = item.Title.Length == 0 ? address : item.Title;
            var row = new HistoryPageRow(item.Id.ToString(), label, site, item.Closed, HistoryMark(item.Url, site, profile, library),
                first, last, _ =>
                {
                    if (!Take()) return;
                    beforeOpen();
                    OpenTab(item.Url);
                }, () =>
                {
                    if (!Take()) return;
                    Reload();
                    (list.HasRows ? (FrameworkElement)list : filter).Focus();
                }, HistoryFade, "Reopen " + label);
            row.Open.ToolTip = "Open again in this space";
            return row;

            bool Take()
            {
                if (!IsCurrent() || !library.ArchivedTabs.Remove(item)) return false;
                app.Dirty();
                return true;
            }
        }
    }

    private static string HistoryAddress(string url) => WithoutWww(Uri.TryCreate(url, UriKind.Absolute, out var page)
        ? Address.Editable(page) : Address.Pretty(url));

    private static string WithoutWww(string address) => address.StartsWith("www.", StringComparison.OrdinalIgnoreCase)
        ? address[4..] : address;

    private FrameworkElement HistoryMark(string address, string display, string profile, Library library)
    {
        const double size = 16;
        var badge = new Border
        {
            Width = size, Height = size, CornerRadius = new CornerRadius(size * .22),
            VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 12, 0)
        };
        if (Prefs.SiteIcons && !PrivateWindow && Uri.TryCreate(address, UriKind.Absolute, out var url) &&
            url.Scheme is "http" or "https")
        {
            var icon = app.TileIcons.Cached(profile, url, library) ?? web.Values.FirstOrDefault(page =>
                !page.Tab.Private && !page.IsPeek && page.Profile == profile && page.Source == url && page.Favicon != null)?.Favicon;
            if (icon != null)
            {
                badge.Background = new ImageBrush(icon);
                return badge;
            }
        }
        var first = display.Length == 0 ? "•" : StringInfo.GetNextTextElement(display).ToUpperInvariant();
        var letter = Design.Text(first, "Muted", size * .56);
        letter.FontWeight = FontWeights.Medium;
        letter.HorizontalAlignment = HorizontalAlignment.Center;
        badge.Child = letter;
        Design.Use(badge, Border.BackgroundProperty, "Tile");
        return badge;
    }

    private static TextBox HistorySearch(DockPanel panel, string name, string prompt, string clearName)
    {
        var search = new DockPanel();
        var icon = Symbols.Draw("magnifyingglass", "Muted", 11);
        icon.Margin = new Thickness(0, 0, 8, 0);
        search.Children.Add(icon);
        var field = Design.Entry(name);
        field.Padding = new Thickness(0);
        field.MinHeight = 0;
        field.BorderThickness = new Thickness(0);
        field.Background = Brushes.Transparent;
        var clear = Design.Button(Symbols.Draw("xmark.circle.fill", "Faint", 11), clearName, () =>
        {
            field.Clear();
            field.Focus();
        });
        clear.Width = 16;
        clear.MinHeight = 0;
        clear.Padding = new Thickness(0);
        clear.Margin = new Thickness(8, 0, 0, 0);
        clear.Visibility = Visibility.Collapsed;
        DockPanel.SetDock(clear, Dock.Right);
        search.Children.Add(clear);
        var input = new Grid();
        var placeholder = Design.Text(prompt, "Muted", 13);
        placeholder.IsHitTestVisible = false;
        input.Children.Add(placeholder);
        input.Children.Add(field);
        search.Children.Add(input);
        var ground = new Border
        {
            Child = search, CornerRadius = new CornerRadius(10), Padding = new Thickness(12, 8, 12, 8),
            Margin = new Thickness(22, 0, 22, 14)
        };
        Design.Use(ground, Border.BackgroundProperty, "Wash");
        DockPanel.SetDock(ground, Dock.Top);
        panel.Children.Add(ground);
        field.TextChanged += (_, _) =>
        {
            clear.Visibility = field.Text.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
            placeholder.Visibility = field.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        };
        field.Loaded += (_, _) => _ = field.Dispatcher.BeginInvoke(DispatcherPriority.Background, () =>
        {
            if (field.IsVisible && Window.GetWindow(field)?.IsActive == true) field.Focus();
        });
        return field;
    }

    private static Button HistoryPill(string title, string name, Action click, bool destructive = false)
    {
        var label = Design.Text(title, "Ink", 11.5);
        if (destructive && !SystemParameters.HighContrast) label.Foreground = Brushes.IndianRed;
        var button = Design.Button(label, name, click, "Ground");
        button.Tag = new CornerRadius(20);
        button.MinHeight = 0;
        button.Padding = new Thickness(10, 5, 10, 5);
        button.Margin = new Thickness(3, 0, 0, 0);
        Design.Use(button, Control.BorderBrushProperty, "Hairline");
        return button;
    }

    private static Border HistoryFooter(DockPanel panel, FrameworkElement summary, FrameworkElement actions)
    {
        var foot = new DockPanel { Margin = new Thickness(22, 14, 22, 14) };
        DockPanel.SetDock(summary, Dock.Left);
        foot.Children.Add(summary);
        foot.Children.Add(actions);
        var rule = new Border { Child = foot, BorderThickness = new Thickness(0, 1, 0, 0) };
        Design.Use(rule, Border.BorderBrushProperty, "Hairline");
        DockPanel.SetDock(rule, Dock.Bottom);
        panel.Children.Add(rule);
        return rule;
    }

    private static void WatchHistorySurface(FrameworkElement surface, Action refresh)
    {
        var timer = new DispatcherTimer(DispatcherPriority.Background, surface.Dispatcher)
        {
            Interval = TimeSpan.FromMilliseconds(250)
        };
        timer.Tick += (_, _) => refresh();
        surface.Loaded += (_, _) => Update();
        surface.IsVisibleChanged += (_, _) => Update();
        surface.Unloaded += (_, _) => timer.Stop();

        void Update()
        {
            if (!surface.IsLoaded || !surface.IsVisible) { timer.Stop(); return; }
            refresh();
            timer.Start();
        }
    }

    private static (Border Parent, TextBlock Label) HistoryResults(DockPanel panel, ItemsControl list)
    {
        var results = new Grid { Margin = new Thickness(22, 0, 22, 18), VerticalAlignment = VerticalAlignment.Top };
        results.Children.Add(list);
        var empty = Design.Text("", "Muted", 13);
        empty.TextWrapping = TextWrapping.Wrap;
        var card = new Border
        {
            Child = empty, CornerRadius = new CornerRadius(11), BorderThickness = new Thickness(1),
            Padding = new Thickness(14, 18, 14, 18)
        };
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        Design.Use(card, Border.BackgroundProperty, "Ground");
        results.Children.Add(card);
        panel.Children.Add(results);
        return (card, empty);
    }

    private void HistoryFade(UIElement target, double to, double? from = null)
    {
        var start = from ?? target.Opacity;
        target.BeginAnimation(OpacityProperty, null);
        target.Opacity = to;
        if (start == to || !target.IsVisible || Prefs.InstantMotion || !SystemParameters.ClientAreaAnimation) return;
        target.BeginAnimation(OpacityProperty, new DoubleAnimation(start, to, TimeSpan.FromMilliseconds(140))
        {
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }, FillBehavior = FillBehavior.Stop
        });
    }

    private sealed class HistoryPageList<T> : ItemsControl
    {
        private readonly Func<T, DateTimeOffset> date;
        private Func<T, bool, bool, HistoryPageRow>? makeRow;
        private ScrollViewer? scroll;
        private List<object> lines = [];
        private static readonly ControlTemplate Scrolling = MakeScrollTemplate();
        private static readonly ItemsPanelTemplate Lines = new(new FrameworkElementFactory(typeof(VirtualizingStackPanel)));
        private sealed record Heading(DateTime Day, bool First);
        private sealed record Line(T Item, bool First, bool Last);

        internal HashSet<HistoryPageRow> RealizedRows { get; } = [];
        internal bool HasRows => Items.Count > 0;
        internal double ScrollOffset => scroll?.VerticalOffset ?? 0;

        internal void ScrollTo(double offset) => scroll?.ScrollToVerticalOffset(offset);

        internal HistoryPageList(string name, Func<T, DateTimeOffset> date)
        {
            this.date = date;
            Focusable = true;
            MaxHeight = 420;
            Margin = new Thickness(0, 0, 0, 2);
            Template = Scrolling;
            ItemsPanel = Lines;
            VirtualizingPanel.SetIsVirtualizing(this, true);
            VirtualizingPanel.SetVirtualizationMode(this, VirtualizationMode.Recycling);
            VirtualizingPanel.SetScrollUnit(this, ScrollUnit.Pixel);
            AutomationProperties.SetName(this, name);
        }

        internal void SetRows(T[] rows, Func<T, bool, bool, HistoryPageRow> makeRow, bool resetScroll)
        {
            this.makeRow = makeRow;
            var offset = resetScroll ? 0 : ScrollOffset;
            var lines = new List<object>(rows.Length);
            for (var start = 0; start < rows.Length;)
            {
                var day = date(rows[start]).LocalDateTime.Date;
                var end = start + 1;
                while (end < rows.Length && date(rows[end]).LocalDateTime.Date == day) end++;
                lines.Add(new Heading(day, start == 0));
                for (var index = start; index < end; index++)
                    lines.Add(new Line(rows[index], index == start, index + 1 == end));
                start = end;
            }
            if (!this.lines.SequenceEqual(lines))
            {
                this.lines = lines;
                ItemsSource = lines;
                ScrollTo(offset);
            }
            else if (resetScroll) ScrollTo(0);
            Visibility = rows.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        }

        public override void OnApplyTemplate()
        {
            base.OnApplyTemplate();
            scroll = GetTemplateChild("Scroll") as ScrollViewer;
        }

        protected override DependencyObject GetContainerForItemOverride() => new ContentControl
        {
            Focusable = false, HorizontalContentAlignment = HorizontalAlignment.Stretch
        };

        protected override bool IsItemItsOwnContainerOverride(object item) => false;

        protected override void PrepareContainerForItemOverride(DependencyObject element, object item)
        {
            var container = (ContentControl)element;
            if (item is Heading heading)
            {
                var today = DateTime.Today;
                var day = Design.Text(heading.Day == today ? "Today" : heading.Day == today.AddDays(-1)
                    ? "Yesterday" : heading.Day.ToString("d MMMM"), "Muted", 11.5);
                day.FontWeight = FontWeights.Medium;
                day.Margin = new Thickness(2, heading.First ? 0 : 14, 0, 6);
                container.Content = day;
            }
            else if (item is Line line && makeRow != null)
            {
                var row = makeRow(line.Item, line.First, line.Last);
                container.Content = row;
                RealizedRows.Add(row);
            }
        }

        protected override void ClearContainerForItemOverride(DependencyObject element, object item)
        {
            var container = (ContentControl)element;
            if (container.Content is HistoryPageRow row) RealizedRows.Remove(row);
            container.Content = null;
        }

        private static ControlTemplate MakeScrollTemplate()
        {
            var scroll = new FrameworkElementFactory(typeof(ScrollViewer), "Scroll");
            scroll.SetValue(ScrollViewer.CanContentScrollProperty, true);
            scroll.SetValue(ScrollViewer.VerticalScrollBarVisibilityProperty, ScrollBarVisibility.Auto);
            scroll.SetValue(ScrollViewer.HorizontalScrollBarVisibilityProperty, ScrollBarVisibility.Disabled);
            scroll.AppendChild(new FrameworkElementFactory(typeof(ItemsPresenter)));
            return new ControlTemplate(typeof(ItemsControl)) { VisualTree = scroll };
        }
    }

    private sealed class HistoryPageRow : Grid
    {
        private static readonly ControlTemplate RowButton = MakeRowButton();
        private readonly Border hover;
        private readonly Grid indicator;
        private readonly FrameworkElement ring;
        private readonly Grid check;
        private readonly Grid trailing;
        private readonly Button remove;
        private readonly TextBlock clock;
        private readonly Action<UIElement, double, double?> fade;
        private bool picking;
        private bool picked;
        internal string Key { get; }
        internal Button Open { get; }

        internal HistoryPageRow(string key, string title, string address, DateTimeOffset at, FrameworkElement mark,
            bool first, bool last, Action<ModifierKeys> open, Action forget, Action<UIElement, double, double?> fade,
            string? name = null)
        {
            Key = key;
            this.fade = fade;
            var radius = new CornerRadius(first ? 11 : 0, first ? 11 : 0, last ? 11 : 0, last ? 11 : 0);
            var outline = new Border
            {
                CornerRadius = radius, BorderThickness = new Thickness(1, first ? 1 : 0, 1, last ? 1 : 0),
                IsHitTestVisible = false
            };
            Design.Use(outline, Border.BorderBrushProperty, "Hairline");
            hover = new Border { CornerRadius = radius, Opacity = 0, IsHitTestVisible = false };
            Design.Use(hover, Border.BackgroundProperty, "Hover");
            Children.Add(hover);

            var surface = new Grid { Margin = new Thickness(0, first ? 0 : 1, 0, 0) };
            Children.Add(surface);
            if (!first)
            {
                var rule = new Border
                {
                    Height = 1, VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(14, 0, 1, 0),
                    IsHitTestVisible = false
                };
                Design.Use(rule, Border.BackgroundProperty, "Hairline");
                Children.Add(rule);
            }

            var content = new DockPanel();
            ring = Symbols.Draw("circle", "Muted", 16);
            check = new Grid { Width = 16, Height = 16 };
            var fill = new Ellipse { Width = 14, Height = 14 };
            Design.Use(fill, Shape.FillProperty, "Ink");
            check.Children.Add(fill);
            check.Children.Add(Symbols.Draw("checkmark", "Ground", 9));
            indicator = new Grid { Width = 16, Margin = new Thickness(0, 0, 12, 0), VerticalAlignment = VerticalAlignment.Center };
            indicator.Children.Add(ring);
            indicator.Children.Add(check);
            content.Children.Add(indicator);
            content.Children.Add(mark);

            clock = Design.Text(at.LocalDateTime.ToShortTimeString(), "Muted", 11.5);
            Typography.SetNumeralAlignment(clock, FontNumeralAlignment.Tabular);
            clock.HorizontalAlignment = HorizontalAlignment.Right;
            var removeText = Design.Text("Remove", "Ink", 11.5);
            if (!SystemParameters.HighContrast) removeText.Foreground = Brushes.IndianRed;
            remove = Design.Button(removeText, "Remove " + title, forget, "Wash");
            remove.Tag = new CornerRadius(20);
            remove.MinHeight = 0;
            remove.Padding = new Thickness(8, 4, 8, 4);
            remove.HorizontalAlignment = HorizontalAlignment.Right;
            remove.VerticalAlignment = VerticalAlignment.Center;
            trailing = new Grid { Margin = new Thickness(8, 0, 0, 0) };
            trailing.Children.Add(clock);
            DockPanel.SetDock(trailing, Dock.Right);
            content.Children.Add(trailing);
            var labels = new StackPanel();
            labels.Children.Add(Design.Text(title, "Ink", 13));
            var site = MiddleEllipsis(address);
            site.Margin = new Thickness(0, 2, 0, 0);
            labels.Children.Add(site);
            content.Children.Add(labels);

            Open = Design.Button(content, name ?? title, () => open(Keyboard.Modifiers));
            Open.Template = RowButton;
            Open.Padding = new Thickness(14, 9, 14, 9);
            Open.MinHeight = 0;
            surface.Children.Add(Open);
            // The action sits beside the row button in the visual tree, so clicking it only removes.
            var action = new Grid { HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 0, 14, 0) };
            // Reserve the action's width so the address stays still on hover.
            var placeholder = new Border { Visibility = Visibility.Hidden };
            placeholder.SetBinding(WidthProperty, new Binding(nameof(ActualWidth)) { Source = remove });
            trailing.Children.Add(placeholder);
            action.Children.Add(remove);
            surface.Children.Add(action);
            Children.Add(outline);
            MouseEnter += (_, _) => Refresh(animate: true);
            MouseLeave += (_, _) => Refresh(animate: true);
            IsKeyboardFocusWithinChanged += (_, _) => Refresh(animate: true);
            Select(false, false, animate: false);
        }

        internal void Select(bool picking, bool picked, bool animate)
        {
            var entering = picking && !this.picking;
            this.picking = picking;
            this.picked = picked;
            indicator.Visibility = picking ? Visibility.Visible : Visibility.Collapsed;
            check.Visibility = picked ? Visibility.Visible : Visibility.Collapsed;
            ring.Visibility = picked ? Visibility.Collapsed : Visibility.Visible;
            trailing.Visibility = picking ? Visibility.Collapsed : Visibility.Visible;
            AutomationProperties.SetItemStatus(Open, !picking ? "" : picked ? "Selected" : "Not selected");
            if (entering && animate) fade(indicator, 1, 0);
            Refresh(animate);
        }

        private void Refresh(bool animate)
        {
            var pointing = IsMouseOver || IsKeyboardFocusWithin;
            var showRemove = !picking && pointing;
            remove.Visibility = showRemove ? Visibility.Visible : Visibility.Hidden;
            clock.Visibility = showRemove ? Visibility.Hidden : Visibility.Visible;
            var opacity = picked || pointing ? 1 : 0;
            if (animate) fade(hover, opacity, null);
            else hover.Opacity = opacity;
        }

        private static TextBlock MiddleEllipsis(string address)
        {
            var site = Design.Text(address, "Muted", 11.5);
            AutomationProperties.SetName(site, address);
            site.SizeChanged += (_, args) =>
            {
                if (!args.WidthChanged) return;
                var width = args.NewSize.Width;
                var type = new Typeface(site.FontFamily, site.FontStyle, site.FontWeight, site.FontStretch);
                var dpi = VisualTreeHelper.GetDpi(site).PixelsPerDip;
                double Measure(string text) => new FormattedText(text, CultureInfo.CurrentCulture, site.FlowDirection,
                    type, site.FontSize, Brushes.Black, dpi).WidthIncludingTrailingWhitespace;

                if (Measure(address) <= width) { site.Text = address; return; }
                var offsets = StringInfo.ParseCombiningCharacters(address);
                var low = 0;
                var high = offsets.Length - 1;
                var result = "…";
                while (low <= high)
                {
                    var keep = (low + high) / 2;
                    var prefix = (keep + 1) / 2;
                    var suffix = keep / 2;
                    var shortened = address[..offsets[prefix]] + "…" + (suffix == 0 ? "" : address[offsets[^suffix]..]);
                    if (Measure(shortened) <= width) { result = shortened; low = keep + 1; }
                    else high = keep - 1;
                }
                site.Text = result;
            };
            return site;
        }

        private static ControlTemplate MakeRowButton()
        {
            var grid = new FrameworkElementFactory(typeof(Grid));
            grid.SetValue(Panel.BackgroundProperty, Brushes.Transparent);
            var content = new FrameworkElementFactory(typeof(ContentPresenter));
            content.SetBinding(MarginProperty, new Binding(nameof(Control.Padding)) { RelativeSource = RelativeSource.TemplatedParent });
            grid.AppendChild(content);
            var border = new FrameworkElementFactory(typeof(Border), "Focus");
            border.SetValue(Border.BorderThicknessProperty, new Thickness(1));
            border.SetValue(Border.CornerRadiusProperty, new CornerRadius(5));
            border.SetValue(IsHitTestVisibleProperty, false);
            grid.AppendChild(border);
            var template = new ControlTemplate(typeof(Button)) { VisualTree = grid };
            var focus = new Trigger { Property = IsKeyboardFocusedProperty, Value = true };
            focus.Setters.Add(new Setter(Border.BorderBrushProperty, new DynamicResourceExtension("Muted"), "Focus"));
            template.Triggers.Add(focus);
            return template;
        }

    }
}
