using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSettingsParity(App app, CancellationToken token)
    {
        var prefs = app.Prefs;
        var look = prefs.Look;
        var layout = (prefs.Layout, prefs.AlwaysShowAddress, prefs.AddressAbovePage);
        var peeks = (prefs.PeekLinks, prefs.PinsPeek);
        var bookmarks = (prefs.ShowBookmarksBar, prefs.BookmarksInSidebar);
        var savedKeys = prefs.Shortcuts.ToArray();
        var buttons = (prefs.ShowReload, prefs.HideBookmarksButton);
        var column = (prefs.HideSidebarUntilHover, prefs.FoldToIcons, prefs.PageCard);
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

            foreach (var (mode, shade) in new[] { (Look.Light, (byte)0xff), (Look.Dark, (byte)0x1c) })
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
            view.SwitchTo("Appearance");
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
            Check(Shows("THE COLUMN") && Shows(foldIcons) && Shows(stayHidden) && !Shows(pills) &&
                Shows("Keep the card in full screen") && !Shows("Float the hidden column as a card"),
                "Advanced Appearance reflects sidebar folding and page card dependencies.");
            async Task Switch(string name)
            {
                var toggle = Named<CheckBox>(name);
                toggle.IsChecked = !toggle.IsChecked;
                toggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                await Idle(window, token);
            }
            await Switch(foldIcons);
            Check(prefs.FoldToIcons && Named<CheckBox>(pills).IsEnabled, "Icons-only folding reveals its pill setting.");
            await Switch(autoHide);
            Check(prefs.HideSidebarUntilHover && !Shows(foldIcons) && !Shows(stayHidden) && !Shows(pills),
                "Automatic hiding removes all three manual folding choices.");
            await Switch(autoHide);
            Check(Named<CheckBox>(foldIcons).IsChecked == true, "Returning to manual folding keeps the previous choice.");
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
            Check(prefs.ShowReload != buttons.ShowReload && prefs.HideBookmarksButton != buttons.HideBookmarksButton,
                "The navigation and footer checkboxes change the live browser preferences.");

            prefs.Layout = TabLayout.Sidebar;
            prefs.AlwaysShowAddress = true;
            prefs.AddressAbovePage = false;
            view.Refresh();
            Check(!Shows("A toolbar on each page in Split View"), "Pane toolbars require the address bar above the page.");
            prefs.AddressAbovePage = true;
            view.Refresh();
            Check(Named<CheckBox>("A toolbar on each page in Split View").IsEnabled, "The toolbar option appears when it can apply.");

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

            search.Text = "clear cache";
            await WaitForSettingsSearch(window, view, search.Text, token);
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
        }
        finally
        {
            window.CloseRequested();
            prefs.Look = look;
            (prefs.Layout, prefs.AlwaysShowAddress, prefs.AddressAbovePage) = layout;
            (prefs.PeekLinks, prefs.PinsPeek) = peeks;
            (prefs.ShowBookmarksBar, prefs.BookmarksInSidebar) = bookmarks;
            (prefs.ShowReload, prefs.HideBookmarksButton) = buttons;
            (prefs.HideSidebarUntilHover, prefs.FoldToIcons, prefs.PageCard) = column;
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
