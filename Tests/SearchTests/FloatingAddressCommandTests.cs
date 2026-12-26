using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static TextBox AddressEditor(BrowserWindow window) => VisualChildren(window).OfType<TextBox>()
        .Single(box => box.IsVisible && AutomationProperties.GetName(box) == "Search or enter an address");

    private static Button RestingAddress(BrowserWindow window) => VisualChildren(window).OfType<Button>()
        .Single(button => button.IsVisible && AutomationProperties.GetName(button) == "Address (Ctrl+L)");

    private static async Task ExerciseFloatingAddress(BrowserWindow window, App app, CancellationToken token)
    {
        var prefs = app.Prefs;
        var active = window.Active!;
        Check(!prefs.FloatingAddressOnClick && !prefs.FloatingAddressOnCommand && !prefs.FieldOnWindow,
            "Floating address and window centering options are off by default.");
        prefs.AlwaysShowAddress = true;
        prefs.Sidebar = SidebarState.Full;
        foreach (var (layout, above) in new[] { (TabLayout.AcrossTop, false), (TabLayout.Sidebar, false), (TabLayout.Sidebar, true) })
        {
            prefs.Layout = layout;
            prefs.AddressAbovePage = above;
            window.RefreshPreferences();
            await Idle(window, token);
            foreach (var floating in new[] { false, true })
            {
                prefs.FloatingAddressOnCommand = floating;
                prefs.FloatingAddressOnClick = !floating;
                window.RunShortcut(Key.L, ModifierKeys.Control);
                await Idle(window, token);
                Check(window.FloatingAddressVisible == floating && AddressEditor(window).Text == active.Url,
                    "Ctrl+L respects its own toggle in all three layouts.");
                window.RunShortcut(Key.L, ModifierKeys.Control);
                await Idle(window, token);
                Check(!VisualChildren(window).OfType<TextBox>().Any(box => box.IsVisible &&
                    AutomationProperties.GetName(box) == "Search or enter an address"), "Ctrl+L again dismisses the field.");
                RestingAddress(window).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                await Idle(window, token);
                Check(window.FloatingAddressVisible != floating && AddressEditor(window).Text == active.Url,
                    "Clicking the address follows the separate click preference.");
                window.RunShortcut(Key.Escape, ModifierKeys.None);
            }
        }
        prefs.AddressAbovePage = false;
        prefs.SidebarWidth = 240;
        prefs.SidebarOnRight = false;
        foreach (var centered in new[] { true, false })
        {
            prefs.FieldOnWindow = centered;
            window.RefreshPreferences();
            await Idle(window, token);
            window.FocusAddress(true);
            await Idle(window, token);
            var input = AddressEditor(window);
            var field = VisualChildren(window).OfType<Border>().Single(border => border.IsVisible &&
                AutomationProperties.GetAutomationId(border) == "FloatingAddressField" && input.IsDescendantOf(border));
            var middle = field.TranslatePoint(new Point(field.ActualWidth / 2, 0), window).X;
            var expected = (window.ActualWidth + (centered && Omnibox.ClearsColumn(window.ActualWidth, 240) ? 0 : 240)) / 2;
            Check(Math.Abs(middle - expected) < 2, "The field centers on the selected page or window.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
        }
        window.OpenSettings();
        await Idle(window, token);
        var settings = VisualChildren(window).OfType<WpfSettings>().Single();
        var search = VisualChildren(settings).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Find a setting");
        foreach (var on in new[] { false, true })
        {
            prefs.AlwaysShowAddress = on;
            search.Clear();
            search.Text = "floating address";
            await WaitForSettingsSearch(window, settings, search.Text, token);
            await Idle(window, token);
            var toggle = VisualChildren(settings).OfType<CheckBox>().Single(box =>
                AutomationProperties.GetName(box) == "Ctrl+L opens the floating address field");
            Check(toggle.IsEnabled == on, "The Ctrl+L preference applies only with a visible address line.");
            toggle.IsChecked = on;
            toggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            var directory = Path.Combine(app.DataPath, "address-preferences");
            var store = new Store(directory);
            store.Write("settings", prefs);
            Check(store.Read("settings", () => new Preferences()).FloatingAddressOnCommand == on,
                "The saved Ctrl+L option is restored.");
        }
        search.Clear();
        prefs.FloatingAddressOnClick = prefs.FloatingAddressOnCommand = false;
        window.Select(active);
        foreach (var full in new[] { false, true })
        {
            prefs.ShowFullAddress = full;
            window.RefreshPreferences();
            await Idle(window, token);
            var label = AutomationProperties.GetHelpText(RestingAddress(window));
            Check(label == (full ? active.Url : new Uri(active.Url).Host),
                "The address bar can show just the site, hiding the port and path.");
        }
        window.RefreshPreferences();
        await Idle(window, token);
    }
}
