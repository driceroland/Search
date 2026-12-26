using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static ListBox Suggestions(BrowserWindow window) => VisualChildren(window).OfType<ListBox>()
        .Single(list => AutomationProperties.GetName(list) == "Address suggestions");

    private static async Task ExerciseSuggestedPlaces(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var previousEngine = prefs.Engine;
        prefs.Engine = new SearchEngine("Local fixture", origin + "/query?q=%s");
        var bar = prefs.ShowBookmarksBar;
        var commands = prefs.AddressBarCommands;
        try
        {
            foreach (var enabled in new[] { false, true })
            {
                prefs.AddressBarCommands = enabled;
                window.FocusAddress(true);
                await Idle(window, token);
                AddressEditor(window).Text = "bar bookm";
                await Idle(window, token);
                var offers = Suggestions(window);
                var labels = offers.Items.Cast<ListBoxItem>().Select(item => AutomationProperties.GetName(item)).ToArray();
                var action = offers.Items.Cast<ListBoxItem>().SingleOrDefault(item => AutomationProperties.GetName(item) == "Show Bookmarks Bar");
                Check((action != null) == enabled,
                    $"Address command switch set to {enabled}. Offered {string.Join(", ", labels)}.");
                if (action == null)
                {
                    window.RunShortcut(Key.Escape, ModifierKeys.None);
                    continue;
                }
                Check(offers.Items.IndexOf(action) > 0 && !action.IsSelected, "Typing part of a menu item still searches on Enter.");
                offers.SelectedItem = action;
                window.AddressKey(Key.Enter);
                Check(bar != prefs.ShowBookmarksBar, "The chosen address action runs the bookmarks bar menu command.");
            }
        }
        finally
        {
            prefs.ShowBookmarksBar = bar;
            prefs.AddressBarCommands = commands;
            window.RefreshPreferences();
        }
        var library = window.Library;
        var target = origin + "/teams/kettlebell-club";
        library.Record(new Tab { Title = "Kettlebell club", Url = target });
        Check(!prefs.ReturnTakesTop && !prefs.BookmarksAfterHistory && !prefs.FindOpenTabsOnLaunch &&
            prefs.RecentInNewTab, "The address field defaults match v1.0.30.");
        foreach (var (take, release) in new[] { (false, false), (true, false), (true, true) })
        {
            prefs.ReturnTakesTop = take;
            window.FocusAddress(true);
            await Idle(window, token);
            var editor = AddressEditor(window);
            editor.Text = "kettlebell";
            editor.CaretIndex = editor.Text.Length;
            var rows = Suggestions(window);
            Check(rows.SelectedIndex == (take ? 0 : -1) && editor.Text == "kettlebell",
                "The preference picks a matching place while keeping the typed words.");
            if (release)
            {
                window.AddressKey(Key.Down);
                Check(rows.SelectedIndex == 1, "Down walks to the next offer.");
                window.AddressKey(Key.Up);
                window.AddressKey(Key.Up);
                Check(rows.SelectedIndex == -1, "Up releases the top offer.");
            }
            window.AddressKey(Key.Enter);
            var expected = take && !release ? target : prefs.Engine.Search("kettlebell").AbsoluteUri;
            Check(window.Active!.Url == expected, $"Enter picks the expected page. Expected {expected}, got {window.Active.Url}.");
            await WaitFor(window.GetPage(window.Active), new Uri(expected).PathAndQuery, token);
        }
        window.FocusAddress(true);
        await Idle(window, token);
        foreach (var words in new[] { origin + "/teams", "zzqx nothing like it" })
        {
            AddressEditor(window).Text = words;
            Check(Suggestions(window).SelectedIndex == -1, "A complete address or a search alone is never auto-picked.");
        }
        library.Bookmarks.Add(new Bookmark("Tube", "https://www.tubefinish.example/"));
        var field = AddressEditor(window);
        field.Text = "tubefin";
        field.CaretIndex = field.Text.Length;
        Check(Suggestions(window).SelectedIndex == -1, "A grey suffix has priority over automatic row selection.");
        window.AddressKey(Key.Tab);
        Check(field.Text == "tubefinish.example", "Tab accepts the suggested suffix.");
        window.RunShortcut(Key.Escape, ModifierKeys.None);
        prefs.ReturnTakesTop = false;
        prefs.FindOpenTabsOnLaunch = prefs.FloatingNewTab = true;
        var below = window.Active!;
        var space = window.SpaceRows.First(space => space.Active == below);
        var other = window.OpenTab(origin + "/watch", foreground: false);
        other.Name = "Quartz demonstration";
        library.Record(new Tab { Title = "Opening history", Url = origin + "/recent" });
        window.LaunchNewTab();
        await Idle(window, token);
        var start = Suggestions(window);
        Check(start.SelectedIndex == 0 && start.Items.Count is > 1 and <= 4, "Open blank tab leads up to three recent places.");
        window.AddressKey(Key.Down);
        window.AddressKey(Key.Enter);
        Check(window.Active!.Url == origin + "/recent", "The first recent page opens in a new tab.");
        await WaitFor(window.GetPage(window.Active), "/recent", token);
        window.Select(below);
        prefs.RecentInNewTab = false;
        var count = space.Tabs.Count;
        window.LaunchNewTab();
        await Idle(window, token);
        Check(Suggestions(window).Items.Count == 1, "Turning off recent places leaves Open blank tab.");
        AddressEditor(window).Text = "quartz";
        Check(Suggestions(window).SelectedIndex == 0, "A matching open page is selected.");
        window.AddressKey(Key.Enter, ModifierKeys.Control);
        Check(window.Active != other && window.Active!.Url == prefs.Engine.Search("quartz").AbsoluteUri &&
            space.Tabs.Count == count + 1, "Ctrl+Enter searches the literal text in another tab, bypassing a selected match.");
        await WaitFor(window.GetPage(window.Active!), "/query?q=quartz", token);
        window.LaunchNewTab();
        await Idle(window, token);
        AddressEditor(window).Text = "quartz";
        window.AddressKey(Key.Enter);
        Check(window.Active == other && space.Tabs.Count == count + 1, "Enter switches to the open match without duplicating it.");
        await WaitFor(window.GetPage(other), "/watch", token);
        library.SiteSearches["zqsite"] = origin + "/site?q=%s";
        window.FocusAddress(true);
        await Idle(window, token);
        var shortcutField = AddressEditor(window);
        shortcutField.Text = "zqs";
        window.AddressKey(Key.Tab);
        Check(shortcutField.Text.Length == 0, "Tab accepts a site by the start of its keyword.");
        shortcutField.Text = "search here";
        window.RunShortcut(Key.Escape, ModifierKeys.None);
        Check(AddressEditor(window).Text == "search here", "Escape removes the site and keeps the words.");
        shortcutField.Text = "zqs";
        window.AddressKey(Key.Tab);
        shortcutField.Text = "search here";
        window.AddressKey(Key.Enter);
        await WaitFor(window.GetPage(other), "/site?q=search%20here", token);
        window.FocusAddress(true);
        await Idle(window, token);
        AddressEditor(window).Text = "zqsite second";
        window.AddressKey(Key.Enter);
        await WaitFor(window.GetPage(other), "/site?q=second", token);
        var literal = Path.Combine(app.DataPath, "committed path.txt");
        File.WriteAllText(literal, "fixture");
        window.FocusAddress(true);
        await Idle(window, token);
        AddressEditor(window).Text = "zqs";
        window.AddressKey(Key.Tab);
        AddressEditor(window).Text = literal;
        window.AddressKey(Key.Enter);
        var pathSearch = "/site?q=" + Uri.EscapeDataString(literal);
        Check(other.Url == origin + pathSearch, "An active site search takes priority over an existing file.");
        await WaitFor(window.GetPage(other), pathSearch, token);
        File.Delete(literal);
        library.SiteSearches.Remove("zqsite");
        prefs.Engine = prefs.Engine with { Suggestions = origin + "/suggest?q=%s" };
        prefs.SearchSuggestions = true;
        window.FocusAddress(true);
        await Idle(window, token);
        var suggestField = AddressEditor(window);
        suggestField.Text = "superseded";
        suggestField.Text = "coffeebean";
        var suggestions = Suggestions(window);
        window.AddressKey(Key.Down);
        for (var n = 0; n < 60 && !VisualChildren(suggestions).OfType<TextBlock>()
            .Any(item => item.Text == "coffeebean roastery"); n++) await Task.Delay(30, token);
        Check(VisualChildren(suggestions).OfType<TextBlock>().Count(item => item.Text == "coffeebean roastery") == 1 &&
            suggestions.SelectedIndex == 0, "A cookie-free suggestion response keeps the user's selection and removes duplicates.");
        window.AddressKey(Key.Down);
        window.AddressKey(Key.Enter);
        await WaitFor(window.GetPage(other), "/query?q=coffeebean%20roastery", token);
        prefs.SearchSuggestions = false;
        prefs.Engine = previousEngine;
        prefs.FindOpenTabsOnLaunch = prefs.FloatingNewTab = false;
        prefs.RecentInNewTab = true;
        window.OpenSettings();
        await Idle(window, token);
        var settings = VisualChildren(window).OfType<WpfSettings>().Single();
        var search = VisualChildren(settings).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Find a setting");
        search.Text = "bookmarks after";
        await WaitForSettingsSearch(window, settings, search.Text, token);
        await Idle(window, token);
        var toggle = VisualChildren(settings).OfType<CheckBox>().Single(box =>
            AutomationProperties.GetName(box) == "Bookmarks after places you've been");
        toggle.IsChecked = true;
        toggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        var store = new Store(Path.Combine(app.DataPath, "place-preferences"));
        store.Write("settings", prefs);
        Check(store.Read("settings", () => new Preferences()).BookmarksAfterHistory, "The bookmark order is searchable and saved.");
    }
}
