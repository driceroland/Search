using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSettingsSwitcher(App app, CancellationToken token)
    {
        var window = app.OpenWindow(new WindowSession());
        try
        {
            var previous = window.OpenTab(Address.Blank);
            window.OpenSettings();
            await Idle(window, token);
            var view = VisualChildren(window).OfType<WpfSettings>().Single();
            view.FocusSearch();
            Check(!window.SettingsTabKey(ModifierKeys.None, false), "Tab still navigates inside Settings.");
            Check(window.SettingsTabKey(ModifierKeys.Control, false) && window.PickedCard == previous,
                "Ctrl+Tab from Settings search selects the previous tab.");
            window.AcceptSwitcher();
            Check(window.Active == previous, "Releasing Ctrl leaves Settings.");
            window.OpenSettings();
            await Idle(window, token);
            Check(window.SettingsTabKey(ModifierKeys.Control | ModifierKeys.Shift, false) &&
                window.PickedCard is { Url: not Address.Settings }, "Reverse switching also leaves Settings.");
        }
        finally { window.CloseRequested(); }
    }

    private static async Task ExerciseSettingsParity(App app, CancellationToken token)
    {
        var prefs = app.Prefs;
        var look = prefs.Look;
        var darkenPages = prefs.DarkenPages;
        var layout = (prefs.Layout, prefs.Sidebar, prefs.AlwaysShowAddress, prefs.AddressAbovePage);
        var peeks = (prefs.PeekLinks, prefs.PinsPeek);
        var pinPrefs = (prefs.ListPins, prefs.PinSlash, prefs.PinControlNewTab, prefs.PinLinksOpenTabs,
            prefs.PinCrossDeletes, prefs.PinFolderPeek, prefs.PinFolderKeepsOpen, prefs.TabPreviews, prefs.PinPreviews);
        var menuPrefs = (prefs.GoToSelection, prefs.OffersOtherBrowsers, prefs.BackspaceGoesBack);
        var fieldPrefs = (prefs.FloatingNewTab, prefs.FieldOnWindow, prefs.NewTabFieldHigh,
            prefs.BookmarksAfterHistory, prefs.FindOpenTabsOnLaunch);
        var bookmarks = (prefs.ShowBookmarksBar, prefs.BookmarksInSidebar);
        var extensionPosition = (prefs.ButtonsAtTop, prefs.HideExtensionsButton, prefs.ExtensionsAtTop);
        var savedKeys = prefs.Shortcuts.ToArray();
        var alternate = prefs.AlternateSearchEngine;
        var buttons = (prefs.ShowBack, prefs.ShowForward, prefs.ShowReload, prefs.HideBookmarksButton);
        var column = (prefs.HideSidebarUntilHover, prefs.FoldToIcons, prefs.PageCard,
            prefs.NarrowsToIcons, prefs.Narrowed, prefs.ShowsSpotifyPlayer, prefs.ShowsReading);
        var window = app.OpenWindow(new WindowSession { Width = 1280, Height = 680 }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            prefs.ShowBookmarksBar = true;
            prefs.BookmarksInSidebar = false;
            prefs.Shortcuts.Clear();
            window.ShowSettingsCategory("General");
            await Idle(window, token);
            var view = VisualChildren(window).OfType<WpfSettings>().Single();
            T Named<T>(string name) where T : FrameworkElement => VisualChildren(view).OfType<T>()
                .Single(item => AutomationProperties.GetName(item) == name);
            T WithId<T>(string id) where T : FrameworkElement => VisualChildren(view).OfType<T>()
                .Single(item => AutomationProperties.GetAutomationId(item) == id);
            string Status(FrameworkElement element) => AutomationProperties.GetItemStatus(element);
            bool Shows(string text) => VisualChildren(view).OfType<TextBlock>().Any(label => label.Text == text);

            var rail = WithId<DockPanel>("SettingsRail");
            var heading = WithId<DockPanel>("SettingsHeading");
            var searchFrame = WithId<Border>("SettingsSearch");
            var search = Named<TextBox>("Find a setting");
            var card = VisualChildren(view).OfType<Border>().First(item => AutomationProperties.GetAutomationId(item) == "SettingsCard");
            var tile = VisualChildren(card).OfType<Border>().First(item => AutomationProperties.GetAutomationId(item) == "SettingsRowIcon");
            Check(rail.ActualWidth == 196 && searchFrame.ActualHeight == 28 && searchFrame.CornerRadius == new CornerRadius(8) &&
                VisualChildren(heading).OfType<TextBlock>().Single().FontSize == 17, "The Settings rail, field and page title use the release measurements.");
            Check(card.CornerRadius == new CornerRadius(11) && card.BorderThickness == new Thickness(1) &&
                tile.RenderSize == new Size(26, 26) && tile.CornerRadius == new CornerRadius(7) &&
                VisualChildren(card).OfType<Grid>().Count(row => AutomationProperties.GetAutomationId(row) == "SettingsRow") > 1,
                "Adjacent settings share a rounded card, and their icons sit in 26-point tiles.");

            var destination = Named<Button>("Profile download folder");
            Check(destination.Height == 24 && destination.FontFamily == Design.SmallText &&
                destination.Tag is CornerRadius { TopLeft: 6 } && Status(destination).Length != 0,
                "The profile download dropdown exposes its current folder and uses the shared picker.");
            if (DefaultBrowser.IsBrowserDefault)
                Check(Named<Border>("Search is the default browser").Width == 24,
                    "The current default uses a checkmark in a compact frame.");
            else
            {
                var makeDefault = Named<Button>("Make Search the default browser");
                CheckActionPill(makeDefault);
                Check(makeDefault.Content is TextBlock { Text: "Make default" } caption &&
                    caption.Foreground == view.FindResource("Ground") && makeDefault.Background == view.FindResource("Ink"),
                    "Make default uses an ink-filled capsule with a compact caption.");
            }
            foreach (var (mode, shade) in new[] { (Look.Light, (byte)0xff), (Look.Dark, (byte)0x19) })
            {
                prefs.Look = mode;
                view.Refresh();
                Check(view.Background is SolidColorBrush ground && (SystemParameters.HighContrast ||
                    ground.Color == Color.FromRgb(shade, shade, shade)), $"Settings applies the {mode} palette.");
            }

            await Idle(window, token);
            Named<Button>("Advanced General settings").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            Check(Shows("DOWNLOADS AND LOCAL FILES") && Named<CheckBox>("Show screenshots in Downloads").IsEnabled &&
                Named<CheckBox>("Show download speed").IsEnabled && Named<CheckBox>("Preview Markdown files").IsEnabled,
                "Advanced General groups file previews, screenshots and download choices.");
            prefs.Layout = TabLayout.Sidebar;
            prefs.HideSidebarUntilHover = prefs.FoldToIcons = false;
            prefs.PageCard = true;
            prefs.DarkenPages = false;
            view.SwitchTo("Appearance");
            const string dusk = "Darken pages that stay light";
            Check(Shows(dusk), "Dark appearance offers Dusk.");
            prefs.Look = Look.Light;
            view.Refresh();
            Check(!Shows(dusk), "Light appearance hides Dusk when it is off.");
            prefs.DarkenPages = true;
            view.Refresh();
            Check(Shows(dusk), "A user who switched to light can still turn Dusk off.");
            prefs.DarkenPages = darkenPages;
            prefs.Look = Look.Dark;
            view.Refresh();
            Check(!Shows("Show icons only on the bookmarks bar"), "Bookmark extras are folded when Appearance first opens.");
            var aboutTabs = Named<Button>("More about Tabs");
            var help = (string)aboutTabs.ToolTip;
            Check(Status(aboutTabs) == "Collapsed" && !Shows(help), "Row help starts in the info tooltip.");
            aboutTabs.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            Check(Status(aboutTabs) == "Expanded" && Shows(help) &&
                WithId<TextBlock>("SettingExplanation").ActualHeight > 0 && prefs.Layout == TabLayout.Sidebar,
                "The info button explains the layout in place without selecting a different layout.");
            aboutTabs.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Check(Status(aboutTabs) == "Collapsed" && !Shows(help), "The second press closes the explanation.");
            Check(!Shows("Keep the Web Inspector dark") && VisualChildren(WithId<StackPanel>("tabs.layout"))
                .OfType<CheckBox>().Count() == (prefs.NarrowsToIcons ? 2 : 0),
                "Icon-only close options live below the four layouts and the inspector starts under Advanced.");
            search.Text = "inspector.dark";
            await WaitForSettingsSearch(window, view, search.Text, token);
            Check(Named<CheckBox>("Keep the Web Inspector dark").IsEnabled && !Shows("Chrome's colors in the Web Inspector"),
                "Search can find a single Web Inspector option.");
            Named<Button>("Open Appearance at Web Inspector").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            Check(VisualChildren(WithId<StackPanel>("inspector.colors")).OfType<CheckBox>()
                .Select(AutomationProperties.GetAutomationId).SequenceEqual(["inspector.chrome", "inspector.dark"]),
                "The inspector breadcrumb reveals the pair of switches in the release order.");
            search.Text = "note.";
            await WaitForSettingsSearch(window, view, search.Text, token);
            await Idle(window, token);
            var notes = WithId<StackPanel>("AlwaysOnNotes");
            var badge = WithId<Border>("note.split");
            Check(badge.ActualHeight > 0 && HasCircularEnds(badge, badge.ActualHeight / 2),
                "Always-on badges use the measured height for their ends.");
            Check(Shows("ALWAYS ON, NOTHING TO SET") && VisualChildren(notes).OfType<Border>()
                .Select(AutomationProperties.GetAutomationId).Where(id => id.StartsWith("note.", StringComparison.Ordinal))
                .SequenceEqual(["note.split", "note.groups", "note.panel", "note.translate", "note.awake", "note.sitesearch",
                    "note.sharedpins", "note.pinback", "note.links"]) && !VisualChildren(notes).OfType<CheckBox>().Any(),
                "Search-only notes follow the controls in a single card without editable switches.");
            search.Text = "pins.numberBack";
            await WaitForSettingsSearch(window, view, search.Text, token);
            Check(Shows("A pin's number again goes back") && !Shows("Pins in every space"), "A precise pin query shows its own note.");
            search.Text = "bookmarks bar";
            await WaitForSettingsSearch(window, view, search.Text, token);
            Check(Named<CheckBox>("Show icons only on the bookmarks bar").IsEnabled, "Search exposes the live bookmark extras.");
            Named<Button>("Open Appearance at Bookmarks bar").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            Check(search.Text.Length == 0 && Status(Named<Button>("Advanced Appearance settings")) == "Expanded" &&
                Named<CheckBox>("Show the bookmarks bar only on new tabs").IsEnabled,
                "A search breadcrumb opens the advanced bookmark group in Appearance.");
            const string autoHide = "Hide the column until the pointer reaches the edge";
            const string foldIcons = "Ctrl+S makes the column icons only";
            const string pills = "Opened icons as one pill per tab";
            const string stayHidden = "Only Ctrl+S brings the folded column back";
            prefs.Sidebar = SidebarState.Full;
            prefs.Narrowed = prefs.NarrowsToIcons = prefs.ShowsSpotifyPlayer = false;
            prefs.AlwaysShowAddress = prefs.ShowBack = prefs.ShowReload = true;
            prefs.AddressAbovePage = prefs.ShowForward = false;
            view.Refresh();
            await Idle(window, token);
            Check(Shows("The column") && Shows(foldIcons) && Shows(stayHidden) && !Shows(pills) &&
                Shows("Keep the card in full screen") && !Shows("Float the hidden column as a card"),
                "Advanced Appearance reflects sidebar folding and page card dependencies.");
            Check(VisualChildren(WithId<StackPanel>("window.column")).OfType<CheckBox>()
                .Select(AutomationProperties.GetAutomationId).SequenceEqual([
                    "sidebar.slides", "sidebar.foldIcons", "sidebar.foldStays", "fold.saysOpenedBehind",
                    "layout.cardsFullScreen", "window.squareFolded", "window.lightsFullScreen", "window.menuBarOver",
                    "sidebar.doorsUp", "sidebar.evenHelm", "sidebar.still", "sidebar.arc", "extensions.atAddress",
                    "sidebar.foldButton", "sidebar.narrowIcons", "sidebar.spotify"]),
                "The column contains the applicable switches in release order.");
            async Task Switch(string name)
            {
                var toggle = Named<CheckBox>(name);
                toggle.IsChecked = !toggle.IsChecked;
                toggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                await Idle(window, token);
            }
            var reading = prefs.ShowsReading;
            const string readingTitle = "Show how far you've read";
            await Switch(readingTitle);
            Check(prefs.ShowsReading != reading && Shows("The tab you're on fills with grey as you scroll down"),
                "Appearance exposes reading progress independently of the page loading line.");
            await Switch(readingTitle);
            await Switch(foldIcons);
            Check(prefs.FoldToIcons && Named<CheckBox>(pills).IsEnabled, "Icons-only folding reveals its pill setting.");
            await Switch(autoHide);
            Check(prefs.HideSidebarUntilHover && !Shows(foldIcons) && !Shows(stayHidden) && !Shows(pills),
                "Automatic hiding removes all three manual folding choices.");
            search.Text = "sidebar.icons.pills";
            await WaitForSettingsSearch(window, view, search.Text, token);
            var dimmed = WithId<CheckBox>("sidebar.icons.pills");
            Check(!dimmed.IsEnabled && AutomationProperties.GetHelpText(dimmed).Contains("automatic hiding off"),
                "An unavailable column choice stays searchable with its requirement.");
            Named<Button>("Open Appearance at The column").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            Check(search.Text.Length == 0 && WithId<StackPanel>("window.column").IsVisible && !Shows(pills),
                "A dependent search result opens The column inside Advanced Appearance.");
            await Switch(autoHide);
            Check(Named<CheckBox>(foldIcons).IsChecked == true, "Returning to manual folding keeps the previous choice.");
            Named<Button>("Edge to edge").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            Check(Shows("Float the hidden column as a card") && !Shows("Keep the card in full screen"),
                "Switching the page layout immediately swaps the applicable card choices.");
            await Switch("Spotify in the sidebar");
            Check(VisualChildren(WithId<StackPanel>("window.column")).OfType<Button>()
                .Any(button => AutomationProperties.GetAutomationId(button) == "sidebar.spotify.style" && button.IsEnabled),
                "Turning on Spotify adds its row picker inside The column.");
            await Switch("Narrow to icons");
            Check(WithId<CheckBox>("sidebar.narrowIcons.helm").IsEnabled, "Narrowing reveals strip navigation.");
            prefs.Layout = TabLayout.AcrossTop;
            view.Refresh();
            await Idle(window, token);
            Check(Shows("TABS ACROSS THE TOP") && Shows("Shorter tab bar") && Shows("Back, forward and reload on the left") &&
                !Shows(autoHide) && !Shows(foldIcons) && !Shows("The page as a card"), "The top strip exposes its own layout choices.");
            prefs.Layout = TabLayout.Sidebar;
            view.Refresh();
            await Idle(window, token);
            var helm = WithId<WrapPanel>("helm.shown").Children.OfType<CheckBox>().ToArray();
            var foot = WithId<WrapPanel>("foot.shown").Children.OfType<CheckBox>().ToArray();
            Check(helm.Select(AutomationProperties.GetName).SequenceEqual(["Back", "Forward", "Reload"]) &&
                foot.Select(AutomationProperties.GetName).SequenceEqual(["New tab", "Extensions", "Bookmarks", "Profile"]),
                "The two rows of button choices use the release order.");
            foreach (var tick in new[] { helm[2], foot[2] })
            {
                tick.IsChecked = !tick.IsChecked;
                tick.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            }
            await Idle(window, token);
            Check(!prefs.ShowReload && prefs.HideBookmarksButton != buttons.HideBookmarksButton,
                "The navigation and footer checkboxes change the live browser preferences.");
            Check(!Shows("Space out back, forward and reload") && Shows("Back, forward and reload in the strip"),
                "With one navigation button left, only strip navigation applies.");
            await Switch("Back");
            Check(!Shows("Back, forward and reload in the strip"), "With no navigation buttons left, both choices are hidden.");
            await Switch("Back");

            prefs.Layout = TabLayout.Sidebar;
            prefs.AlwaysShowAddress = true;
            prefs.AddressAbovePage = false;
            view.Refresh();
            prefs.ButtonsAtTop = prefs.HideExtensionsButton = false;
            prefs.Narrowed = false;
            view.Refresh();
            await Idle(window, token);
            Check(WithId<CheckBox>("extensions.atTop").IsEnabled, "An address in a titled column offers a separate Extensions button.");
            await Switch("Extensions button at the top");
            await Switch("Buttons at the top");
            Check(!WithId<CheckBox>("extensions.atTop").IsEnabled && prefs.ExtensionsAtTop != extensionPosition.ExtensionsAtTop,
                "Moving all buttons up dims the individual option and preserves its choice.");
            await Switch("Buttons at the top");
            Check(!Shows("A toolbar on each page in Split View"), "Pane toolbars require the address bar above the page.");
            prefs.AddressAbovePage = true;
            view.Refresh();
            Check(!WithId<CheckBox>("extensions.atTop").IsEnabled &&
                AutomationProperties.GetHelpText(WithId<CheckBox>("extensions.atTop")).Contains("Address bar position"),
                "Moving the address above the page explains why the top Extensions button is unavailable.");
            Check(Named<CheckBox>("A toolbar on each page in Split View").IsEnabled, "The toolbar option appears when it can apply.");
            Check(!Shows("Extensions at the address") && !Shows("Back, forward and reload in the strip"),
                "Moving the address above the page removes the column extension and navigation choices.");

            prefs.ListPins = prefs.PinPreviews = true;
            prefs.FloatingNewTab = false;
            view.SwitchTo("Spaces & Pins");
            await Idle(window, token);
            var advanced = Named<Button>("Advanced Spaces & Pins settings");
            if (Status(advanced) == "Collapsed") advanced.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            Check(VisualChildren(WithId<StackPanel>("field.extras")).OfType<CheckBox>().Count() == 3,
                "The field group omits open-tab selection without a floating field.");
            Check(VisualChildren(WithId<StackPanel>("pins.clicks")).OfType<CheckBox>()
                .Select(AutomationProperties.GetAutomationId).SequenceEqual(
                ["pins.slash", "pins.commandNewTab", "pins.linksNewTab", "pins.crossDeletes"]),
                "The four actions in Clicks on pins keep their release order.");
            await Switch("A slash on a pinned row away from its page");
            await Switch("Ctrl-click on a pin opens a new tab");
            await Switch("Links from pinned tabs open in a new tab");
            await Switch("A pinned row's cross deletes the pin");
            await Switch("Peek into folded folders and groups");
            await Switch("Open pins stay under a folded folder");
            await Switch("Preview every tab on hover");
            Check(prefs.PinSlash != pinPrefs.PinSlash && prefs.PinControlNewTab != pinPrefs.PinControlNewTab &&
                prefs.PinLinksOpenTabs != pinPrefs.PinLinksOpenTabs && prefs.PinCrossDeletes != pinPrefs.PinCrossDeletes &&
                prefs.PinFolderPeek != pinPrefs.PinFolderPeek && prefs.PinFolderKeepsOpen != pinPrefs.PinFolderKeepsOpen &&
                prefs.TabPreviews != pinPrefs.TabPreviews, "The pin click and folded list controls save independently.");
            await Switch("Pinned rows");
            Check(VisualChildren(WithId<StackPanel>("pins.clicks")).OfType<CheckBox>().Count() == 3 &&
                !Shows("Open pins stay under a folded folder"), "Turning off rows hides row-specific options.");
            search.Text = "newtab.arc";
            await WaitForSettingsSearch(window, view, search.Text, token);
            Check(!WithId<CheckBox>("newtab.arc").IsEnabled, "Search explains why open-tab selection is unavailable.");
            search.Clear();
            await Idle(window, token);
            await Switch("New tab in a floating field");
            await Switch("The field in the middle of the window");
            await Switch("A new tab's field higher up");
            await Switch("Bookmarks after places you've been");
            await Switch("Ctrl+T finds your open tabs");
            Check(prefs.FloatingNewTab && prefs.FieldOnWindow != fieldPrefs.FieldOnWindow &&
                prefs.NewTabFieldHigh != fieldPrefs.NewTabFieldHigh &&
                prefs.BookmarksAfterHistory != fieldPrefs.BookmarksAfterHistory &&
                prefs.FindOpenTabsOnLaunch != fieldPrefs.FindOpenTabsOnLaunch,
                "All four Ctrl+T switches update the matching preference.");

            prefs.PeekLinks = prefs.PinsPeek = false;
            search.Text = "mission control";
            await WaitForSettingsSearch(window, view, search.Text, token);
            Check(!Named<CheckBox>("Mission Control for peeks").IsEnabled, "Search shows the gated peek option dimmed.");
            Named<Button>("Open Keyboard & Mouse at Peek and Split View").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Check(!Shows("Mission Control for peeks") && Shows("Alt-click a link opens it in Split View"),
                "The shared advanced group keeps split controls available with peeks off.");
            prefs.PinsPeek = true;
            view.Refresh();
            Check(Named<CheckBox>("Mission Control for peeks").IsEnabled && Named<CheckBox>("Peek stays with its tab").IsEnabled,
                "Pin peeks also enable the two dependent controls.");

            Check(VisualChildren(WithId<StackPanel>("mouse.habits")).OfType<CheckBox>().Count() == 8 &&
                VisualChildren(WithId<StackPanel>("bookmarks.fromMenu")).OfType<CheckBox>()
                    .Select(AutomationProperties.GetName).SequenceEqual(["Bookmark", "Go to selected address", "Open in another browser"]),
                "The keyboard and mouse panel groups eight habits and the three contextual actions.");
            await Switch("Go to selected address");
            await Switch("Open in another browser");
            await Switch("Backspace goes back");
            Check(prefs.GoToSelection != menuPrefs.GoToSelection && prefs.OffersOtherBrowsers != menuPrefs.OffersOtherBrowsers &&
                prefs.BackspaceGoesBack != menuPrefs.BackspaceGoesBack, "Context menu and Backspace controls change independently.");
            search.Text = "Firefox";
            await WaitForSettingsSearch(window, view, search.Text, token);
            Check(WithId<CheckBox>("menu.otherBrowsers").IsChecked == prefs.OffersOtherBrowsers,
                "Searching by browser name finds the live menu choice.");

            search.Text = "clear cache";
            await WaitForSettingsSearch(window, view, search.Text, token);
            await Idle(window, token);
            CheckActionPill(Named<Button>("Clear cache"));
            Check(Named<Button>("Clear cache").IsEnabled && Shows("Only the saved copies of pages' pictures and files"),
                "Privacy offers a searchable action whose scope is the cache.");
            Named<Button>("Clear settings search").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Check(search.Text.Length == 0, "The rail's clear button leaves search immediately.");

            var hunt = Named<TextBox>("Search commands or keys");
            hunt.Text = "Ctrl + T";
            Check(Status(Named<Button>("New tab shortcut")) == "Ctrl+T" &&
                !VisualChildren(view).OfType<Button>().Any(button => AutomationProperties.GetName(button) == "New window shortcut"),
                "The shortcut field narrows commands by the key as shown in the editor.");
            hunt.Clear();
            void Record() => Named<Button>("New tab shortcut").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Record();
            var tabNumberMods = prefs.UsesSpaces && prefs.SpacesOnControl
                ? ModifierKeys.Control | ModifierKeys.Alt : ModifierKeys.Control;
            Check(view.RecordShortcut(Key.D1, tabNumberMods) && Status(Named<Button>("New tab shortcut")) == "Picks a tab by number",
                "The keys for selecting tabs by number remain reserved.");
            Check(view.RecordShortcut(Key.K, ModifierKeys.Control) && Status(Named<Button>("New tab shortcut")).Contains("Switch tab"),
                "The first press of a bound key identifies its current owner.");
            Check(view.RecordShortcut(Key.K, ModifierKeys.Control, isRepeat: true) && prefs.Shortcuts.Count == 0,
                "Key autorepeat cannot confirm moving a shortcut.");
            Check(view.RecordShortcut(Key.K, ModifierKeys.Control) &&
                BrowserWindow.ParseShortcut(prefs.Shortcuts["newTab"], out var key, out var mods) &&
                key == Key.K && mods == ModifierKeys.Control && prefs.Shortcuts["switch"] == "",
                "A deliberate second press moves the key and clears the old command.");
            Record();
            Check(view.RecordShortcut(Key.Escape, ModifierKeys.None) && prefs.Shortcuts["newTab"].Length > 0,
                "Escape cancels recording and keeps the existing key.");
            Record();
            Check(view.RecordShortcut(Key.Back, ModifierKeys.None) && prefs.Shortcuts["newTab"] == "" &&
                Status(Named<Button>("New tab shortcut")) == "None", "Backspace clears the binding.");
            var reset = Named<Button>("New tab shortcut").ContextMenu.Items.OfType<MenuItem>()
                .Single(item => (string)item.Header == "Reset to Default");
            reset.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            Check(!prefs.Shortcuts.ContainsKey("newTab") && Status(Named<Button>("New tab shortcut")) == "Ctrl+T",
                "The key's context menu restores its default.");

            prefs.AlternateSearchEngine = null;
            window.ShowSettingsCategory("Browsing");
            await Idle(window, token);
            var engine = Named<Button>("Alternate search engine");
            var editor = Named<TextBox>("Custom search URL with %s");
            Check(engine.ActualHeight == 24 && engine.Tag is CornerRadius { TopLeft: 6 } &&
                Status(engine) == "Off" && engine.FontFamily == Design.SmallText &&
                editor.FontFamily == Design.SmallText && (SystemParameters.HighContrast ||
                    editor.Template.FindName("Field", editor) is Border { CornerRadius.TopLeft: 7 }),
                "Native Settings fields and menu buttons use Search's type and corner sizes.");
            engine.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            var menu = engine.ContextMenu!;
            var off = (MenuItem)menu.Items[0];
            Check(menu.IsOpen && menu.Items[1] is Separator && off.IsChecked && menu.FontFamily == Design.SmallText &&
                (SystemParameters.HighContrast ||
                    menu.Template.FindName("MenuSurface", menu) is Border { CornerRadius.TopLeft: 9 } &&
                    off.Template.FindName("Check", off) is UIElement { Visibility: Visibility.Visible }),
                "The menu displays the current choice, a separate Off section and a rounded popup.");
            var nextEngine = (MenuItem)menu.Items[2];
            nextEngine.Focus();
            Check(prefs.AlternateSearchEngine == null, "Browsing a menu does not commit a change.");
            nextEngine.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            menu.IsOpen = false;
            await Idle(window, token);
            Check(prefs.AlternateSearchEngine?.Name == (string)nextEngine.Header &&
                Status(Named<Button>("Alternate search engine")) == (string)nextEngine.Header,
                "Selecting a search engine updates both the preference and the visible button.");
        }
        finally
        {
            window.CloseRequested();
            prefs.AlternateSearchEngine = alternate;
            prefs.Look = look;
            prefs.DarkenPages = darkenPages;
            (prefs.Layout, prefs.Sidebar, prefs.AlwaysShowAddress, prefs.AddressAbovePage) = layout;
            (prefs.PeekLinks, prefs.PinsPeek) = peeks;
            (prefs.ListPins, prefs.PinSlash, prefs.PinControlNewTab, prefs.PinLinksOpenTabs,
                prefs.PinCrossDeletes, prefs.PinFolderPeek, prefs.PinFolderKeepsOpen, prefs.TabPreviews, prefs.PinPreviews) = pinPrefs;
            (prefs.GoToSelection, prefs.OffersOtherBrowsers, prefs.BackspaceGoesBack) = menuPrefs;
            (prefs.FloatingNewTab, prefs.FieldOnWindow, prefs.NewTabFieldHigh,
                prefs.BookmarksAfterHistory, prefs.FindOpenTabsOnLaunch) = fieldPrefs;
            (prefs.ShowBookmarksBar, prefs.BookmarksInSidebar) = bookmarks;
            (prefs.ButtonsAtTop, prefs.HideExtensionsButton, prefs.ExtensionsAtTop) = extensionPosition;
            (prefs.ShowBack, prefs.ShowForward, prefs.ShowReload, prefs.HideBookmarksButton) = buttons;
            (prefs.HideSidebarUntilHover, prefs.FoldToIcons, prefs.PageCard,
                prefs.NarrowsToIcons, prefs.Narrowed, prefs.ShowsSpotifyPlayer, prefs.ShowsReading) = column;
            prefs.Shortcuts.Clear();
            foreach (var (command, key) in savedKeys) prefs.Shortcuts[command] = key;
            app.PreferencesChanged();
        }
    }

    private static async Task WaitForSettingsSearch(BrowserWindow window, WpfSettings view, string query, CancellationToken token)
    {
        for (var attempt = 0; attempt < 30; attempt++)
        {
            await Idle(window, token);
            if (VisualChildren(view).OfType<TextBlock>().Any(label => label.Text == $"Settings matching “{query}”")) return;
            await Task.Delay(20, token);
        }
        throw new InvalidOperationException($"Settings did not show results for {query}.");
    }
}
