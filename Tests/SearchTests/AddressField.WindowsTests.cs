using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseAddressFieldVisuals(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var saved = (prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.AddressBarCommands, prefs.SearchSuggestions,
            prefs.ReturnTakesTop, prefs.FieldOnWindow, prefs.FloatingNewTab, prefs.InstantMotion, prefs.ShowBookmarksBar);
        var library = window.Library;
        const string query = "zzaddress fixture";
        const string title = "The zzaddress fixture";
        const string keyword = "zzaddresssite";
        var visit = origin + "/address-field-visual-fixture/" + new string('a', 450);
        try
        {
            prefs.AddressBarCommands = prefs.FieldOnWindow = prefs.FloatingNewTab = prefs.InstantMotion = true;
            prefs.SearchSuggestions = prefs.ReturnTakesTop = false;
            window.RefreshPreferences();
            // The preceding address-line scenarios can leave a blank tab with the shorter Home prompt.
            if (window.Active?.Url == Address.Blank)
            {
                window.SubmitAddress(origin + "/address-field-source", forceSearch: false);
                await WaitFor(window.GetPage(window.Active!), "/address-field-source", token);
            }
            library.Record(new Tab { Title = title, Url = visit });
            library.SiteSearches.Add(keyword, origin + "/query?q=%s");
            window.FocusAddress(true);
            await Idle(window, token);

            var input = AddressEditor(window);
            var field = Control<Border>("FloatingAddressField");
            var at = field.TranslatePoint(new Point(), window);
            Check(Prompt("This tab: enter a web address") == null && Near(field.ActualHeight, Omnibox.FieldHeight),
                "A loaded page has a 50-DIP floating editor with its address already filled.");
            input.Clear();
            await Idle(window, token);
            Check(Prompt("This tab: enter a web address") != null, "Clearing the field identifies its destination.");
            input.Text = query;
            await Idle(window, token);
            var list = Control<Border>("FloatingAddressSuggestions");
            var listAt = list.TranslatePoint(new Point(), window);
            Check(Near(at.X, listAt.X) && Near(field.ActualWidth, list.ActualWidth) &&
                Near(listAt.Y - at.Y - field.ActualHeight, Omnibox.SuggestionGap),
                "A separate suggestion card aligns with the fixed field and starts eight DIPs below it.");
            var rows = Suggestions(window);
            var first = (ListBoxItem)rows.Items[0];
            Check(AutomationProperties.GetName(first) == title && AutomationProperties.GetHelpText(first) == Address.Pretty(visit),
                "The candidate leads with its title and carries the address after it.");
            var titleLabel = RowLabel(first, title);
            var addressLabel = RowLabel(first, Address.Pretty(visit));
            Check(titleLabel.TranslatePoint(new Point(titleLabel.ActualWidth, 0), first).X <
                addressLabel.TranslatePoint(new Point(), first).X && addressLabel.ActualWidth < field.ActualWidth,
                "A long address truncates in its own space after the complete title.");
            Check(window.AddressKey(Key.Down) && rows.SelectedItem == first && input.Text != query && input.SelectionLength != 0,
                "Walking to a candidate previews it while keeping the draft.");
            Check(window.AddressKey(Key.Up) && rows.SelectedIndex == -1 && input.Text == query && input.SelectionLength == 0,
                "Walking off the list restores the typed draft.");
            Check(field.TranslatePoint(new Point(), window) == at && input.IsKeyboardFocusWithin,
                "Typing and selecting never move the field or transfer keyboard focus to the list.");

            input.Text = keyword[..^1];
            await Idle(window, token);
            var siteName = SiteSearch.Match(input.Text, library.SiteSearches)?.Name;
            var siteOffer = Control<Button>("AddressSiteOffer");
            Check(siteName != null && siteOffer.IsDescendantOf(list) && !siteOffer.Focusable, "The site offer sits in the suggestion card.");
            var tabHint = RowLabel(siteOffer, "Tab");
            Check(tabHint.Parent is Border { ActualHeight: 18 } &&
                tabHint.TranslatePoint(new Point(), siteOffer).X > siteOffer.ActualWidth / 2,
                "The site offer keeps its Tab badge at the trailing edge.");
            Check(window.AddressKey(Key.Tab) && input.Text.Length == 0 && Control<Button>("AddressSiteChip").IsDescendantOf(field) &&
                Prompt("Search " + siteName) != null, "Tab moves the site's chip into the field.");
            Check(window.AddressKey(Key.Back) && Prompt("This tab: enter a web address") != null,
                "Backspace on an empty field removes the site chip.");
            input.Text = "prefer";
            await Idle(window, token);
            var labels = Labels();
            Check(Array.IndexOf(labels, "Settings") > 0 && rows.SelectedIndex == -1,
                "A partial command follows the search and does not take Return.");
            input.Text = " preferences ";
            Check(Labels()[0] == "Settings" && !string.IsNullOrEmpty(AutomationProperties.GetHelpText((ListBoxItem)rows.Items[0])),
                "A complete alias leads and includes its shortcut.");
            await Idle(window, token);
            var settingsRow = (ListBoxItem)rows.Items[0];
            var settingsKey = RowLabel(settingsRow, AutomationProperties.GetHelpText(settingsRow));
            Check(settingsKey.TranslatePoint(new Point(), settingsRow).X > settingsRow.ActualWidth / 2,
                "A command keeps its shortcut at the trailing edge.");
            prefs.ShowBookmarksBar = false;
            input.Text = "show bookmarks bar";
            Check(Array.IndexOf(Labels(), "Show Bookmarks Bar") > 0 && rows.SelectedIndex == -1,
                "A live menu command appears below the search and waits to be chosen.");
            input.Text = "> show bookmarks bar";
            Check(Labels()[0] == "Show Bookmarks Bar" && window.AddressKey(Key.Enter) && prefs.ShowBookmarksBar,
                "The prefixed palette runs the same bookmarks bar action as the menu.");
            window.FocusAddress(true);
            await Idle(window, token);
            input = AddressEditor(window);
            rows = Suggestions(window);
            input.Text = "show bookmarks bar";
            Check(Labels().Contains("Hide Bookmarks Bar") && !Labels().Contains("Show Bookmarks Bar"),
                "The live title follows the menu and the previous wording still finds it.");
            input.Text = ">";
            await Idle(window, token);
            var viewport = VisualChildren(rows).OfType<ScrollViewer>().Single();
            Check(rows.SelectedIndex == 0 && viewport.ExtentHeight > viewport.ViewportHeight,
                "The command palette starts at its first result and scrolls when the list is full.");
            for (var index = 1; index < rows.Items.Count; index++) window.AddressKey(Key.Down);
            await Idle(window, token);
            Check(rows.SelectedIndex == rows.Items.Count - 1 && viewport.VerticalOffset > 0 && input.IsKeyboardFocusWithin,
                "The last command scrolls into view while the editor keeps keyboard focus.");
            input.Text = "> ";
            await Idle(window, token);
            Check(rows.SelectedIndex == 0 && viewport.VerticalOffset == 0,
                "Rebuilding a result list restores its leading row to view.");
            prefs.AddressBarCommands = false;
            input.Text = "> preferences";
            Check(!Labels().Contains("Settings"), "Turning commands off also disables prefixed menu suggestions.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            window.LaunchNewTab();
            await Idle(window, token);
            AddressEditor(window).Clear();
            Check(Prompt("New tab: enter a web address") != null && window.Launching &&
                Labels()[0] == "Open blank tab", "The floating new-tab field has its own prompt and starts with Open blank tab.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            prefs.AlwaysShowAddress = prefs.AddressAbovePage = true;
            window.RefreshPreferences();
            await Idle(window, token);
            window.FocusAddress(false);
            await Idle(window, token);
            input = AddressEditor(window);
            input.Text = query;
            await Idle(window, token);
            var inline = Control<Border>("InlineAddressField");
            var inlineList = Control<Border>("InlineAddressSuggestions");
            Check(Near(inline.ActualWidth, inlineList.ActualWidth) && Near(
                inlineList.TranslatePoint(new Point(), window).Y - inline.TranslatePoint(new Point(), window).Y - inline.ActualHeight,
                AddressLine.SuggestionGap), "Inline suggestions follow their anchor width and spacing.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);

            var tab = window.OpenTab(origin + "/address-hit-test");
            var page = window.GetPage(tab);
            await WaitFor(page, "/address-hit-test", token);
            var view = VisualChildren(page.View).OfType<Microsoft.Web.WebView2.Wpf.WebView2CompositionControl>().Single();
            foreach (var floating in new[] { true, false })
            {
                window.FocusAddress(floating);
                await Idle(window, token);
                var editor = AddressEditor(window);
                page.FocusPage();
                await Idle(window, token);
                Check(editor.IsKeyboardFocused && editor.SelectedText == tab.Url,
                    "A deferred page focus leaves the current URL selected in the editor.");
                var spot = view.TranslatePoint(new Point(view.ActualWidth - 40, view.ActualHeight - 80), window);
                var target = window.InputHitTest(spot) as UIElement;
                Check(target != null && (target == view || view.IsAncestorOf(target)),
                    "The live page can receive pointer input while the address field has keyboard focus.");
                var down = new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, MouseButton.Left)
                    { RoutedEvent = Mouse.PreviewMouseDownEvent };
                target!.RaiseEvent(down);
                Check(!down.Handled && !editor.IsVisible, "The first outside click dismisses the editor and reaches the page.");
            }
            window.ExecuteCommand("closeTab");
        }
        finally
        {
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            library.SiteSearches.Remove(keyword);
            library.ForgetHistory([History.Identity(visit)]);
            (prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.AddressBarCommands, prefs.SearchSuggestions,
                prefs.ReturnTakesTop, prefs.FieldOnWindow, prefs.FloatingNewTab, prefs.InstantMotion, prefs.ShowBookmarksBar) = saved;
            window.RefreshPreferences();
        }

        static bool Near(double a, double b) => Math.Abs(a - b) < 1;
        T Control<T>(string id) where T : FrameworkElement => VisualChildren(window).OfType<T>()
            .Single(child => child.IsVisible && AutomationProperties.GetAutomationId(child) == id);
        TextBlock? Prompt(string text) => VisualChildren(window).OfType<TextBlock>()
            .FirstOrDefault(child => child.IsVisible && child.Text == text);
        static TextBlock RowLabel(DependencyObject row, string text) => VisualChildren(row).OfType<TextBlock>()
            .Single(child => child.IsVisible && child.Text == text);
        string[] Labels() => Suggestions(window).Items.Cast<ListBoxItem>().Select(AutomationProperties.GetName).ToArray();
    }
}
