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
        }
        finally { window.CloseRequested(); }
    }
}
