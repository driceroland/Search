using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSettingsScroll(App app, CancellationToken token)
    {
        var window = app.OpenWindow(new WindowSession { Width = 1200, Height = 600 });
        WpfSettings View() => VisualChildren(window).OfType<WpfSettings>().Single();
        ScrollViewer Section() => VisualChildren(View()).OfType<ScrollViewer>()
            .Single(item => AutomationProperties.GetName(item) == "Settings section");
        TextBox Search() => VisualChildren(View()).OfType<TextBox>()
            .Single(item => AutomationProperties.GetName(item) == "Find a setting");

        async Task ExpectOffset(double target, string message)
        {
            await Idle(window, token);
            for (var n = 0; n < 30; n++)
            {
                if (Math.Abs(Section().VerticalOffset - target) <= 1) return;
                await Task.Delay(20, token);
            }
            throw new InvalidOperationException($"{message} Expected {target}, found {Section().VerticalOffset}.");
        }

        try
        {
            await Idle(window, token);
            var other = window.OpenTab(Address.Downloads);
            window.ShowSettingsCategory("Keyboard & Mouse");
            await Idle(window, token);
            var tab = window.Active!;
            var view = View();
            var scroll = Section();
            var rail = VisualChildren(view).OfType<DockPanel>()
                .Single(item => AutomationProperties.GetAutomationId(item) == "SettingsRail");
            var selection = VisualChildren(rail).OfType<Border>()
                .Single(item => AutomationProperties.GetAutomationId(item) == "SettingsSelection");
            var beforeMotion = app.Prefs.InstantMotion;
            try
            {
                app.Prefs.InstantMotion = true;
                view.SwitchTo("Tabs");
                await Idle(window, token);
                var button = VisualChildren(view).OfType<CheckBox>()
                    .Single(item => AutomationProperties.GetName(item) == "Keys in the tab switcher");
                var track = (Border)button.Template.FindName("Track", button);
                var knob = (Border)button.Template.FindName("Knob", button);
                Check(track.RenderSize == new Size(30, 18) && knob.RenderSize == new Size(14, 14),
                    "Settings switches have a two-point inset around the thumb.");
                var wasOn = button.IsChecked == true;
                button.IsChecked = !wasOn;
                Check(knob.RenderTransform is TranslateTransform slide && !slide.HasAnimatedProperties &&
                    slide.X == (wasOn ? 0 : 12), "Reduce animations places the switch at the far end immediately.");
                button.IsChecked = wasOn;
                view.SwitchTo("Keyboard & Mouse");
                await Idle(window, token);
                var selected = VisualChildren(rail).OfType<Button>()
                    .Single(item => AutomationProperties.GetName(item) == "Keyboard & Mouse");
                Check(rail.ActualWidth == 196 && selection.ActualHeight == 30 &&
                    Math.Abs(selection.TranslatePoint(new Point(), rail).Y - selected.TranslatePoint(new Point(), rail).Y) < 1,
                    "The selection tracks the chosen row past the section separators.");
            }
            finally { app.Prefs.InstantMotion = beforeMotion; }
            Check(scroll.ScrollableHeight > 100, "The fixture has a scrollable keyboard and mouse section.");
            var offset = Math.Min(500, scroll.ScrollableHeight - 20);
            scroll.ScrollToVerticalOffset(offset);
            await ExpectOffset(offset, "The section scrolls to the requested row.");

            view.SwitchTo("General");
            await ExpectOffset(0, "A fresh section starts at its top.");
            view.SwitchTo("Keyboard & Mouse");
            await ExpectOffset(offset, "Each Settings section remembers its own reading position.");

            window.Select(other);
            await Idle(window, token);
            window.Select(tab);
            await ExpectOffset(offset, "A Settings tab keeps its place across a tab switch.");

            foreach (var query in new[] { "tab key", "keyboard navigation", "highlight each item" })
            {
                Search().Text = query;
                await WaitForSettingsSearch(window, view, query, token);
                await ExpectOffset(0, "Search results start at the top without changing the saved section offset.");
                Check(!selection.IsVisible && VisualChildren(rail).OfType<Button>().Any(item =>
                    AutomationProperties.GetName(item) == "Keyboard & Mouse" &&
                    char.IsDigit(AutomationProperties.GetItemStatus(item).FirstOrDefault())),
                    "Filtering replaces the selected row background with per-section match counts.");
                Check(VisualChildren(view).OfType<TextBlock>().Any(label => label.Text == "Tab highlights each item on a page"),
                    $"Settings search finds the Tab focus switch for {query}.");
            }
            Search().Clear();
            await ExpectOffset(offset, "Leaving search restores the section's position.");
            Search().Text = "middle button";
            window.Select(other);
            window.Select(tab);
            await Idle(window, token);
            Check(Search().Text == "middle button", "A Settings tab retains its search query across a tab switch.");
            window.CloseSettings();
            window.ShowSettingsCategory("Keyboard & Mouse");
            await ExpectOffset(0, "A new Settings tab starts without the old tab's position.");
            Check(View() != view && Search().Text.Length == 0, "Closing Settings forgets the previous tab's query.");
            var prefs = app.Prefs;
            var saved = (prefs.Look, prefs.FloatingNewTab, prefs.InstantMotion, prefs.SiteIcons, prefs.AlwaysShowAddress, prefs.AddressWidth, prefs.AddressAbovePage);
            var layout = (prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.Narrowed, prefs.PageCard);
            try
            {
                prefs.InstantMotion = true;
                prefs.FloatingNewTab = false;
                prefs.AlwaysShowAddress = true;
                View().SwitchTo("Appearance");
                await Idle(window, token);
                Button Action(string label) => VisualChildren(Section()).OfType<Button>().Single(item =>
                    AutomationProperties.GetName(item) == label);
                async Task Choose(string label)
                {
                    var item = Action(label);
                    item.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, item));
                    await Idle(window, token);
                }
                var rings = VisualChildren(Section()).OfType<Border>().Where(item =>
                    AutomationProperties.GetAutomationId(item) == "PictureRing").ToList();
                Check(rings.Count == 9 && rings.All(r => r.RenderSize == new Size(82, 56) &&
                    r.BorderThickness == new Thickness(2) && r.Child.RenderSize == new Size(76, 50)),
                    "Appearance, tab position and page insets use the release picture and selection ring.");
                foreach (var (name, look) in new[] { ("Light", Look.Light), ("Dark", Look.Dark), ("Auto", Look.System) })
                {
                    await Choose(name);
                    Check(prefs.Look == look && AutomationProperties.GetItemStatus(Action(name)) == "Selected",
                        $"The {name} picture applies and remains selected.");
                }
                RadioButton Segment(string name) => VisualChildren(Section()).OfType<RadioButton>()
                    .Single(item => AutomationProperties.GetName(item) == name);
                async Task SelectSegment(string name)
                {
                    var item = Segment(name);
                    Check(item.IsEnabled, $"The {name} option is available.");
                    item.IsChecked = true;
                    await Idle(window, token);
                    Check(Segment(name).IsChecked == true, $"The selected segment stays on {name}.");
                }
                Check(new Preferences().SiteIcons, "New profiles start with the release's site icon choice.");
                await SelectSegment("Letters");
                Check(!prefs.SiteIcons && Segment("Site icons").IsChecked == false,
                    "The letter choice switches off site images.");
                await SelectSegment("Site icons");
                Check(prefs.SiteIcons && Segment("Letters").IsChecked == false,
                    "The site icon choice restores them.");
                foreach (var name in new[] { "Top", "Left", "Right", "Icons only" })
                {
                    await Choose(name);
                    if (name == "Top")
                    {
                        await SelectSegment("Medium");
                        Check(prefs.AddressWidth == AddressWidth.Medium, "The wider top address field is selected.");
                        await SelectSegment("Small");
                        Check(prefs.AddressWidth == AddressWidth.Small, "The small top address field is selected.");
                    }
                    if (name == "Left")
                    {
                        await SelectSegment("Above the page");
                        Check(prefs.AddressAbovePage, "The field moves above the page.");
                        await SelectSegment("Sidebar");
                        Check(!prefs.AddressAbovePage, "The field returns to the sidebar.");
                    }
                    Check(AutomationProperties.GetItemStatus(Action(name)) == "Selected" &&
                        (prefs.Layout == TabLayout.AcrossTop) == (name == "Top") &&
                        (prefs.Sidebar == SidebarState.Icons) == (name == "Icons only") &&
                        prefs.SidebarOnRight == (name is "Right" or "Icons only") && !prefs.Narrowed,
                        $"The {name} picker saves the tab layout and reflects it after the browser redraw.");
                }
                foreach (var name in new[] { "Edge to edge", "As a card" })
                {
                    await Choose(name);
                    Check(prefs.PageCard == (name == "As a card") && AutomationProperties.GetItemStatus(Action(name)) == "Selected",
                        $"The {name} page setting reflects the saved choice.");
                }
                foreach (var words in new[] { "arc", "auto archive", "peek" })
                {
                    Search().Text = words;
                    await WaitForSettingsSearch(window, View(), words, token);
                    Check(Action("Set Up Like Arc").IsEnabled, $"Arc setup is searchable by {words}.");
                }
                Search().Clear();
                View().SwitchTo("Spaces & Pins");
                await Idle(window, token);
                var prior = (prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.UsesSpaces,
                    prefs.PinsGoHome, prefs.PinsPeek, prefs.CloseAfterHours, prefs.PeekModifier);
                await Choose("Set Up Like Arc");
                Check(prefs.CanUndoArc(), "The setup can be undone from Spaces and Pins.");
                await Choose("Undo Arc setup");
                Check(!prefs.FloatingNewTab && !prefs.CanUndoArc() &&
                    prior == (prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.UsesSpaces,
                        prefs.PinsGoHome, prefs.PinsPeek, prefs.CloseAfterHours, prefs.PeekModifier),
                    "Undo restores the previous window and pin choices.");
            }
            finally
            {
                if (prefs.CanUndoArc()) prefs.UndoArc();
                (prefs.Look, prefs.FloatingNewTab, prefs.InstantMotion, prefs.SiteIcons, prefs.AlwaysShowAddress, prefs.AddressWidth, prefs.AddressAbovePage) = saved;
                (prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.Narrowed, prefs.PageCard) = layout;
                app.PreferencesChanged();
            }
        }
        finally { window.CloseRequested(); }
    }
}
