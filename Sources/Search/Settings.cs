using System.Globalization;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Win32;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class WpfSettings : UserControl
{
    private readonly App app;
    private readonly BrowserWindow browser;
    private readonly TextBox search = Design.Entry("Find a setting");
    private readonly StackPanel pages = new();
    private readonly Dictionary<string, (Button Button, FrameworkElement Icon, TextBlock Label, Border Badge, TextBlock Count)> pageButtons = new();
    private const double RailWidth = 196;
    private readonly TranslateTransform selectionOffset = new();
    private readonly Border selection = new()
    {
        Height = 30, VerticalAlignment = VerticalAlignment.Top, IsHitTestVisible = false,
        CornerRadius = new CornerRadius(8)
    };
    private readonly TextBlock compactCategory = Design.Text("General", "Ink", 12.5);
    // The feature-specific partials supply rows and auxiliary content here.
    private readonly StackPanel rows = new();
    private readonly StackPanel contentRows = new() { Margin = new Thickness(24, 0, 24, 24) };
    private readonly TextBlock pageTitle = Design.Text("", "Ink", 17);
    private readonly ContentControl pageIcon = new() { Margin = new Thickness(0, 0, 10, 0), IsHitTestVisible = false };
    private readonly ScrollViewer scroll = new() { Background = Brushes.Transparent, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    private readonly ScrollKept position;
    private readonly DispatcherTimer searchSettle;
    private readonly TextBlock message = Design.Text("", "Muted", 12);
    private string current = "General";
    private string renderedQuery = "";
    private readonly HashSet<string> expandedHelp = new();
    private bool installingExtension;
    private Preferences Prefs => app.Prefs;
    private static readonly (string Name, string Icon)[] Categories =
    [
        (WhatsNewPage, "sparkle"),
        ("General", "gearshape"), ("Appearance", "paintbrush"), ("Themes", "photo.artframe"), ("Tabs", "square.on.square"),
        ("Browsing", "globe"), ("Spaces & Pins", "square.stack"), ("Passwords", "key"), ("Privacy", "hand.raised"),
        ("Extensions", "puzzlepiece.extension"), ("Keyboard & Mouse", "keyboard"), ("About", "info.circle")
    ];
    internal static IEnumerable<string> PageNames => Categories.Select(page => page.Name);

    internal WpfSettings(BrowserWindow browser, App app)
    {
        this.app = app;
        this.browser = browser;
        if (PageNames.Contains(Prefs.SettingsPage)) current = Prefs.SettingsPage;
        FontFamily = new FontFamily("Segoe UI");
        SnapsToDevicePixels = true;
        ApplySettingsTheme();
        Design.Use(this, BackgroundProperty, "Ground");
        Design.Use(this, ForegroundProperty, "Ink");

        var frame = new DockPanel();
        var nav = new DockPanel { Width = RailWidth };
        AutomationProperties.SetAutomationId(nav, "SettingsRail");
        var rail = new Border { Child = nav, BorderThickness = new Thickness(0, 0, 1, 0) };
        Design.Use(rail, Border.BackgroundProperty, "SettingsRail");
        Design.Use(rail, Border.BorderBrushProperty, "Hairline");
        DockPanel.SetDock(rail, Dock.Left);
        frame.Children.Add(rail);
        var navTitle = Design.Text("Settings", "Ink", 13);
        navTitle.FontWeight = FontWeights.SemiBold;
        navTitle.Margin = new Thickness(18, 22, 12, 12);
        DockPanel.SetDock(navTitle, Dock.Top);
        nav.Children.Add(navTitle);
        var compactLine = new DockPanel();
        var chevron = Symbols.Draw("chevron.down", "Muted", 9);
        chevron.Margin = new Thickness(9, 0, 0, 0);
        DockPanel.SetDock(chevron, Dock.Right);
        compactLine.Children.Add(chevron);
        compactLine.Children.Add(compactCategory);
        Button? categories = null;
        categories = Design.Button(compactLine, "Settings categories", CompactMenu);
        categories.Margin = new Thickness(8, 8, 0, 8);
        DockPanel.SetDock(categories, Dock.Left);
        nav.Children.Add(categories);
        void CompactMenu()
        {
            var choices = new List<(string, Action?)>();
            foreach (var category in Categories) choices.Add((category.Name, () => SwitchTo(category.Name)));
            Design.ShowMenu(categories!, Design.Menu(choices));
        }
        var searchBox = new Grid();
        search.MinHeight = 0;
        search.FontSize = 12.5;
        search.Padding = new Thickness(27, 0, 28, 0);
        search.BorderThickness = new Thickness(0);
        search.Background = Brushes.Transparent;
        searchBox.Children.Add(search);
        var magnifier = Symbols.Draw("magnifyingglass", "Muted", 11);
        magnifier.HorizontalAlignment = HorizontalAlignment.Left;
        magnifier.Margin = new Thickness(9, 0, 0, 0);
        magnifier.IsHitTestVisible = false;
        searchBox.Children.Add(magnifier);
        var hint = Design.Text("Find a setting", "Muted", 12.5);
        hint.IsHitTestVisible = false;
        hint.Margin = new Thickness(27, 0, 33, 0);
        searchBox.Children.Add(hint);
        var key = Design.Text("Ctrl+F", "Muted", 10.5);
        key.HorizontalAlignment = HorizontalAlignment.Right;
        key.Margin = new Thickness(0, 0, 9, 0);
        key.IsHitTestVisible = false;
        searchBox.Children.Add(key);
        var clear = Design.Button(Symbols.Draw("xmark.circle.fill", "Muted", 11), "Clear settings search", () =>
        {
            search.Clear();
            FocusSearch();
        });
        clear.MinHeight = 0;
        clear.Padding = new Thickness(4);
        clear.HorizontalAlignment = HorizontalAlignment.Right;
        clear.VerticalAlignment = VerticalAlignment.Center;
        clear.Margin = new Thickness(0, 0, 4, 0);
        clear.Visibility = Visibility.Collapsed;
        searchBox.Children.Add(clear);
        var searchFrame = new Border
        {
            Margin = new Thickness(8, 0, 8, 12), CornerRadius = new CornerRadius(8),
            Height = 28, BorderThickness = new Thickness(1), Child = searchBox
        };
        AutomationProperties.SetAutomationId(searchFrame, "SettingsSearch");
        Design.Use(searchFrame, Border.BackgroundProperty, "Ground");
        Design.Use(searchFrame, Border.BorderBrushProperty, "Hairline");
        DockPanel.SetDock(searchFrame, Dock.Top);
        nav.Children.Add(searchFrame);
        selection.RenderTransform = selectionOffset;
        AutomationProperties.SetAutomationId(selection, "SettingsSelection");
        Design.Use(selection, Border.BackgroundProperty, "Ground");
        if (!SystemParameters.HighContrast)
            selection.Effect = new System.Windows.Media.Effects.DropShadowEffect
                { Opacity = .06, BlurRadius = 3, Direction = 270, ShadowDepth = 1 };
        var railContent = new Grid { Margin = new Thickness(8, 0, 8, 8) };
        railContent.Children.Add(selection);
        railContent.Children.Add(pages);
        BuildPageButtons();
        var navList = new ScrollViewer { Content = railContent, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        ScrollbarAdorner.UseColumnRail(navList);
        ScrollbarAdorner.UseColumnRail(scroll);
        nav.Children.Add(navList);
        categories.Visibility = Visibility.Collapsed;
        SizeChanged += (_, e) =>
        {
            var compact = e.NewSize.Width < 680;
            nav.Width = compact ? double.NaN : RailWidth;
            navTitle.Visibility = navList.Visibility = compact ? Visibility.Collapsed : Visibility.Visible;
            categories.Visibility = compact ? Visibility.Visible : Visibility.Collapsed;
            categories.MaxWidth = Math.Max(46, e.NewSize.Width * .44);
            searchFrame.Margin = compact ? new Thickness(8, 8, 8, 8) : new Thickness(8, 0, 8, 12);
            DockPanel.SetDock(rail, compact ? Dock.Top : Dock.Left);
            rail.BorderThickness = compact ? new Thickness(0, 0, 0, 1) : new Thickness(0, 0, 1, 0);
        };
        var pane = new Grid();
        var main = new DockPanel();
        var heading = new DockPanel { Margin = new Thickness(24, 44, 24, 18) };
        AutomationProperties.SetAutomationId(heading, "SettingsHeading");
        DockPanel.SetDock(pageIcon, Dock.Left);
        heading.Children.Add(pageIcon);
        pageTitle.FontWeight = FontWeights.SemiBold;
        AutomationProperties.SetHeadingLevel(pageTitle, AutomationHeadingLevel.Level1);
        AutomationProperties.SetLiveSetting(pageTitle, AutomationLiveSetting.Polite);
        heading.Children.Add(pageTitle);
        DockPanel.SetDock(heading, Dock.Top);
        main.Children.Add(heading);
        var column = new Grid
        {
            MaxWidth = OwnPageMetrics.settingsTabCap,
            HorizontalAlignment = HorizontalAlignment.Center
        };
        column.Children.Add(contentRows);
        pane.SizeChanged += (_, e) =>
        {
            var width = Math.Min(e.NewSize.Width, OwnPageMetrics.settingsWidth(e.NewSize.Width));
            column.Width = width;
            var inset = e.NewSize.Width < 440 ? 12 : 24;
            contentRows.Margin = new Thickness(inset, 0, inset, 24);
            heading.Margin = new Thickness((e.NewSize.Width - width) / 2 + inset, 44, (e.NewSize.Width - width) / 2 + inset, 18);
        };
        pane.Children.Add(main);
        frame.Children.Add(pane);
        message.Margin = new Thickness(24, 6, 24, 10);
        message.TextWrapping = TextWrapping.Wrap;
        AutomationProperties.SetLiveSetting(message, AutomationLiveSetting.Polite);
        var emptyMessage = new DataTrigger
        {
            Binding = new System.Windows.Data.Binding(nameof(TextBlock.Text)) { Source = message },
            Value = ""
        };
        emptyMessage.Setters.Add(new Setter(VisibilityProperty, Visibility.Collapsed));
        message.Style = new Style(typeof(TextBlock)) { Triggers = { emptyMessage } };
        DockPanel.SetDock(message, Dock.Bottom);
        main.Children.Add(message);
        rows.Margin = new Thickness(28, 32, 28, 32);
        scroll.Content = column;
        System.Windows.Automation.AutomationProperties.SetName(scroll, "Settings section");
        position = new ScrollKept(scroll, () => Prefs.WheelGlides && !Prefs.InstantMotion);
        main.Children.Add(scroll);
        Content = frame;
        searchSettle = new DispatcherTimer(DispatcherPriority.Background, Dispatcher) { Interval = TimeSpan.FromMilliseconds(120) };
        searchSettle.Tick += (_, _) => Render();
        search.TextChanged += (_, _) =>
        {
            var empty = search.Text.Length == 0;
            hint.Visibility = key.Visibility = empty ? Visibility.Visible : Visibility.Collapsed;
            clear.Visibility = empty ? Visibility.Collapsed : Visibility.Visible;
            searchSettle.Stop();
            if (string.IsNullOrWhiteSpace(search.Text)) Render();
            else searchSettle.Start();
        };
        Loaded += FocusOnOpen;
        // Refreshing chrome detaches the existing Settings view. A query can
        // arrive before the dispatcher delivers that old Unloaded event.
        Unloaded += (_, _) => { if (!IsLoaded) searchSettle.Stop(); };
        Loaded += (_, _) =>
        {
            if (renderedQuery != search.Text.Trim() && !searchSettle.IsEnabled) searchSettle.Start();
        };
        PreviewKeyDown += (_, args) =>
        {
            if (RecordShortcut(args)) return;
            if (args.Key == Key.F && Keyboard.Modifiers == ModifierKeys.Control) { FocusSearch(); args.Handled = true; }
            if (args.Key == Key.Escape && Keyboard.Modifiers == ModifierKeys.None)
            {
                if (shortcutHunt is { IsKeyboardFocusWithin: true } hunt && hunt.Text.Length != 0) hunt.Clear();
                else if (search.Text.Length != 0) search.Clear();
                else if (search.IsKeyboardFocusWithin)
                {
                    if (categories.IsVisible) categories.Focus();
                    else pageButtons[current].Button.Focus();
                }
                else browser.CloseSettings();
                args.Handled = true;
            }
        };
        Render();
    }

    private void FocusOnOpen(object sender, RoutedEventArgs args)
    {
        Loaded -= FocusOnOpen;
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (IsVisible && browser.IsActive) FocusSearch();
        });
    }

    internal bool KeepsKey(Key key, ModifierKeys modifiers) => IsKeyboardFocusWithin &&
        (shortcutRecording != null || (key, modifiers) is (Key.Escape, ModifierKeys.None) or (Key.F, ModifierKeys.Control));

    internal void FocusSearch()
    {
        search.Focus();
        search.SelectAll();
    }

    internal void Refresh()
    {
        ApplySettingsTheme();
        Render();
    }

    internal void SwitchTo(string page)
    {
        if (!pageButtons.ContainsKey(page)) return;
        message.Text = "";
        if (current != page) expandedHelp.Clear();
        current = page;
        if (Prefs.SettingsPage != page)
        {
            Prefs.SettingsPage = page;
            app.Dirty();
        }
        if (search.Text.Length == 0) Render();
        else search.Clear();
    }

    private void BuildPageButtons()
    {
        foreach (var category in Categories)
        {
            var name = category.Name;
            if (name is "Passwords" or "About")
            {
                var separator = Design.Line();
                separator.Margin = new Thickness(10, 7, 10, 9);
                pages.Children.Add(separator);
            }
            var content = new DockPanel();
            var icon = new Grid { Width = 16 };
            icon.Resources["PageInk"] = Brushes.Transparent;
            icon.Children.Add(Symbols.Draw(category.Icon, "PageInk", 13));
            var number = Design.Text("", "Ink", 10.5);
            number.FontWeight = FontWeights.Medium;
            var pill = new Border
            {
                Height = 17, Padding = new Thickness(6, 0, 6, 0), Child = number,
                CornerRadius = new CornerRadius(8.5), VerticalAlignment = VerticalAlignment.Center
            };
            Design.Use(pill, Border.BackgroundProperty, "Ground");
            DockPanel.SetDock(pill, Dock.Right);
            content.Children.Add(pill);
            content.Children.Add(icon);
            var text = Design.Text(name, "Muted", 13);
            text.Margin = new Thickness(8, 0, 0, 0);
            content.Children.Add(text);
            var button = Design.Button(content, name, () => SwitchTo(name));
            pageButtons.Add(name, (button, icon, text, pill, number));
            button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            button.Height = 30;
            button.Padding = new Thickness(9, 0, 9, 0);
            button.Margin = new Thickness(0, 0, 0, 2);
            pages.Children.Add(button);
        }
    }

    private void Render()
    {
        searchSettle.Stop();
        StopShortcutRecording();
        shortcutHunt = null;
        advancedDisclosure = null;
        var query = search.Text.Trim();
        var searching = query.Length != 0;
        compactCategory.Text = current;
        if (!searching && current == WhatsNewPage) app.MarkWhatsNewOpened();
        if (!searching || query != renderedQuery) position.Show(searching ? null : current);
        if (query != renderedQuery) expandedHelp.Clear();
        renderedQuery = query;
        pageTitle.Text = searching ? $"Settings matching “{query}”" : current;
        pageIcon.Visibility = searching ? Visibility.Collapsed : Visibility.Visible;
        if (!searching) pageIcon.Content = Symbols.Draw(Categories.First(page => page.Name == current).Icon, "Ink", 15);
        contentRows.Children.Clear();
        var counts = new Dictionary<string, int>();
        if (searching)
        {
            // The release notes sit first on the rail and last in search order.
            foreach (var (name, _) in Categories.Skip(1).Append(Categories[0]))
                counts[name] = AddPageContent(name, query);
            AddAlwaysOnNotes(query, counts);
            if (contentRows.Children.Count == 0)
            {
                var nothing = Design.Text("No setting called that. Try other words, like dark, tabs or video", "Muted");
                nothing.Margin = new Thickness(14, 11, 14, 11);
                nothing.TextWrapping = TextWrapping.Wrap;
                contentRows.Children.Add(SettingsCard(nothing));
            }
        }
        else
        {
            AddPageContent(current, "");
            destination = null;
        }
        var wasVisible = selection.IsVisible;
        selection.Visibility = searching ? Visibility.Hidden : Visibility.Visible;
        var y = 0d;
        foreach (FrameworkElement entry in pages.Children)
        {
            if (entry is not Button button)
            {
                y += entry.Height + entry.Margin.Top + entry.Margin.Bottom;
                continue;
            }
            var name = AutomationProperties.GetName(button);
            var (_, icon, text, badge, count) = pageButtons[name];
            var selected = !searching && name == current;
            if (selected) Design.Slide(selectionOffset, TranslateTransform.YProperty, y, glide: true, animate: wasVisible);
            if (selected) button.Resources["Hover"] = Brushes.Transparent;
            else button.Resources.Remove("Hover");
            icon.Resources["PageInk"] = FindResource(selected ? "Ink" : "Muted");
            Design.Use(text, TextBlock.ForegroundProperty, selected ? "Ink" : "Muted");
            text.FontWeight = selected ? FontWeights.SemiBold : FontWeights.Normal;
            text.Text = name == WhatsNewPage && app.HasUnreadWhatsNew ? name + " •" : name;
            var matches = counts.GetValueOrDefault(name);
            badge.Visibility = matches > 0 ? Visibility.Visible : Visibility.Collapsed;
            count.Text = matches.ToString(CultureInfo.CurrentCulture);
            ((FrameworkElement)button.Content).Opacity = searching && matches == 0 && !SystemParameters.HighContrast ? .4 : 1;
            AutomationProperties.SetItemStatus(button, searching
                ? matches switch { 0 => "No matches", 1 => "1 match", _ => $"{matches} matches" }
                : selected ? "Selected" : "");
            y += button.Height + button.Margin.Bottom;
        }
    }

    private void RenderCategory(string category, string query)
    {
        pendingSection = null;
        sectionTitle = null;
        sectionIcon = Categories.First(item => item.Name == category).Icon;
        var terms = query.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        bool Found(string title)
        {
            var text = $"{title} {category} {sectionTitle} {(renderingAdvanced ? "advanced" : "")}";
            return terms.All(term => term.Length == 1 ? Fuzzy.StartsWord(term, text) :
                text.Contains(term, StringComparison.OrdinalIgnoreCase));
        }
        bool MatchRow(string title, string words = "") => terms.Length == 0 ||
            Found($"{title} {RowPresentation(title).Detail} {words}");
        switch (category)
        {
            case WhatsNewPage:
                RenderWhatsNew(query);
                break;
            case "General":
                Section("Your browser", "\uE774");
                Button("Open links from other apps", DefaultBrowser.IsBrowserDefault
                    ? "Search is the default browser" : "Make Search the default browser", () => OpenDefaultApps(false));
                Choice("Email links open in", Prefs.EmailLinks, value => Prefs.EmailLinks = value,
                    "mailto webmail default mail app Gmail Outlook Fastmail Proton Mail");
                if (Prefs.EmailLinks != Webmail.WindowsDefault)
                    Button("Make Search open email links", DefaultBrowser.IsMailDefault
                        ? "Search is the default" : DefaultBrowser.MailHandlerName ?? "Open default apps",
                        () => OpenDefaultApps(true));
                Button("Bring things over", "Bring Things Over…", () => { search.Text = "import"; FocusSearch(); });
                Section("Sync and other devices", "\uE753");
                if (Found("Sync devices through a folder shared folder bookmarks spaces pins settings"))
                    AddFolderSyncSettings();
                Section("Downloads", "\uE896");
                Button("Download folder", "Change…", ChooseDownloads);
                if (!browser.PrivateWindow)
                {
                    if (Found("Profile download folder save to")) DestinationRow(false);
                    if (Prefs.UsesSpaces && Found("Space download folder save to")) DestinationRow(true);
                }
                Toggle("Ask where to save each download", Prefs.AskToSaveDownloads, value => { Prefs.AskToSaveDownloads = value; Render(); });
                Advanced(category, query, () =>
                {
                    Section("Windows and startup", "\uE8A7");
                    Toggle("Restore windows and tabs at launch", Prefs.RestoreSession, value => Prefs.RestoreSession = value);
                    Toggle("Start Search in the notification area", Prefs.LaunchInTray, value => Prefs.LaunchInTray = value);
                    Toggle("Confirm before exiting Search", Prefs.ConfirmQuit, value => Prefs.ConfirmQuit = value);
                    Choice("When the window closes", Prefs.CloseButton, value => Prefs.CloseButton = value);
                    Section("Import and export", "\uE8B7");
                    Button("Bring Search settings over", "Import settings", ImportSettings);
                    Button("Export Search settings", "Export settings", ExportSettings);
                    Button("Bring Search spaces, pins, folders and tabs over", "Import spaces", browser.ImportSearchSpaces);
                    Button("Export spaces", "Export spaces", browser.ExportSpaces);
                    Section("Downloads and local files", "\uE896");
                    if (Prefs.AskToSaveDownloads || query.Length != 0)
                        Toggle("Remember the last download folder in each space", Prefs.RememberDownloadFolder, value => Prefs.RememberDownloadFolder = value);
                    if (!Prefs.AskToSaveDownloads || query.Length != 0)
                        Toggle("Warn before downloading a file again", Prefs.WarnDownloadingTwice, value => Prefs.WarnDownloadingTwice = value);
                    Toggle("Always show the downloads button", Prefs.AlwaysShowDownloads, value => Prefs.AlwaysShowDownloads = value);
                    Toggle("Show download speed", Prefs.ShowDownloadSpeed, value => Prefs.ShowDownloadSpeed = value);
                    Toggle("Icons for a download's buttons", Prefs.DownloadIcons, value => Prefs.DownloadIcons = value);
                    Toggle("Show screenshots in Downloads", Prefs.ScreenshotsInDownloads, value =>
                    {
                        Prefs.ScreenshotsInDownloads = value;
                        Render();
                    });
                    if ((Prefs.ScreenshotsInDownloads || query.Length != 0) && Found("Screenshots folder capture directory"))
                    {
                        var folder = app.ScreenshotDownloadsFolder(Prefs.ScreenshotFolder);
                        var choices = new StackPanel { Orientation = Orientation.Horizontal };
                        choices.Children.Add(Design.Button("Change…", "Change Screenshots folder", () =>
                        {
                            using var picker = new Forms.FolderBrowserDialog { Description = "Screenshots folder", SelectedPath = folder };
                            if (picker.ShowDialog() != Forms.DialogResult.OK) return;
                            Prefs.ScreenshotFolder = picker.SelectedPath;
                            Changed();
                            Render();
                        }, "Tile"));
                        if (!string.IsNullOrEmpty(Prefs.ScreenshotFolder))
                            choices.Children.Add(Design.Button("Reset", "Use the Windows Screenshots folder", () =>
                            {
                                Prefs.ScreenshotFolder = "";
                                Changed();
                                Render();
                            }));
                        Row("Screenshots folder", choices, subrow: app.ScreenshotWatchError ?? folder);
                    }
                    Choice("Open Downloads", Prefs.DownloadsOpening, value => Prefs.DownloadsOpening = value);
                    Toggle("Preview Markdown files", Prefs.PreviewMarkdown, value => Prefs.PreviewMarkdown = value);
                });
                break;
            case "Appearance":
                Section("Light and dark", "circle.lefthalf.filled");
                if (Found("Appearance Look Light Dark Auto System theme mode")) AddLookCards();
                Toggle("Darken pages that stay light", Prefs.DarkenPages, value => Prefs.DarkenPages = value,
                    "darken bright pages in dark mode dusk night");
                Section("Window", "macwindow");
                var sideLayout = Prefs.Layout == TabLayout.Sidebar;
                var sideTitles = sideLayout && Prefs.Sidebar != SidebarState.Icons;
                var iconClose = sideLayout && (Prefs.Sidebar == SidebarState.Icons || Prefs.NarrowsToIcons);
                var needsIcons = iconClose ? null : "Only with Icons only or Narrow to icons";
                AddSwitchPanel("tabs.layout", "Tabs", query, Found,
                [
                    new("sidebar.icons.crossMiddle", "Close button in the middle of the icon", Prefs.IconCloseInMiddle,
                        value => Prefs.IconCloseInMiddle = value, "icons only center centre hover", needsIcons),
                    new("sidebar.icons.crossEvery", "Close button on every tab", Prefs.IconCloseOnEveryTab,
                        value => Prefs.IconCloseOnEveryTab = value, "icons only background tabs corner", needsIcons)
                ], PlacementCards, "tab placement top left right icons only compact vertical sidebar narrow favicons");
                if (sideLayout || query.Length != 0)
                    Toggle("Hide the column until the pointer reaches the edge", Prefs.HideSidebarUntilHover,
                        value => { Prefs.HideSidebarUntilHover = value; Render(); }, "auto hide sidebar", sideLayout);
                Toggle("Loading line along the page's top", Prefs.ShowLoadingLine, value => Prefs.ShowLoadingLine = value,
                    "progress bar spinner indicator load hidden sidebar folded arc");
                if ((sideLayout || query.Length != 0) && Found("The page as a rounded card edge to edge margin"))
                    AddPageCards(sideLayout);
                Section("Tabs", "\uE8D2");
                if (sideTitles || query.Length != 0)
                    Toggle("Roomier tabs", Prefs.RoomyTabs, value => { Prefs.RoomyTabs = value; Render(); }, enabled: sideTitles);
                if (sideTitles || query.Length != 0)
                    Toggle("What's playing in other tabs", Prefs.ShowsPlayer, value => Prefs.ShowsPlayer = value, "sidebar media music audio", sideTitles);
                Toggle("Show counts on pins", Prefs.ShowPinCounts, value => Prefs.ShowPinCounts = value,
                    "badge unread messages notifications pinned whatsapp");
                Toggle("Bigger pinned squares", Prefs.RoomySquares, value => Prefs.RoomySquares = value,
                    "small smaller favorites arc laptop", Prefs.ShowsPinSquares && Prefs.RoomyTabs);
                Choice("Pinned square corners", Prefs.PinCorner, value => Prefs.PinCorner = value, "boxy sharp round pin corners", Prefs.ShowsPinSquares);
                Choice("Pinned square size", Prefs.PinSize, value => Prefs.PinSize = value, "large compact zen tiles essentials", Prefs.ShowsPinSquares);
                Toggle("High contrast tab titles", Prefs.HighContrastTabs, value => Prefs.HighContrastTabs = value);
                Pair("Tabs show", "Letters", "Site icons", Prefs.SiteIcons, value => Prefs.SiteIcons = value,
                    "glyph show site icons on tabs favicon monogram");
                Section("Address bar", "\uE721");
                Toggle("Always show the address bar", Prefs.AlwaysShowAddress, value => { Prefs.AlwaysShowAddress = value; Render(); });
                Toggle("Ctrl+L opens the floating address field", Prefs.FloatingAddressOnCommand,
                    value => Prefs.FloatingAddressOnCommand = value, "address bar command", Prefs.AlwaysShowAddress);
                Toggle("A click on the address bar opens the floating field", Prefs.FloatingAddressOnClick,
                    value => Prefs.FloatingAddressOnClick = value, "floating address", Prefs.AlwaysShowAddress);
                Pair("Address bar position", "Sidebar", "Above the page", Prefs.AddressAbovePage,
                    value => { Prefs.AddressAbovePage = value; Render(); }, "place the address bar above the page",
                    Prefs.AlwaysShowAddress && Prefs.Layout == TabLayout.Sidebar);
                if (Prefs.Toolbar || query.Length != 0)
                    Toggle("A toolbar on each page in Split View", Prefs.PaneToolbars, value => Prefs.PaneToolbars = value,
                        "split addresses navigation pane toolbars", Prefs.Toolbar);
                Toggle("A toolbar for the page beside the Side Panel", Prefs.PanelBeside,
                    value => { Prefs.PanelBeside = value; Render(); }, "address bar side panel websites", Prefs.Toolbar);
                Toggle("Show Side Panel's toolbar", Prefs.PanelToolbar, value => Prefs.PanelToolbar = value,
                    "address bar side panel websites", Prefs.Toolbar && Prefs.PanelBeside);
                Toggle("Show only the site in the address bar", !Prefs.ShowFullAddress, value => Prefs.ShowFullAddress = !value,
                    "domain hide full address", Prefs.AlwaysShowAddress);
                Toggle("The address bar in the page's colour", Prefs.PageColourAddress, value => Prefs.PageColourAddress = value,
                    "toolbar colour color tint blend theme page colour dark Safari", Prefs.AlwaysShowAddress);
                Pair("Address width", "Small", "Medium", Prefs.AddressWidth == AddressWidth.Medium,
                    value => Prefs.AddressWidth = value ? AddressWidth.Medium : AddressWidth.Small,
                    "address bar url width wide", Prefs.AlwaysShowAddress && Prefs.Layout == TabLayout.AcrossTop);
                Section("Bookmarks and navigation", "\uE8A4");
                Toggle("Show the bookmarks bar", Prefs.ShowBookmarksBar, value => { Prefs.ShowBookmarksBar = value; Render(); });
                Toggle("Show the bookmarks bar in the sidebar", Prefs.BookmarksInSidebar,
                    value => { Prefs.BookmarksInSidebar = value; Render(); }, "bookmarks folders open inline",
                    Prefs.ShowBookmarksBar && Prefs.Layout == TabLayout.Sidebar);
                Advanced(category, query, () =>
                {
                    AddSwitchPanel("inspector.colors", InspectorTitle, query, Found,
                    [
                        new("inspector.chrome", "Chrome's colors in the Web Inspector", Prefs.InspectorChrome,
                            value => Prefs.InspectorChrome = value, "devtools console inspect chrome"),
                        new("inspector.dark", "Keep the Web Inspector dark", Prefs.InspectorDark,
                            value => Prefs.InspectorDark = value, "devtools console inspect dark")
                    ]);
                    var manualFold = sideLayout && !Prefs.HideSidebarUntilHover;
                    var navCount = (Prefs.ShowBack ? 1 : 0) + (Prefs.ShowForward ? 1 : 0) + (Prefs.ShowReload ? 1 : 0);
                    Section("The column", "sidebar.left");
                    ColumnSwitch("Slide the column in and out", Prefs.SlidesColumn, value => Prefs.SlidesColumn = value,
                        "smooth slide sidebar motion animate", sideLayout);
                    ColumnSwitch("Ctrl+S makes the column icons only", Prefs.FoldToIcons,
                        value => { Prefs.FoldToIcons = value; Render(); }, "collapse compact favicons hide sidebar", manualFold);
                    ColumnSwitch("Opened icons as one pill per tab", Prefs.OpenedIconPills, value => Prefs.OpenedIconPills = value,
                        "pill icons only hover titles close button speaker", manualFold && Prefs.FoldToIcons);
                    ColumnSwitch("Only Ctrl+S brings the folded column back", Prefs.FoldStaysPut, value => Prefs.FoldStaysPut = value,
                        "sidebar edge hidden hover folded stays", manualFold);
                    Toggle("Say when a link opens behind the folded column", Prefs.SaysOpenedBehind,
                        value => Prefs.SaysOpenedBehind = value, "background new tab notice");
                    ColumnSwitch("Keep the card in full screen", Prefs.CardsInFullScreen,
                        value => Prefs.CardsInFullScreen = value, "page rounded margin", sideLayout && Prefs.PageCard);
                    ColumnSwitch("Float the hidden column as a card", Prefs.FloatingColumn, value => Prefs.FloatingColumn = value,
                        "sidebar edge rounded", sideLayout && !Prefs.PageCard);
                    ColumnSwitch("Square window corners with the column folded away", Prefs.SquareFolded, value => Prefs.SquareFolded = value,
                        "sidebar window edge", sideLayout);
                    Toggle("Window buttons beside the tabs in full screen", Prefs.LightsInFullScreen,
                        value => Prefs.LightsInFullScreen = value, "traffic lights buttons window controls");
                    Toggle("Menu bar over the page in full screen", Prefs.MenuBarOverPage,
                        value => Prefs.MenuBarOverPage = value, "fullscreen overlay hover reveal window.menuBarOver");
                    ColumnSwitch("Buttons at the top", Prefs.ButtonsAtTop, value => Prefs.ButtonsAtTop = value,
                        "toolbar sidebar downloads", sideTitles);
                    ColumnSwitch("Space out back, forward and reload", Prefs.EvenNavigation, value => Prefs.EvenNavigation = value,
                        "sidebar narrow equally space navigation", sideTitles && !Prefs.Toolbar && navCount >= 2);
                    Toggle("Move the window by its top only", Prefs.ColumnStill, value => Prefs.ColumnStill = value, "sidebar drag background title bar");
                    ColumnSwitch("Arc-style sidebar", Prefs.ArcSidebar, value => Prefs.ArcSidebar = value, "arc sidebar layout", sideTitles);
                    ColumnSwitch("Extensions at the address", Prefs.ExtensionsAtAddress, value => Prefs.ExtensionsAtAddress = value,
                        "pinned extension rows", sideLayout && !Prefs.IconColumn && Prefs.AlwaysShowAddress && !Prefs.Toolbar);
                    ColumnSwitch("Sidebar button", Prefs.ShowSidebarButton, value => Prefs.ShowSidebarButton = value,
                        "show fold collapse toggle toolbar", sideTitles);
                    ColumnSwitch("Narrow to icons", Prefs.NarrowsToIcons, value =>
                    {
                        Prefs.NarrowsToIcons = value;
                        if (!value) Prefs.Narrowed = false;
                        Render();
                    }, "sidebar resize column strip", sideTitles);
                    ColumnSwitch("Back, forward and reload in the strip", Prefs.StripNavigation, value => Prefs.StripNavigation = value,
                        "sidebar narrow icons navigation", sideTitles && Prefs.NarrowsToIcons && !Prefs.Toolbar && navCount > 0);
                    ColumnSwitch("Spotify in the sidebar", Prefs.ShowsSpotifyPlayer, value => { Prefs.ShowsSpotifyPlayer = value; Render(); },
                        "sidebar music song", sideTitles);
                    if (sideTitles && Prefs.ShowsSpotifyPlayer || query.Length != 0)
                        Choice("Spotify row", Prefs.SpotifyRowStyle, value => Prefs.SpotifyRowStyle = value, "thin album art cover",
                            sideTitles && Prefs.ShowsSpotifyPlayer);

                    Section("Window", "\uE8A7");
                    Toggle(Scrollbars.Title, Prefs.ScrollbarsFade, value => Prefs.ScrollbarsFade = value,
                        "scrollbars.fade overlay hide auto hide when scrolling");

                    Section("Tabs across the top", "rectangle.topthird.inset.filled");
                    ColumnSwitch("Back, forward and reload on the left", Prefs.NavigationOnLeft,
                        value => Prefs.NavigationOnLeft = value, "toolbar buttons navigation", !sideLayout);
                    ColumnSwitch("Shorter tab bar", Prefs.CompactTabStrip, value => Prefs.CompactTabStrip = value,
                        "compact slim thin height padding toolbar", !sideLayout);

                    void ColumnSwitch(string name, bool on, Action<bool> set, string keywords, bool applies)
                    {
                        if (applies || query.Length != 0) Toggle(name, on, set, keywords, applies);
                    }

                    AddButtonSettings(Found);
                    Toggle("Extensions button at the top", Prefs.ExtensionsAtTop, value => Prefs.ExtensionsAtTop = value, "toolbar puzzle");
                    Section("Bookmarks bar", "bookmark");
                    Toggle("Show icons only on the bookmarks bar", Prefs.BookmarksIconsOnly,
                        value => Prefs.BookmarksIconsOnly = value, "favorites toolbar favicons compact", Prefs.ShowBookmarksBar);
                    Toggle("Show the bookmarks bar only on new tabs", Prefs.BookmarksNewTabOnly,
                        value => Prefs.BookmarksNewTabOnly = value, "favorites toolbar hide blank", Prefs.ShowBookmarksBar && !Prefs.SideBookmarks);
                    AddMotionSettings(query, Found);
                });
                break;
            case "Themes":
                Section("Home background", "photo.artframe");
                BeginSection();
                HomeThemeSettings();
                break;
            case "Tabs":
                Section("New tabs", "\uE710");
                Toggle("Show the Home bookmarks on a new tab", Prefs.HomeBookmarks, value => Prefs.HomeBookmarks = value,
                    "bookmarks grid blank tab", !Prefs.HomeTiles);
                Toggle("Your sites on a new tab", Prefs.HomeTiles, value => { Prefs.HomeTiles = value; Render(); },
                    "tiles favorite sites blank page");
                Toggle("Open sized pop-ups in small windows", Prefs.PopupWindows, value => Prefs.PopupWindows = value, "popup window");
                Edit("Open this address in new tabs", Prefs.HomePage, value =>
                {
                    if (value.Length != 0 && !Address.TryNavigate(value, out _) && Address.LocalFile(value) == null)
                    { message.Text = "Enter an address or leave it empty."; return false; }
                    Prefs.HomePage = value;
                    return true;
                });
                Choice("Open new tabs", Prefs.NewTabPosition, value => Prefs.NewTabPosition = value);
                Toggle("Ctrl+T opens after current too", Prefs.NewTabAfterCurrent, value => Prefs.NewTabAfterCurrent = value,
                    "new tab next to beside position order", Prefs.NewTabPosition == NewTabPlacement.BesideCurrent);
                Toggle("Ctrl+T always opens another tab", Prefs.NewTabEveryTime, value => Prefs.NewTabEveryTime = value,
                    "empty blank reuse safari");
                Toggle("Open private tabs in a separate window", Prefs.PrivateTabsInSeparateWindow,
                    value => Prefs.PrivateTabsInSeparateWindow = value, "incognito private browsing Ctrl Shift N");
                Toggle("New tabs are private", Prefs.NewTabsPrivate, value => Prefs.NewTabsPrivate = value, "incognito private browsing");
                Toggle("Load background tabs when you go to them", Prefs.LazyTabs, value => Prefs.LazyTabs = value,
                    "lazy load wait until selected");
                Toggle("Group Ctrl-clicked links", Prefs.GroupControlLinks, value => Prefs.GroupControlLinks = value,
                    "command click cmd click tab groups dia");
                Toggle("Links opened in front go beside their page", Prefs.FrontLinksBeside, value => Prefs.FrontLinksBeside = value,
                    "target blank new tab order next to opener", Prefs.NewTabPosition == NewTabPlacement.BesideCurrent);
                Section("Closing and switching", "\uE8BB");
                if (query.Length > 0)
                {
                    if (Found("Leave a new tab when the last tab closes tabs.newAfterLast"))
                        Row("Leave a new tab when the last tab closes", Design.Text(Prefs.NewTabAfterLast ? "On" : "Off", "Muted"));
                    if (Found("Ctrl+Z reopens a closed tab undo reopen closed tab cmd z restore tabs.undoReopens"))
                        Row("Ctrl+Z reopens a closed tab", Design.Text(Prefs.UndoReopensTab ? "On" : "Off", "Muted"));
                }
                Toggle("Swipe back closes a tab a link opened", Prefs.SwipeBackCloses, value => Prefs.SwipeBackCloses = value,
                    "gesture trackpad previous page history");
                Toggle("Closing a tab goes back to the one before", Prefs.CloseToPreviousTab, value => Prefs.CloseToPreviousTab = value);
                Section("The Ctrl+Tab switcher", "\uE8A7");
                Toggle("Ctrl+Tab goes to a link opened behind", Prefs.SwitcherBehindFirst,
                    value => Prefs.SwitcherBehindFirst = value, "tab switcher background most recent");
                Toggle("The Ctrl+Tab switcher leaves out pinned tabs", Prefs.SwitcherLeavesOutPins, value => Prefs.SwitcherLeavesOutPins = value);
                Toggle("Keys in the tab switcher", Prefs.SwitcherKeys, value => Prefs.SwitcherKeys = value,
                    "ctrl tab close reload mute keep note.switcher");
                Choice("Pins counted by Next Tab, Previous Tab and number shortcuts", Prefs.TabKeyPins, value => Prefs.TabKeyPins = value);
                Toggle("Number shortcuts always stay on the tab", Prefs.TabNumberStays, value => Prefs.TabNumberStays = value,
                    "Ctrl 1 toggle pin number again goes back");
                Section("Memory", "\uE708");
                AddSleepSettings(query, Found);
                Section("In the tab bar", "\uE8EF");
                Toggle("Show the address on the tab you're on", Prefs.ShowAddressOnActiveTab, value => Prefs.ShowAddressOnActiveTab = value);
                Section("Windows", "\uE8A7");
                Toggle("Same tabs in every window", Prefs.MirrorsTabs, value => { Prefs.MirrorsTabs = value; Render(); },
                    "mirrored tabs tabs.mirror");
                Toggle("Move the page to the window you're using", Prefs.MovesLivePages, value => Prefs.MovesLivePages = value,
                    "bring live pages here tabs.livePages", Prefs.MirrorsTabs);
                Toggle("Tabs dragged out open in a window without pins", Prefs.TabsOutPinless,
                    value => Prefs.TabsOutPinless = value, "move to new window hide pins tabs.outPinless");
                Advanced(category, query, () =>
                {
                    AddTabCloseSettings(query, Found);
                    AddTabMarks(query, Found);
                    AddTabClickSettings(query, Found);
                });
                break;
            case "Browsing":
                Section("Searching", "\uE721");
                if (Found("Search engine"))
                {
                    var all = SearchEngine.BuiltIn.ToList();
                    if (!all.Any(engine => engine == Prefs.Engine)) all.Add(Prefs.Engine);
                    Row("Search engine", Picker("Search engine", Prefs.Engine.Name,
                        all.Select<SearchEngine, (string, Action?)>(engine =>
                            (engine.Name, () => { Prefs.Engine = engine; Changed(); Render(); }))));
                }
                Edit("Custom search URL with %s", Prefs.Engine.Template, value =>
                {
                    if (SearchEngine.Custom(value) is not { } custom) { message.Text = "Use an HTTP or HTTPS URL containing %s."; return false; }
                    Prefs.Engine = custom;
                    return true;
                });
                Edit("Custom suggestion URL with %s", Prefs.Engine.Suggestions ?? "", value =>
                {
                    value = SearchEngine.Written(value);
                    if (value.Length > 0 && SearchEngine.Expand(value, "search")?.Scheme != "https")
                    { message.Text = "Use an HTTPS URL containing %s."; return false; }
                    Prefs.Engine = Prefs.Engine with { Suggestions = value.Length == 0 ? null : value };
                    return true;
                });
                if (Found("Shift+Enter searches with an alternate search engine"))
                {
                    var alternate = SearchEngine.BuiltIn.ToList();
                    if (Prefs.AlternateSearchEngine is { } custom && !alternate.Contains(custom)) alternate.Add(custom);
                    var options = alternate.Select<SearchEngine, (string, Action?)>(engine =>
                        (engine.Name, () => { Prefs.AlternateSearchEngine = engine; Changed(); Render(); })).ToList();
                    options.Insert(0, ("Off", () => { Prefs.AlternateSearchEngine = null; Changed(); Render(); }));
                    Row("Shift+Enter searches with", Picker("Alternate search engine", Prefs.AlternateSearchEngine?.Name ?? "Off", options));
                }
                Edit("Custom Shift+Enter search URL with %s", Prefs.AlternateSearchEngine?.Template ?? "", value =>
                {
                    if (value.Length == 0) { Prefs.AlternateSearchEngine = null; return true; }
                    if (SearchEngine.Custom(value) is not { } custom) { message.Text = "Use an HTTP or HTTPS URL containing %s."; return false; }
                    Prefs.AlternateSearchEngine = custom;
                    return true;
                });
                Toggle("Suggestions from your search engine", Prefs.SearchSuggestions, value => Prefs.SearchSuggestions = value);
                Toggle("Enter takes the top suggestion", Prefs.ReturnTakesTop, value => Prefs.ReturnTakesTop = value,
                    "return first row address history search");
                Button("Site shortcuts", "Add keyword", () => EditSiteSearch());
                foreach (var key in browser.Library.SiteSearches.Keys.ToList())
                    Button($"Site shortcut · {key}", "Edit " + key, () => EditSiteSearch(key));
                Section("Links", "\uE71B");
                if (Found("Open links from other apps in external small window quick look browser tab"))
                    Row("Open links from other apps in", Picker("Open links from other apps in",
                        Prefs.OpenLinksInLittle ? "A small window" : "A browser tab",
                        [("A small window", () => { Prefs.OpenLinksInLittle = true; Changed(); Render(); }),
                         ("A browser tab", () => { Prefs.OpenLinksInLittle = false; Changed(); Render(); })]));
                Toggle("Go to a tab that has the page", Prefs.LinksFindTabs, value => Prefs.LinksFindTabs = value,
                    "switch to tab already open duplicate existing tab");
                Toggle("Capture pages", Prefs.CapturesPages, value => { Prefs.CapturesPages = value; Render(); },
                    "screen shot capture selection image");
                Toggle("Copy captures only", Prefs.CopiesCapturesOnly, value => Prefs.CopiesCapturesOnly = value,
                    "screen shot clipboard", enabled: Prefs.CapturesPages);
                Toggle("Center matches when finding", Prefs.FindCenters, value => Prefs.FindCenters = value,
                    "find ctrl f center middle scroll animation");
                Section("Video", "\uE714");
                Choice("Auto-play", Prefs.Autoplay, value => Prefs.Autoplay = value, "autoplay sound videos");
                Pair("The floating video", "Search’s window", "Picture in picture", Prefs.FloatStyle == FloatStyle.System,
                    value => Prefs.FloatStyle = value ? FloatStyle.System : FloatStyle.Search, "picture in picture");
                Toggle("Float the video on its own", Prefs.FloatsOnLeave, value => Prefs.FloatsOnLeave = value,
                    "picture in picture when switching tabs");
                Toggle("Float video when Search is minimized", Prefs.FloatsAway, value => Prefs.FloatsAway = value,
                    "hidden out of sight video");
                Toggle("Show YouTube’s Skip Ad in floating video", Prefs.FloatYouTubeSkipAd, value => Prefs.FloatYouTubeSkipAd = value);
                Toggle("Minimize the floating video", Prefs.FloatMinimizes, value => Prefs.FloatMinimizes = value);
                Toggle("Flick the floating video to a corner", Prefs.FloatFlicks, value => Prefs.FloatFlicks = value);
                Toggle("Google Meet mini window", Prefs.MeetPiP, value => Prefs.MeetPiP = value);
                Toggle("Space and arrow keys control videos", Prefs.VideoKeys, value => Prefs.VideoKeys = value, "video keyboard spacebar seek");
                Section("Pages", "\uE7C3");
                if (Found("Page zoom default size scale")) PageZoomSetting();
                Toggle("Correct spelling as you type", Prefs.Autocorrect, value =>
                {
                    Prefs.Autocorrect = value;
                    _ = app.ApplyWebTypingPreference();
                }, "autocorrect automatic spelling corrections typing");
                if (Found("Show inline predictions suggestions Windows keyboard typing inlinePredictions"))
                    Row("Show inline predictions", Design.Button(Design.Text("Typing settings…"), "Open Windows typing settings",
                        () => App.OpenSystem(Typing.WindowsSettingsUri)));
                if (Found("Page refresh rate Pages at 120 Hz power display pages.120"))
                {
                    var monitor = new System.Windows.Interop.WindowInteropHelper(browser).Handle;
                    var info = Design.Text(FrameRate.Describe(FrameRateWindows.Read(monitor)), "Muted", 12);
                    info.TextWrapping = TextWrapping.Wrap;
                    info.MaxWidth = 315;
                    Row(FrameRate.Title, info);
                }
                PageCustomizationSettings(Found);
                Toggle("Full screen in this window", Prefs.FullScreenInWindow,
                    value => { Prefs.FullScreenInWindow = value; Render(); }, "fullscreen video");
                Toggle("Keep browsing in a separate window", Prefs.KeepsWindow,
                    value => { Prefs.KeepsWindow = value; Render(); }, "fullscreen video");
                Toggle("Press Esc twice to leave full screen", Prefs.EscapeTwice,
                    value => Prefs.EscapeTwice = value, "escape fullscreen");
                Section("Reading mode", "\uE736");
                Toggle("Reading mode follows light and dark", Prefs.ReaderFollowsLook, value => Prefs.ReaderFollowsLook = value);
                Toggle("Read the site's own Markdown", Prefs.ReadsTwins, value => Prefs.ReadsTwins = value,
                    "reading mode original article twin");
                Edit("Reading mode text size", Prefs.ReaderFontSize.ToString(CultureInfo.InvariantCulture),
                    value => SetNumber(value, 12, 32, number => Prefs.ReaderFontSize = number));
                AddTranslationSettings(Found);
                Toggle("Move and resize with Hide Elements", Prefs.HidingShapes, value => Prefs.HidingShapes = value,
                    "hide elements move resize drag size position zap arc boost");
                break;
            case "Spaces & Pins":
                Section("Coming from Arc?", "square.and.arrow.down");
                if (Found("Set Up Like Arc auto archive tabs after 12 hours floating new tab peek swipe back video pinned rows"))
                    ArcSetupRow();
                if (Found("Bring Arc's spaces and pins over import Arc sidebar"))
                    Row("Bring Arc's spaces and pins over", Design.Button(Design.Text("Bring Over…"),
                        "Import Arc sidebar", () => browser.ImportSpaces(false)));
                Section("Spaces and profiles", "rectangle.3.group");
                Toggle("Spaces", Prefs.UsesSpaces, on => { Prefs.UsesSpaces = on; Render(); }, "workspaces profiles");
                if (Found("Profiles new profile space rename order history sign-ins bookmarks")) ProfileRows();
                if (Found("Shared sign-ins signins.manage cookies sessions spaces")) SharedSignInsRow();
                Toggle("Send links to a space", Prefs.SendsLinksToSpaces, on => { Prefs.SendsLinksToSpaces = on; Render(); },
                    "air traffic control open in space routing default space everything else", Prefs.UsesSpaces);
                if (Prefs.UsesSpaces && Prefs.SendsLinksToSpaces) RoutingSettings(Found);
                if (Prefs.UsesSpaces)
                    Toggle("Ask which space for links from other apps", Prefs.AsksSpaceForLinks,
                        value => Prefs.AsksSpaceForLinks = value, "choose space which space links from other apps panel ask");
                Section("Pins", "\uE718");
                Toggle("Use the same tab across spaces", Prefs.PinsSameTab, value => Prefs.PinsSameTab = value);
                Toggle("Pinned rows", Prefs.ListPins, value => Prefs.ListPins = value);
                Toggle("Preview pins on hover", Prefs.PinPreviews, value => Prefs.PinPreviews = value,
                    "hover card glance peek thumbnail pinned gmail unread calendar arc");
                Toggle("Peek into folded folders and groups", Prefs.PinFolderPeek, value => Prefs.PinFolderPeek = value,
                    "arc collapsed preview hover list pinned folder recent tab group");
                Toggle("Preview every tab on hover", Prefs.TabPreviews, value => Prefs.TabPreviews = value,
                    "glance thumbnail peek tab previews", Prefs.PinPreviews && Prefs.Layout == TabLayout.Sidebar);
                Toggle("Listed pins as tiles", Prefs.ListedPinTiles, value => Prefs.ListedPinTiles = value, "zen essentials bare tile", Prefs.ShowsPinRows);
                Toggle("Folders in pinned rows", Prefs.PinFolders, value => Prefs.PinFolders = value, enabled: Prefs.ShowsPinRows);
                Button("New folder in pinned rows", "New Folder", () => browser.CreatePinFolder());
                Button("New live folder from an RSS or Atom feed", "New Live Folder", () => browser.AskForFeed());
                Toggle("Open pins stay under a folded folder", Prefs.PinFolderKeepsOpen, value => Prefs.PinFolderKeepsOpen = value, enabled: Prefs.ShowsPinRows);
                Toggle("A pinned row's cross deletes the pin", Prefs.PinCrossDeletes, value => Prefs.PinCrossDeletes = value);
                Toggle("A slash on a pinned row away from its page", Prefs.PinSlash, value => Prefs.PinSlash = value, "arc pinned row", Prefs.ShowsPinRows);
                Toggle("Ctrl-click on a pin opens a new tab", Prefs.PinControlNewTab, value => Prefs.PinControlNewTab = value);
                Toggle("Pins keep their site", Prefs.PinsGoHome || Prefs.PinsPeek,
                    value => Prefs.PinsGoHome = Prefs.PinsPeek = value, "pins.keep home peek different sites");
                Toggle("Links from pinned tabs open in a new tab", Prefs.PinLinksOpenTabs, value => Prefs.PinLinksOpenTabs = value);
                Button("Shared pins", "Manage shared pins", browser.ShowSharedPins);
                Toggle("New tab in a floating field", Prefs.FloatingNewTab, value => { Prefs.FloatingNewTab = value; Render(); },
                    "Ctrl+T float the address field in new tabs Arc");
                Section("The Ctrl+T field", "\uE721");
                Toggle("The field in the middle of the window", Prefs.FieldOnWindow, value => Prefs.FieldOnWindow = value,
                    "floating address center centre split pane");
                Toggle("A new tab's field higher up", Prefs.NewTabFieldHigh, value => Prefs.NewTabFieldHigh = value,
                    "empty tab field position higher top theme background picture");
                Toggle("Recent places in the new tab", Prefs.RecentInNewTab, value => Prefs.RecentInNewTab = value,
                    "history last visited Ctrl+T", Prefs.FloatingNewTab);
                Toggle("Bookmarks after places you've been", Prefs.BookmarksAfterHistory, value => Prefs.BookmarksAfterHistory = value,
                    "history order suggestions Ctrl+T Ctrl+L");
                Toggle("Ctrl+T finds your open tabs", Prefs.FindOpenTabsOnLaunch, value => Prefs.FindOpenTabsOnLaunch = value,
                    "Arc switch tab pins tab search", Prefs.FloatingNewTab);
                Toggle("Address bar commands", Prefs.AddressBarCommands, value => Prefs.AddressBarCommands = value);
                Section("Space options", "square.stack");
                Choice("When Search opens", Prefs.StartupMode, value => Prefs.StartupMode = value,
                    "restore session startup fresh window continue where you left off new tab page", Prefs.RestoreSession);
                Toggle("Profiles in one window", Prefs.ProfilesInOneWindow, value => Prefs.ProfilesInOneWindow = value,
                    "merge switch profiles keep spaces together");
                Toggle("Show a note after updates", Prefs.UpdateNote, value => Prefs.UpdateNote = value,
                    "what's new onboarding update release notes popup news.note");
                Toggle("Every space side by side", Prefs.SpacesSpread, value => { Prefs.SpacesSpread = value; Render(); },
                    "spaces all overview spread columns footer", Prefs.UsesSpaces && Prefs.Layout == TabLayout.Sidebar);
                Toggle("Search's own pages beside the spaces", Prefs.SpacesSpreadPages, value => Prefs.SpacesSpreadPages = value,
                    "bookmarks history settings downloads archive panels", Prefs.ShowsSpacesSpread && Prefs.Layout == TabLayout.Sidebar);
                Button("Space color or gradient", "Change appearance", browser.ColorSpace);
                Button("Space icon", "Change icon", browser.PickSpaceIcon);
                Toggle("Ctrl+1–9 switch spaces and Ctrl+Alt+1–9 switch tabs", Prefs.SpacesOnControl, value => Prefs.SpacesOnControl = value);
                Toggle("One button per space", Prefs.SpaceButtons, value => Prefs.SpaceButtons = value);
                Toggle("Other spaces as dots", Prefs.SpaceDots, value => Prefs.SpaceDots = value, enabled: Prefs.SpaceButtons);
                Toggle("A + after the last space", Prefs.SpacePlus, value => Prefs.SpacePlus = value, enabled: Prefs.SpaceButtons);
                Toggle("Spaces of every profile", Prefs.SpaceButtonsEveryProfile, value => Prefs.SpaceButtonsEveryProfile = value);
                Toggle("Space name above the tabs", Prefs.SpaceHeading, value => Prefs.SpaceHeading = value);
                Toggle("Wrap spaces at the ends", Prefs.WrapSpaces, value => Prefs.WrapSpaces = value);
                Button("Use a named space for related tabs", "New space", () => browser.CreateSpace(false));
                Button("Start signed out with separate cookies", "New space with separate sign-ins", () => browser.CreateSpace(false, true));
                Section("Import and export", "\uE8B7");
                Button("Bring Zen's spaces, pins and open tabs", "Import Zen session", () => browser.ImportSpaces(true));
                Button("Bring Ardia's spaces and pins", "Import Ardia session", browser.ImportArdia);
                Button("Bring Yab's spaces and pins", "Import Yab spaces", browser.ImportYab);
                Button("Bring Dia's spaces and pins", "Import Dia SQLite export", browser.ImportDia);
                Button("Import bookmarks from another browser", "Import HTML or ZIP", browser.ImportBookmarks);
                Button("Import bookmarks from a folder", "Choose folder", browser.ImportBookmarkFolder);
                Button("Import browser bookmarks", "Choose browser file", browser.ImportBrowserBookmarks);
                Button("Export bookmarks", "Export HTML", browser.ExportBookmarks);
                Button("Import browsing history", "Import History…", browser.ImportHistory);
                Button("Export browsing history", "Export History…", browser.ExportHistory);
                break;
            case "Passwords":
                Section("Passwords and forms", "\uE192");
                Toggle("Offer to save sign-ins", Prefs.SavePasswords, value => Prefs.SavePasswords = value);
                Toggle("Suggest strong passwords", Prefs.GeneratesPasswords, value => Prefs.GeneratesPasswords = value,
                    "passwords.generate generate new password sign up");
                PasswordProofSetting(Found);
                Toggle("Offer codes from Messages", Prefs.OffersMessageCodes, value => Prefs.OffersMessageCodes = value,
                    "passwords.messages paste copied verification code SMS Phone Link OTP 2FA");
                Toggle("Offer to fill addresses and other form fields", Prefs.NativeAutofill, value => Prefs.NativeAutofill = value);
                Button("Clear saved passwords in this profile", "Clear passwords", () => _ = ClearPasswords());
                break;
            case "Privacy":
                Section("Network", "\uE774");
                if (Found("Proxy HTTP SOCKS5 network.proxy server port")) AddProxySettings();
                Toggle("Let sites ask to read a MIDI keyboard", Prefs.WebMIDI, value => Prefs.WebMIDI = value,
                    "sites.midi music instrument permission input");
                Section("Tracking and filters", "\uEA18");
                Toggle("Block ads and trackers", Prefs.Shield, value => Prefs.Shield = value);
                ShieldSites(Found);
                Toggle("Use my own filters", Prefs.UsesCustomFilters, on =>
                {
                    Prefs.UsesCustomFilters = on;
                    Render();
                }, "custom filters uBlock Origin Adblock Plus subscriptions My filters");
                if (Prefs.UsesCustomFilters) ShieldFilters(Found);
                Section("Site permissions", "\uE72E");
                Toggle("Block automatic pop-ups", Prefs.BlockPopups, value => Prefs.BlockPopups = value);
                Toggle("Try HTTPS first", Prefs.TriesHTTPSFirst, value => Prefs.TriesHTTPSFirst = value,
                    "secure web connections privacy.httpsFirst");
                Toggle("Notice Wi-Fi sign-ins", Prefs.DetectsCaptivePortals, value => Prefs.DetectsCaptivePortals = value,
                    "captive portal network.captivePortal privacy.httpsFirst");
                Toggle("Let sites ask to send notifications", Prefs.SiteNotifications, value => Prefs.SiteNotifications = value,
                    "alerts push");
                if (Found("Camera, microphone, location and notifications permissions reset"))
                {
                    var records = new StackPanel();
                    Row("Camera, microphone, location and notifications", records, wide: true);
                    _ = ShowPermissions(records);
                }
                foreach (var site in Prefs.PopupSites.ToArray())
                    Button($"Pop-ups allowed for {site}", "Remove", () =>
                    {
                        Prefs.PopupSites.Remove(site);
                        Changed();
                        Render();
                    });
                Section("Privacy and history", "\uEA18");
                Toggle("Remove tracking parameters from copied addresses", Prefs.StripTracking, value => Prefs.StripTracking = value);
                Toggle("Send Global Privacy Control", Prefs.GlobalPrivacyControl, value => Prefs.GlobalPrivacyControl = value);
                Toggle("Stop trackers following you between sites", !Prefs.KeepsSignIns, value => Prefs.KeepsSignIns = !value,
                    "private tabs cookies tracking cross-site intelligent tracking prevention itp");
                Toggle("Remember browsing history", Prefs.SaveHistory, value => Prefs.SaveHistory = value);
                Section("Clear", "\uE74D");
                Button("Clear browsing history", "Clear History…", browser.ShowClearHistory);
                Button("Cookies and sign-ins", "Clear cookies", () => _ = ClearCookies());
                Button("Cache", "Clear cache", () => _ = ClearCache());
                Button("Clear cookies, site data and cache", "Clear site data", () => _ = ClearData());
                Button("Reset all site permissions", "Reset permissions", () => _ = ResetPermissions());
                break;
            case "Keyboard & Mouse":
                Section("Touchpad", "\uE815");
                Toggle("Trackpad taps on back and forward swipes", Prefs.SwipeTaps, value => Prefs.SwipeTaps = value,
                    "gesture touchpad haptic feedback");
                Toggle("Hold a swipe to pick from history", Prefs.HoldsSwipeHistory, value => Prefs.HoldsSwipeHistory = value,
                    "gesture trackpad touchpad back forward");
                Section("Navigation", "\uE765");
                Toggle("Tab highlights each item on a page", Prefs.TabHighlightsLinks, value => Prefs.TabHighlightsLinks = value,
                    "mouse and key habits tab key keyboard navigation highlight each item accessibility links focus");
                Toggle("Scroll with the middle button", Prefs.AutoScroll, value => Prefs.AutoScroll = value,
                    "mouse and key habits autoscroll middle click wheel");
                Toggle("Smooth scrolling with a mouse wheel", Prefs.WheelGlides, value => Prefs.WheelGlides = value,
                    "mouse and key habits wheel smooth notch logitech jumpy choppy");
                Section("Mouse and trackpad", "\uE962");
                Toggle("Peek at a link", Prefs.PeekLinks, value => { Prefs.PeekLinks = value; Render(); },
                    "peek at links preview shift click middle click");
                if (Prefs.PeekLinks || query.Length != 0)
                    Choice("Peek at link modifier", Prefs.PeekModifier, value => Prefs.PeekModifier = value, enabled: Prefs.PeekLinks);
                Toggle("Zoom with Ctrl and the mouse wheel", Prefs.WheelZoom, value => Prefs.WheelZoom = value);
                Toggle("Go back with the Backspace key", Prefs.BackspaceGoesBack, value => Prefs.BackspaceGoesBack = value);
                Toggle("Escape stops a page that is loading", Prefs.EscapeStopsLoading, value => Prefs.EscapeStopsLoading = value);
                Toggle("Bookmark in the right-click menu", Prefs.BookmarksFromMenu, value => Prefs.BookmarksFromMenu = value,
                    "bookmark page context menu tabs");
                Toggle("Keep media keys on a paused tab", Prefs.KeepsMediaKeys, value => Prefs.KeepsMediaKeys = value, "pause play music");
                Section("From any app", "\uE8A7");
                Toggle("Open the address field from any app", Prefs.GlobalLauncher, value =>
                {
                    Prefs.GlobalLauncher = value;
                    Prefs.LauncherShortcut ??= "";
                    Render();
                }, "launcher global hotkey shortcut");
                if (Found("Launcher key hotkey global shortcut from any app"))
                {
                    var current = Prefs.LauncherShortcut;
                    var change = Design.Button(Design.Text(string.IsNullOrEmpty(current) ? "Choose shortcut…" : current), "Launcher key", () =>
                    {
                        if (browser.AskText("Launcher shortcut (clear to remove)", string.IsNullOrEmpty(current)
                            ? LauncherKey.Suggested : current)?.Trim() is not { } value) return;
                        if (value.Length > 0 && LauncherKey.Parse(value) == null)
                        {
                            message.Text = "Choose a shortcut such as Ctrl+Shift+Space.";
                            return;
                        }
                        Prefs.LauncherShortcut = value;
                        Changed();
                        Render();
                    }, "Tile");
                    change.IsEnabled = Prefs.GlobalLauncher;
                    Row("Launcher key", change);
                }
                Toggle("Also with Search in front", Prefs.LauncherInSearch, value => Prefs.LauncherInSearch = value,
                    "launcher hotkey global shortcut", Prefs.GlobalLauncher);
                Toggle("Open in a small window", Prefs.LauncherLittle, value => Prefs.LauncherLittle = value,
                    "launcher little window quick look", Prefs.GlobalLauncher);
                Section("Shortcuts", "keyboard");
                Toggle("Single-key navigation", Prefs.SingleKeyNavigation, value => { Prefs.SingleKeyNavigation = value; Render(); },
                    "single key keyboard shortcuts J K D V Space or / when a page doesn't use the key");
                AddShortcutEditor(query, Found);
                Advanced(category, query, () =>
                {
                    Section("Peek and Split View", "\uE8A9");
                    var peeks = Prefs.PeekLinks || Prefs.PinsPeek;
                    if (peeks || query.Length != 0)
                    {
                        Toggle("Peek stays with its tab", Prefs.KeepPeeksOpen, value => Prefs.KeepPeeksOpen = value,
                            "stack return parked switch tabs", peeks);
                        Toggle("Mission Control for peeks", Prefs.PeekOverview, value => Prefs.PeekOverview = value,
                            "all previews cards overview grid", peeks);
                    }
                    Toggle("Alt-click a link opens it in Split View", Prefs.AltClickSplits, value => Prefs.AltClickSplits = value,
                        "option click split side by side");
                    Toggle("Controls over a page in Split View", Prefs.SplitControls, value => Prefs.SplitControls = value,
                        "split hover actions");
                    var sidebar = Prefs.Layout == TabLayout.Sidebar;
                    if (sidebar || query.Length != 0)
                        Toggle("Drop a tab onto another to split them", Prefs.SplitsOnDrop,
                            value => { Prefs.SplitsOnDrop = value; Render(); }, "drag split view", sidebar);
                    if (sidebar && Prefs.SplitsOnDrop || query.Length != 0)
                        Toggle("Splits side by side in the column", Prefs.SplitsSideBySide, value => Prefs.SplitsSideBySide = value,
                            "split view tab row one line", sidebar && Prefs.SplitsOnDrop);
                });
                break;
            case "Extensions":
                Section("Extensions", "puzzlepiece.extension");
                if (ProxyWindows.Active)
                {
                    if (Found("Extensions disabled proxy"))
                        Row("Extensions paused while using a proxy", Design.Button("Privacy", "Proxy settings", () => SwitchTo("Privacy"), "Tile"));
                    break;
                }
                if (Found("Where an extension runs site access permissions extensions.sites native messaging"))
                {
                    var hint = Design.Text("See requested sites in each extension’s details. Disable an extension to stop it on all sites.", "Muted", 12);
                    hint.TextWrapping = TextWrapping.Wrap;
                    hint.MaxWidth = 250;
                    Row("Where an extension runs", hint);
                }
                Button("Install from the Chrome Web Store", "Add extension…", () => _ = InstallStoreExtension());
                Button("Install a trusted unpacked Chromium extension", "Load unpacked", () => _ = LoadExtension());
                if (Found("Installed extensions site access compatibility extensions.sites"))
                {
                    var host = new StackPanel { Margin = new Thickness(0, 8, 0, 0) };
                    Section("Installed", "puzzlepiece.extension");
                    Row("Installed extensions", host, wide: true);
                    _ = FillExtensions(host, browser.Library);
                }
                break;
            case "About":
                if (query.Length == 0) AddAboutHeader();
                Section("Search", "\uE946");
                Button("Search for Windows", "Open project", () => App.OpenSystem("https://github.com/amichyrpi/Search"));
                RenderWhatsNewAbout(query);
                if (Found("Found something wrong? Send Feedback bug report"))
                    Row("Found something wrong?", Design.Button("Send Feedback", "Send Feedback", browser.WriteFeedback, "Tile"));
                AddOptInSettings(Found);
                Section("Updates", "\uE895");
                if (Found("Windows updates update distribution available version check auto install updates.auto updates.notice"))
                    AddUpdateSettings();
                if (app.Updates.SupportsAutomaticInstall)
                    Toggle("Install updates on its own", Prefs.InstallsUpdates, value => Prefs.InstallsUpdates = value,
                        "updates.auto automatic");
                if (app.Updates.HasProvider)
                    Toggle("Show when an update is ready", Prefs.ShowsUpdateReady, value =>
                    {
                        Prefs.ShowsUpdateReady = value;
                        Render();
                    }, "updates.notice notification");
                Section("Developer", "\uE943");
                Toggle("Enable Chromium developer tools", Prefs.EnableDeveloperTools, value => Prefs.EnableDeveloperTools = value);
                Toggle("Developer Mode for local sites", Prefs.DeveloperLocal, value => Prefs.DeveloperLocal = value,
                    "developer.local localhost .test cache inspector");
                Toggle("Let coding agents use Search", app.AgentsEnabled, value =>
                {
                    if (!app.SetAgentsEnabled(value)) message.Text = "Search couldn't open the local agent connection.";
                    Render();
                }, "developer mcp codex claude agents isolated tabs", !browser.PrivateWindow);
                if (app.AgentsEnabled)
                {
                    Button("Connect a coding agent", "Copy command", () => browser.CopyAgentCommand());
                    if (app.HasAgent) Button("Coding agent", "Stop Agent", app.StopAgent);
                }
                Toggle("Allow local test plans", Prefs.EnableLocalAutomation, value =>
                {
                    Prefs.EnableLocalAutomation = value;
                    Render();
                }, "bench automation let a script drive Search testing isolated tabs");
                if (browser.CanStartLocalAutomation)
                    Button("Run a test plan", "Review plan…", browser.ChooseLocalAutomationPlan);
                if (browser.IsLocalAutomationRunning)
                    Button("Running test plan", "Stop", browser.CancelLocalAutomation);
                Button("Browser data", "Open folder", () => App.OpenSystem(app.DataPath));
                break;
        }

        void Toggle(string title, bool value, Action<bool> set, string keywords = "", bool enabled = true)
        {
            if (!MatchRow(title, keywords)) return;
            var control = Design.Toggle(title, value);
            control.IsEnabled = enabled;
            control.Click += (_, _) => { set(control.IsChecked == true); Changed(); };
            Row(title, control);
        }

        void Pair(string title, string first, string second, bool right, Action<bool> set, string keywords, bool enabled = true)
        {
            if (!MatchRow(title, $"{first} {second} {keywords}")) return;
            var control = Design.Segmented(title, first, second, right, value => { set(value); Changed(); });
            control.IsEnabled = enabled;
            control.Opacity = enabled ? 1 : .45;
            Row(title, control);
        }

        void Choice<T>(string title, T value, Action<T> set, string keywords = "", bool enabled = true) where T : struct, Enum
        {
            if (!MatchRow(title, $"{keywords} {string.Join(" ", Enum.GetValues<T>().Select(Label))}")) return;
            var picker = Picker(title, Label(value), Enum.GetValues<T>().Select<T, (string, Action?)>(item =>
                (Label(item), () => { set(item); Changed(); Render(); })));
            picker.IsEnabled = enabled;
            Row(title, picker);
        }

        void Button(string title, string name, Action action)
        {
            if (MatchRow(title, name)) Row(title, Design.Button(Design.Text(name), name, action, "Tile"));
        }

        void Edit(string title, string value, Func<string, bool> save)
        {
            if (!MatchRow(title)) return;
            var input = Design.Entry(title, value);
            input.Width = 178;
            input.ToolTip = "Press Enter to save";
            input.PreviewKeyDown += (_, args) =>
            {
                if (args.Key != Key.Enter) return;
                if (save(input.Text.Trim())) Changed();
                args.Handled = true;
            };
            var editor = new DockPanel();
            var button = Design.Button("Save", "Save " + title, () => { if (save(input.Text.Trim())) Changed(); }, "Tile");
            DockPanel.SetDock(button, Dock.Right);
            editor.Children.Add(button);
            editor.Children.Add(input);
            Row(title, editor);
        }
    }

    private static Button Picker(string title, string active, IEnumerable<(string, Action?)> options)
    {
        var line = new DockPanel();
        var arrow = Symbols.Draw("chevron.down", "Muted", 9);
        arrow.Margin = new Thickness(12, 0, 0, 0);
        DockPanel.SetDock(arrow, Dock.Right);
        line.Children.Add(arrow);
        line.Children.Add(Design.Text(active, "Ink", 12));
        Button? button = null;
        button = Design.Button(line, title, () => Design.ShowMenu(button!, Design.Menu(options)), "Tile");
        button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        button.MinWidth = 128;
        return button;
    }

    private FrameworkElement PlacementCards()
    {
        var choices = new WrapPanel();
        Preview("Top", TabLayout.AcrossTop, SidebarState.Full, false, Prefs.Layout == TabLayout.AcrossTop);
        Preview("Left", TabLayout.Sidebar, SidebarState.Full, false,
            Prefs.Layout == TabLayout.Sidebar && !Prefs.SidebarOnRight && Prefs.Sidebar == SidebarState.Full);
        Preview("Right", TabLayout.Sidebar, SidebarState.Full, true,
            Prefs.Layout == TabLayout.Sidebar && Prefs.SidebarOnRight && Prefs.Sidebar == SidebarState.Full);
        Preview("Icons only", TabLayout.Sidebar, SidebarState.Icons, Prefs.SidebarOnRight,
            Prefs.Layout == TabLayout.Sidebar && Prefs.Sidebar == SidebarState.Icons);
        return choices;

        void Preview(string label, TabLayout layout, SidebarState state, bool right, bool selected)
        {
            choices.Children.Add(LayoutPreview(label, layout, state, right, selected, () =>
            {
                Prefs.Layout = layout;
                Prefs.Sidebar = state;
                Prefs.Narrowed = false;
                Prefs.SidebarOnRight = right;
                Changed();
                Render();
            }));
        }
    }

    private void AddPageCards(bool enabled)
    {
        var choices = new WrapPanel { IsEnabled = enabled };
        Preview("As a card", true);
        Preview("Edge to edge", false);
        Row("The page as a card", choices, wide: true);

        void Preview(string label, bool card)
        {
            choices.Children.Add(PagePreview(label, card, Prefs.PageCard == card, () =>
            {
                Prefs.PageCard = card;
                Changed();
                Render();
            }));
        }
    }

    private void ArcSetupRow()
    {
        const string title = "Set Up Like Arc";
        if (Prefs.CanUndoArc())
        {
            Row(title, Design.Button(Design.Text("Undo"), "Undo Arc setup", () =>
            {
                if (!Prefs.UndoArc()) { Render(); return; }
                Changed();
                Render();
                message.Text = "Put back as it was";
            }));
        }
        else if (Prefs.LooksLikeArc()) Row(title, Design.Text("Set up", "Muted", 11));
        else Row(title, Design.Button(Design.Text("Set Up"), title, () =>
        {
            var changes = Prefs.SetUpLikeArc();
            Changed();
            Render();
            message.Text = changes.Count == 0 ? "Already set up like Arc" : "Turned on " + string.Join(", ", changes);
        }), primary: true);
    }

    private void AddLookCards()
    {
        var choices = new WrapPanel();
        foreach (var look in new[] { Look.Light, Look.Dark, Look.System })
        {
            var picture = Miniature();
            if (look != Look.Dark) Window(false);
            if (look != Look.Light) Window(true);
            choices.Children.Add(Picture(look == Look.System ? "Auto" : look.ToString(), picture,
                Prefs.Look == look, () =>
                {
                    Prefs.Look = look;
                    Changed();
                    Render();
                }));

            void Window(bool dark)
            {
                var view = new Canvas { Width = 76, Height = 50 };
                if (look == Look.System && dark) view.Clip = new RectangleGeometry(new Rect(38, 0, 38, 50));
                picture.Children.Add(view);
                Brush Tone(byte light, byte dim)
                {
                    var v = dark ? dim : light;
                    return new SolidColorBrush(Color.FromRgb(v, v, v));
                }
                var ink = Tone(23, 237);
                view.Background = Tone(237, 43);
                Mark(view, 6, 13, 14, 3.5, .55, ink);
                Mark(view, 6, 19.5, 14, 3.5, .20, ink);
                Mark(view, 25, 5, 46, 40, 1, Tone(255, 28), 3);
                Mark(view, 30, 10, 20, 3, .40, ink);
                Mark(view, 30, 15.5, 28, 2.5, .18, ink);
            }
        }
        Row("Appearance", choices, wide: true);
    }

    // Settings.swift draws all three pickers at 76 by 50 inside a separate selection ring.
    private static Canvas Miniature() => new()
    {
        Width = 76, Height = 50, Clip = new RectangleGeometry(new Rect(0, 0, 76, 50), 7, 7),
        IsHitTestVisible = false
    };

    private static Border Mark(Canvas view, double x, double y, double width, double height, double opacity,
        Brush? brush = null, double? radius = null)
    {
        var mark = new Border
        {
            Width = width, Height = height, Opacity = opacity, CornerRadius = new CornerRadius(radius ?? height / 2)
        };
        if (brush == null) Design.Use(mark, Border.BackgroundProperty, "Ink");
        else mark.Background = brush;
        Canvas.SetLeft(mark, x);
        Canvas.SetTop(mark, y);
        view.Children.Add(mark);
        return mark;
    }

    private static Button LayoutPreview(string label, TabLayout layout, SidebarState state, bool right,
        bool selected, Action choose)
    {
        var view = Miniature();
        Design.Use(view, Panel.BackgroundProperty, "Wash");
        var top = layout == TabLayout.AcrossTop;
        var icons = state == SidebarState.Icons;
        if (top || !right || icons)
            for (var i = 0; i < 3; i++)
                Mark(view, icons ? 7.5 : 5 + i * 4.5, icons ? 5 + i * 4.5 : top ? 5.5 : 5, 3, 3, .25);
        for (var i = 0; i < 3; i++)
        {
            var opacity = i == 0 ? .55 : .22;
            if (top) Mark(view, 20 + 17 * i, 5, i == 2 ? 10 : 14, 4, opacity);
            else if (icons) Mark(view, 6, 21 + i * 9, 6, 6, opacity, radius: 1.5);
            else Mark(view, right ? 54 : 6, 11 + i * 6.5, i == 2 ? 12 : 16, 3.5, opacity);
        }
        var x = top ? 5 : icons ? 17 : right ? 5 : 27;
        var y = top ? 13 : 5;
        var page = Mark(view, x, y, top ? 66 : icons ? 54 : 44, top ? 32 : 40, 1, radius: 3);
        Design.Use(page, Border.BackgroundProperty, "Ground");
        Mark(view, x + 5, y + 5, 22, 3, .18);
        Mark(view, x + 5, y + 10.5, 30, 2.5, .10);
        Mark(view, x + 5, y + 15.5, 26, 2.5, .10);
        return Picture(label, view, selected, choose);
    }

    private static Button PagePreview(string label, bool card, bool selected, Action choose)
    {
        var view = Miniature();
        Design.Use(view, Panel.BackgroundProperty, card ? "Wash" : "Ground");
        for (var i = 0; i < 3; i++)
            Mark(view, 5, (card ? 13 : 8) + i * 6.5, i == 2 ? 11 : 15, 3.5, i == 0 ? .55 : .22);
        if (!card)
            Design.Use(Mark(view, 22, 0, 1, 50, 1, radius: 0), Border.BackgroundProperty, "Hairline");
        else
        {
            var page = Mark(view, 26, 5, 45, 40, 1, radius: 4);
            Design.Use(page, Border.BackgroundProperty, "Ground");
            if (!SystemParameters.HighContrast)
                page.Effect = new System.Windows.Media.Effects.DropShadowEffect
                    { BlurRadius = 3, Direction = 270, ShadowDepth = .5, Opacity = .12 };
        }
        return Picture(label, view, selected, choose);
    }

    private static Button Picture(string label, Canvas scene, bool selected, Action choose)
    {
        var edge = new Border { CornerRadius = new CornerRadius(7), BorderThickness = new Thickness(1) };
        Design.Use(edge, Border.BorderBrushProperty, "Hairline");
        var ring = new Border
        {
            Width = 82, Height = 56, Padding = new Thickness(1), BorderThickness = new Thickness(2),
            CornerRadius = new CornerRadius(9.5), Child = new Grid { Children = { scene, edge } }
        };
        AutomationProperties.SetAutomationId(ring, "PictureRing");
        if (selected) Design.Use(ring, Border.BorderBrushProperty, "Ink");
        var title = Design.Text(label, selected ? "Ink" : "Muted", 11.5);
        title.HorizontalAlignment = HorizontalAlignment.Center;
        title.Margin = new Thickness(0, 6, 0, 0);
        if (selected) title.FontWeight = FontWeights.Medium;
        var button = Design.Button(new StackPanel { Children = { ring, title } }, label, choose);
        button.Padding = new Thickness(0);
        button.Margin = new Thickness(0, 0, 12, 3);
        AutomationProperties.SetItemStatus(button, selected ? "Selected" : "");
        return button;
    }

    private void Heading(string text)
    {
        pendingSection = null;
        sectionTitle = null;
        var label = Design.Text(text, "Ink", 13);
        label.Tag = Standalone;
        label.Margin = new Thickness(2, rows.Children.Count == 0 ? 0 : 14, 0, 7);
        label.FontWeight = FontWeights.SemiBold;
        rows.Children.Add(label);
    }

    private void AddAboutHeader()
    {
        var logo = new Image { Source = IconSource.Window(), Width = 34, Height = 34, Margin = new Thickness(0, 0, 14, 0) };
        var name = Design.Text("Search", "Ink", 15);
        name.FontWeight = FontWeights.SemiBold;
        var version = Design.Text($"by Office Commun · version {WindowsUpdater.RunningVersion}", "Muted", 12);
        version.Margin = new Thickness(0, 3, 0, 0);
        rows.Children.Add(new DockPanel { Tag = Standalone, Children = { logo, new StackPanel { Children = { name, version } } } });
    }

    private void AddFolderSyncSettings()
    {
        var sync = app.FolderSync;
        var panel = new StackPanel { MaxWidth = 235 };
        var detail = Design.Text("", "Muted", 12);
        detail.TextWrapping = TextWrapping.Wrap;
        var actions = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right };
        panel.Children.Add(detail);
        panel.Children.Add(actions);
        void Offer(string label, Func<Task<bool>> action)
        {
            var button = Design.Button(Design.Text(label), label, async () =>
            {
                actions.IsEnabled = false;
                try { await action(); }
                finally { actions.IsEnabled = true; RefreshStatus(); }
            });
            button.MinHeight = 23;
            button.Padding = new Thickness(9, 1, 9, 1);
            button.Tag = new CornerRadius(12);
            Design.Use(button, Control.BorderBrushProperty, "Hairline");
            button.Margin = new Thickness(3, 2, 0, 2);
            actions.Children.Add(button);
        }
        void RefreshStatus()
        {
            detail.Text = sync.Summary;
            detail.Visibility = detail.Text.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
            actions.Children.Clear();
            Offer(sync.Enabled ? "Change folder…" : "Choose folder…", () => sync.ChooseFolderAsync(browser));
            if (!sync.Enabled) return;
            Offer("Sync now", sync.SyncNowAsync);
            Offer("Stop syncing", sync.DisableAsync);
        }
        panel.Loaded += (_, _) => { sync.Changed += RefreshStatus; RefreshStatus(); };
        panel.Unloaded += (_, _) => sync.Changed -= RefreshStatus;
        RefreshStatus();
        Row("Sync devices through a folder", panel);
    }

    private void AddExplanation(DockPanel heading, StackPanel labels, string title, string more)
    {
        var explanation = Design.Text(more, "Muted", 11.5);
        explanation.TextWrapping = TextWrapping.Wrap;
        explanation.TextTrimming = TextTrimming.None;
        explanation.Margin = new Thickness(0, 5, 0, 0);
        AutomationProperties.SetAutomationId(explanation, "SettingExplanation");
        var info = new Button
        {
            Template = Design.FilledPill.Value, Background = Brushes.Transparent, BorderBrush = Brushes.Transparent,
            Tag = new CornerRadius(7), HorizontalContentAlignment = HorizontalAlignment.Center, VerticalContentAlignment = VerticalAlignment.Center,
            ToolTip = more, Width = 14, Height = 16, Margin = new Thickness(3, 0, 0, 0),
            Padding = new Thickness(0), Opacity = SystemParameters.HighContrast ? 1 : .8
        };
        AutomationProperties.SetName(info, "More about " + title);
        info.Click += (_, _) => ToggleHelp();
        DockPanel.SetDock(info, Dock.Right);
        heading.Children.Add(info);
        ShowHelp(expandedHelp.Contains(title));

        void ToggleHelp()
        {
            var show = expandedHelp.Add(title);
            if (!show) expandedHelp.Remove(title);
            ShowHelp(show);
            if (show && AddressMotion.Animates(Prefs))
                explanation.BeginAnimation(OpacityProperty, AddressMotion.Tween(0, 1));
        }

        void ShowHelp(bool show)
        {
            info.Content = Symbols.Draw(show ? "info.circle.fill" : "info.circle", "Muted", 10.5);
            AutomationProperties.SetItemStatus(info, show ? "Expanded" : "Collapsed");
            if (show) labels.Children.Add(explanation);
            else labels.Children.Remove(explanation);
        }
    }

    private void Row(string title, FrameworkElement control, bool wide = false, bool primary = false, string? subrow = null,
        (string Symbol, string? Detail)? presentation = null, string? help = null)
    {
        if (sectionTitle == null) Section("", sectionIcon);
        BeginSection();
        rows.Children.Add(BuildRow(title, control, wide, primary, subrow, presentation, help));
    }

    private Grid BuildRow(string title, FrameworkElement control, bool wide, bool primary, string? subrow,
        (string Symbol, string? Detail)? presentation, string? help)
    {
        var row = new Grid();
        AutomationProperties.SetAutomationId(row, "SettingsRow");
        AutomationProperties.SetName(row, title);
        var (symbol, detail) = presentation ?? RowPresentation(title);
        if (subrow != null) detail = subrow;
        var layout = new Grid { Margin = new Thickness(13, 10, 13, 10) };
        layout.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(38) });
        layout.ColumnDefinitions.Add(new ColumnDefinition());
        layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        row.Children.Add(layout);
        var plate = new Border
        {
            Child = Symbols.Draw(symbol, "Ink", 12), Width = 26, Height = 26, CornerRadius = new CornerRadius(7),
            HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center
        };
        AutomationProperties.SetAutomationId(plate, "SettingsRowIcon");
        Design.Use(plate, Border.BackgroundProperty, "SettingsIcon");
        if (subrow == null) layout.Children.Add(plate);
        if (control is Button button)
        {
            button.MinHeight = 24;
            button.MaxWidth = Math.Min(217, button.MaxWidth);
            if (button.Tag is not CornerRadius { TopLeft: 7 })
            {
                button.Tag = new CornerRadius(button.Content is DockPanel ? 7 : 12);
                button.Padding = new Thickness(9, 2, 9, 2);
            }
            if (button.Content is TextBlock caption)
            {
                caption.FontSize = 11.5;
                if (primary)
                {
                    Design.Use(button, Control.BackgroundProperty, "Ink");
                    Design.Use(caption, TextBlock.ForegroundProperty, "Ground");
                    button.MouseEnter += (_, _) => Design.Use(caption, TextBlock.ForegroundProperty, "Ink");
                    button.MouseLeave += (_, _) => Design.Use(caption, TextBlock.ForegroundProperty, "Ground");
                }
                else
                {
                    Design.Use(button, Control.BackgroundProperty, "Ground");
                    Design.Use(button, Control.BorderBrushProperty, "Hairline");
                }
            }
        }
        control.VerticalAlignment = VerticalAlignment.Center;
        var textAndControl = new Grid();
        textAndControl.ColumnDefinitions.Add(new ColumnDefinition());
        textAndControl.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        Grid.SetColumn(textAndControl, 1);
        layout.Children.Add(textAndControl);
        var labels = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        var label = Design.Text(title, "Ink", 13);
        label.TextWrapping = TextWrapping.Wrap;
        var heading = new DockPanel { HorizontalAlignment = HorizontalAlignment.Left };
        labels.Children.Add(heading);
        if (detail != null)
        {
            var summary = Design.Text(detail, "Muted", 11.5);
            summary.TextWrapping = TextWrapping.Wrap;
            summary.Margin = new Thickness(0, 2, 0, 0);
            labels.Children.Add(summary);
        }
        if (subrow == null && control.IsEnabled && (help ?? Explanation(title)) is { } more)
            AddExplanation(heading, labels, title, more);
        heading.Children.Add(label);
        if (wide)
        {
            control.Margin = new Thickness(0, 10, 0, 0);
            Grid.SetRow(control, 1);
            Grid.SetColumn(control, 1);
            layout.Children.Add(control);
        }
        else
        {
            control.Margin = new Thickness(12, 0, 0, 0);
            Grid.SetColumn(control, 1);
            textAndControl.Children.Add(control);
            // At a narrow width, controls with longer captions go below the words.
            if (control is not CheckBox)
            {
                textAndControl.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
                textAndControl.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
                textAndControl.SizeChanged += (_, e) =>
                {
                    if (!e.WidthChanged) return;
                    var stacked = e.NewSize.Width < (control is Button ? 310 : 365);
                    Grid.SetRow(control, stacked ? 1 : 0);
                    Grid.SetColumn(control, stacked ? 0 : 1);
                    Grid.SetColumnSpan(control, stacked ? 2 : 1);
                    control.HorizontalAlignment = stacked ? HorizontalAlignment.Left : HorizontalAlignment.Stretch;
                    control.Margin = stacked ? new Thickness(0, 6, 0, 0) : new Thickness(12, 0, 0, 0);
                };
            }
        }
        textAndControl.Children.Add(labels);
        if (!control.IsEnabled && !SystemParameters.HighContrast) plate.Opacity = labels.Opacity = .55;
        return row;
    }

    private void Changed()
    {
        ApplySettingsTheme();
        app.PreferencesChanged();
        message.Text = "Saved";
    }

    private static string Label<T>(T value) => value switch
    {
        SpotifyRowStyle.AlbumArt => "Album art",
        AutoplayChoice.All => "Allow All Auto-Play", AutoplayChoice.Muted => "Stop Media with Sound",
        FloatStyle.Search => "Search’s window", FloatStyle.System => "Picture in picture",
        AutoplayChoice.Never => "Never Auto-Play",
        TabLayout.AcrossTop => "Across the top", TabLayout.Sidebar => "Down the side",
        SidebarState.Icons => "Icons only", SidebarState.Hidden => "Hidden", SidebarState.Full => "Full",
        WindowAction.MinimizeToTray => "Hide to notification area", WindowAction.Close => "Close window",
        NewTabPlacement.End => "At the end", NewTabPlacement.BesideCurrent => "Beside the current tab",
        NewTabPlacement.Top => "At the top",
        StartupMode.ContinueLast => "Continue where you left off",
        StartupMode.NewTab => "Open a New Tab page",
        DownloadsOpening.Tab => "In a tab", DownloadsOpening.Floating => "Floating by the button",
        DownloadsOpening.SidePanel => "In the side panel",
        Webmail provider => provider.Title(),
        TabKeyPins.All => "All pinned tabs", TabKeyPins.Squares => "Pinned squares only", TabKeyPins.None => "No pinned tabs",
        _ => value?.ToString() ?? ""
    };

    private bool SetNumber(string text, double minimum, double maximum, Action<double> set)
    {
        if (!double.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out var value) ||
            !double.IsFinite(value) || value < minimum || value > maximum)
        {
            message.Text = $"Enter a number between {minimum} and {maximum}.";
            return false;
        }
        set(value);
        return true;
    }

    private void DestinationRow(bool perSpace)
    {
        var path = perSpace ? Prefs.SpaceDownloadFolders?.GetValueOrDefault(browser.ActiveProfileSpace.Id)
            : Prefs.ProfileDownloadFolders?.GetValueOrDefault(browser.CurrentProfile);
        var label = perSpace ? "Space download folder" : "Profile download folder";
        var value = string.IsNullOrEmpty(path) ? (perSpace ? "Same as profile" : "Same as Settings") : path;
        var content = Design.Text(value);
        content.MaxWidth = 210;
        content.ToolTip = path;
        var button = Design.Button(content, label, () => { });
        button.Click += (_, _) =>
        {
            var options = new List<(string, Action?)> { ("Choose folder…", () => Choose(false)) };
            if (!string.IsNullOrEmpty(path))
                options.Add((perSpace ? "Same as profile" : "Same as Settings", () => Choose(true)));
            Design.ShowMenu(button, Design.Menu(options));
        };
        Row(label, button);
        void Choose(bool reset)
        {
            if (app.Fetches.SetDestination(browser, perSpace, reset)) Render();
        }
    }

    private void ChooseDownloads()
    {
        using var picker = new Forms.FolderBrowserDialog
        { Description = "Download folder", SelectedPath = Prefs.DownloadFolder.Length == 0 ? WindowsFolders.Downloads : Prefs.DownloadFolder };
        if (picker.ShowDialog() != Forms.DialogResult.OK) return;
        Prefs.DownloadFolder = picker.SelectedPath;
        Changed();
        Render();
    }

    private void OpenDefaultApps(bool mail)
    {
        try
        {
            if (mail) DefaultBrowser.OpenMailPicker();
            else DefaultBrowser.OpenPicker();
        }
        catch (Exception error) when (error is UnauthorizedAccessException or IOException or
                                      InvalidOperationException or System.ComponentModel.Win32Exception)
        {
            message.Text = error.Message;
        }
    }

    private void ImportSettings()
    {
        var picker = new OpenFileDialog { Filter = "Search settings JSON|*.json", Title = "Import Search settings" };
        if (picker.ShowDialog(browser) != true) return;
        try
        {
            var transfer = SettingsTransfer.ReadFile(picker.FileName);
            var protections = transfer.ProtectionsTurnedOff(Prefs);
            var notice = "Apply the appearance, tab, privacy and ad blocking choices in this file?";
            if (transfer.CustomFilters != null) notice += "\n\nCustom rules in the file replace your current rules.";
            if (protections.Count > 0) notice += "\n\nThis turns off " + string.Join(", ", protections) + ".";
            if (!Confirm(notice)) return;
            var subscriptions = transfer.NewSubscriptions(Prefs);
            var add = subscriptions.Length > 0 && Confirm(
                $"Also add {subscriptions.Length} filter subscription(s)? Search downloads rules from these providers when custom filters are enabled.\n\n" +
                string.Join("\n", subscriptions.Take(8)) + (subscriptions.Length > 8 ? "\n…" : ""));
            transfer.Apply(Prefs, add);
            Changed();
            Render();
            message.Text = "Settings imported.";
        }
        catch (Exception error) when (error is JsonException or IOException or InvalidDataException or UnauthorizedAccessException)
        {
            message.Text = error.Message;
        }
    }

    private void ExportSettings()
    {
        var picker = new SaveFileDialog { Filter = "Search settings JSON|*.json", FileName = "Search Settings.json", DefaultExt = ".json" };
        if (picker.ShowDialog(browser) != true) return;
        try
        {
            SettingsTransfer.Capture(Prefs).WriteFile(picker.FileName);
            message.Text = "Settings exported.";
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            message.Text = error.Message;
        }
    }

    private void EditSiteSearch(string? existing = null)
    {
        var saved = browser.Library.SiteSearches;
        if (browser.AskText("Site shortcut keyword", existing ?? "")?.Trim() is not { } keyword) return;
        var title = existing == null ? "Search URL with %s" : "Search URL with %s (clear to remove)";
        if (browser.AskText(title, existing == null ? "" : saved[existing])?.Trim() is not { } template) return;
        if (template.Length == 0 && existing != null) saved.Remove(existing);
        else
        {
            if (Keyword.Problem(keyword, template, saved.Where(item => item.Key != existing)) is { } problem)
            {
                message.Text = problem;
                return;
            }
            if (existing != null) saved.Remove(existing);
            saved[keyword] = Keyword.Address(template);
        }
        Changed();
        Render();
    }

    private async Task ClearCache()
    {
        if (!Confirm("Clear cached files for the current browser profile?")) return;
        try
        {
            await browser.ClearBrowsingCacheAsync();
            message.Text = "Cached files cleared.";
        }
        catch (Exception error) when (error is InvalidOperationException or COMException or NotImplementedException)
        {
            message.Text = error.Message;
        }
    }

    private async Task ClearPasswords()
    {
        var logicalProfile = browser.CurrentProfile;
        if (browser.PrivateWindow || !Confirm("Clear saved passwords for the current browser profile?")) return;
        try
        {
            if (await browser.BrowserProfile() is not { } profile) { message.Text = "Open a regular tab to manage its profile."; return; }
            if (browser.CurrentProfile != logicalProfile || profile.IsInPrivateModeEnabled) return;
            await profile.ClearBrowsingDataAsync(CoreWebView2BrowsingDataKinds.PasswordAutosave);
            message.Text = browser.ClearSearchLogins(logicalProfile)
                ? "Saved passwords cleared." : "Windows logins cleared. Search couldn't clear its own saved logins.";
        }
        catch (Exception error) when (error is InvalidOperationException or COMException) { message.Text = error.Message; }
    }

    private async Task ClearData()
    {
        if (!Confirm("Clear site data and cache for the current browser profile? You may be signed out.")) return;
        try { await browser.ClearSiteData(); message.Text = "Site data and cache cleared."; }
        catch (Exception error) when (error is InvalidOperationException or COMException) { message.Text = error.Message; }
    }

    private async Task ResetPermissions()
    {
        if (!Confirm("Reset site permissions for the current browser profile?")) return;
        try { await browser.ClearPermissions(); Render(); message.Text = "Site permissions reset."; }
        catch (Exception error) when (error is InvalidOperationException or COMException) { message.Text = error.Message; }
    }

    private bool Confirm(string question) => MessageBox.Show(browser, question, "Search",
        MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes;

    private async Task FillExtensions(StackPanel host, Library library)
    {
        try
        {
            var profile = await browser.BrowserProfile();
            if (profile is null) { host.Children.Add(Design.Text("Open a regular tab to manage extensions.", "Muted")); return; }
            var installed = await profile.GetBrowserExtensionsAsync();
            host.Children.Clear();
            if (installed.Count == 0) host.Children.Add(Design.Text("No extensions installed in this profile.", "Muted"));
            foreach (var extension in installed)
            {
                var line = new DockPanel { Margin = new Thickness(0, 2, 0, 4) };
                var remove = Design.Button("Remove", "Remove extension", () => _ = ChangeExtension(extension, true, host, library));
                var enable = Design.Button(extension.IsEnabled ? "Disable" : "Enable", "Toggle " + extension.Name,
                    () => _ = ChangeExtension(extension, false, host, library), "Tile");
                DockPanel.SetDock(remove, Dock.Right);
                DockPanel.SetDock(enable, Dock.Right);
                line.Children.Add(remove);
                line.Children.Add(enable);
                line.Children.Add(Design.Text(extension.Name));
                host.Children.Add(line);
                AddExtensionSiteAccess(host, library, extension);
            }
        }
        catch (Exception error) when (error is InvalidOperationException or COMException) { message.Text = error.Message; }
    }

    private async Task ChangeExtension(CoreWebView2BrowserExtension extension, bool remove, StackPanel host, Library library)
    {
        try
        {
            if (remove)
            {
                if (!Confirm($"Remove {extension.Name}?")) return;
                var id = extension.Id;
                await extension.RemoveAsync();
                library.ForgetExtension(id);
                if (library.ExtensionFolders.Remove(id, out var folder))
                {
                    ChromeExtensionPackage.RemoveInstall(ExtensionsDirectory, folder);
                    app.Dirty();
                }
            }
            else
            {
                var enabled = !extension.IsEnabled;
                await extension.EnableAsync(enabled);
                if (library.ExtensionPages.TryGetValue(extension.Id, out var saved)) saved.Enabled = enabled;
            }
            app.ExtensionsChanged(library);
            await FillExtensions(host, library);
        }
        catch (Exception error) when (error is InvalidOperationException or COMException) { message.Text = error.Message; }
    }

    private string ExtensionsDirectory => Path.Combine(app.DataPath, "Extensions");

    private async Task InstallStoreExtension()
    {
        if (installingExtension) return;
        var link = browser.AskText("Chrome Web Store link or extension ID", browser.PreviousPageUrl is { } source &&
            ChromeExtensionPackage.StoreId(source) is not null ? source : "");
        if (link is null) return;
        if (ChromeExtensionPackage.StoreId(link) is not { } id)
        {
            message.Text = "Enter a Chrome Web Store listing or the extension ID.";
            return;
        }
        installingExtension = true;
        var library = browser.Library;
        string? install = null;
        try
        {
            if (await browser.BrowserProfile() is not { } profile)
            {
                message.Text = "Open a regular tab to manage extensions.";
                return;
            }
            if ((await profile.GetBrowserExtensionsAsync()).Any(extension => extension.Id == id))
            {
                message.Text = "This extension is already installed in the current profile.";
                return;
            }
            message.Text = "Downloading extension…";
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(60));
            var package = await ExtensionStore.Fetch(id, app.Runtime.BrowserVersionString, timeout.Token);
            install = await Task.Run(() => package.Unpack(ExtensionsDirectory), timeout.Token);
            var (name, access) = ExtensionStore.Manifest(install);
            if (!IsVisible || !Confirm($"Add {name}?\n\n{access}")) return;
            var installed = await profile.AddBrowserExtensionAsync(install);
            if (!string.Equals(installed.Id, id, StringComparison.Ordinal))
            {
                await installed.RemoveAsync();
                throw new InvalidDataException("WebView2 loaded the extension under a different ID.");
            }
            library.ExtensionFolders[id] = install;
            app.RegisterExtension(library, installed, install);
            install = null;
            message.Text = installed.Name + " installed.";
            Render();
        }
        catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException or HttpRequestException or
                                      JsonException or InvalidOperationException or OperationCanceledException or COMException)
        {
            message.Text = error is OperationCanceledException ? "The extension download timed out." : error.Message;
        }
        finally
        {
            if (install is not null) ChromeExtensionPackage.RemoveInstall(ExtensionsDirectory, install);
            installingExtension = false;
        }
    }

    private async Task LoadExtension()
    {
        using var dialog = new Forms.FolderBrowserDialog { Description = "Choose the extension folder containing manifest.json" };
        if (dialog.ShowDialog() != Forms.DialogResult.OK) return;
        if (!File.Exists(Path.Combine(dialog.SelectedPath, "manifest.json")))
        { message.Text = "Choose a folder containing manifest.json."; return; }
        if (!Confirm("Load this extension? Its requested permissions can grant it access to pages and data in this profile.")) return;
        try
        {
            if (await browser.BrowserProfile() is not { } profile) { message.Text = "Open a regular tab to manage extensions."; return; }
            var library = browser.Library;
            var extension = await profile.AddBrowserExtensionAsync(dialog.SelectedPath);
            app.RegisterExtension(library, extension, dialog.SelectedPath);
            message.Text = extension.Name + " installed.";
            Render();
        }
        catch (Exception error) when (error is InvalidOperationException or COMException) { message.Text = error.Message; }
    }
}
