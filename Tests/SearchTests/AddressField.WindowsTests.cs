using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseAddressFieldVisuals(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var saved = (prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.AddressBarCommands, prefs.SearchSuggestions,
            prefs.ReturnTakesTop, prefs.FieldOnWindow, prefs.FloatingNewTab, prefs.InstantMotion);
        var library = window.Library;
        const string query = "zzaddress fixture";
        const string title = "The zzaddress fixture";
        const string keyword = "zzaddresssite";
        var visit = origin + "/address-field-visual-fixture";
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
        }
        finally
        {
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            library.SiteSearches.Remove(keyword);
            library.ForgetHistory([History.Identity(visit)]);
            (prefs.AlwaysShowAddress, prefs.AddressAbovePage, prefs.AddressBarCommands, prefs.SearchSuggestions,
                prefs.ReturnTakesTop, prefs.FieldOnWindow, prefs.FloatingNewTab, prefs.InstantMotion) = saved;
            window.RefreshPreferences();
        }

        static bool Near(double a, double b) => Math.Abs(a - b) < 1;
        T Control<T>(string id) where T : FrameworkElement => VisualChildren(window).OfType<T>()
            .Single(child => child.IsVisible && AutomationProperties.GetAutomationId(child) == id);
        TextBlock? Prompt(string text) => VisualChildren(window).OfType<TextBlock>()
            .FirstOrDefault(child => child.IsVisible && child.Text == text);
        string[] Labels() => Suggestions(window).Items.Cast<ListBoxItem>().Select(AutomationProperties.GetName).ToArray();
    }
}
