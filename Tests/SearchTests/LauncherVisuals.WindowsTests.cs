using System.Windows.Automation;
using System.Windows.Media.Effects;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseLauncherVisuals(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Launcher visuals use a disposable profile and a loopback origin.");
        var standard = Launcher.Placement(new Size(1920, 1000));
        Check(standard is (560, 648, 180, 338), "The launcher is centred with a 32-DIP shadow gutter and the release screen inset.");
        var small = Launcher.Placement(new Size(400, 300));
        Check(small.Width == 336 && small.X == 0 && small.Y == 54 && small.ListHeight == 124,
            "The launcher fits the pointer's small monitor and reserves room below the list.");
        Check(AddressLine.Look(true, true, true) == AddressLine.Style.Pill &&
            AddressLine.Look(true, true, false) == AddressLine.Style.Centred &&
            AddressLine.Look(false, true, true) == AddressLine.Style.Full,
            "Only a site-only address in the Arc sidebar uses the pill style.");
        Check(AddressLine.Truncate("paypal.com.evil.example", true, 13, text => text.Length) == "…evil.example" &&
            AddressLine.Truncate("https://example.test/ending", false, 12, text => text.Length) == "https:…nding" &&
            AddressLine.Truncate("a\u0301bc", false, 3, text => text.Length) == "a\u0301…",
            "Narrow addresses keep the site ending or both ends of a full address without splitting a grapheme.");
        Check(AddressLine.CentreShift(200, 80, 120) == 50 && AddressLine.CentreShift(200, 180, -120) == -10,
            "Centring is bounded by the line width and the room beside the site.");

        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.AlwaysShowAddress, prefs.AddressAbovePage,
            prefs.ShowFullAddress, prefs.AddressWidth, prefs.PaneToolbars, prefs.ArcSidebar, prefs.CompactTabStrip,
            prefs.FloatingAddressOnClick, prefs.InstantMotion, prefs.Look, prefs.GlobalLauncher,
            prefs.LauncherShortcut, prefs.LauncherInSearch, prefs.ReturnTakesTop, prefs.AlternateSearchEngine);
        Launcher? launcher = null;
        try
        {
            prefs.InstantMotion = prefs.AlwaysShowAddress = prefs.CompactTabStrip = prefs.ShowFullAddress = true;
            prefs.PaneToolbars = prefs.FloatingAddressOnClick = false;
            prefs.AddressWidth = AddressWidth.Medium;
            prefs.Layout = TabLayout.AcrossTop;
            prefs.Sidebar = SidebarState.Full;
            window.RefreshPreferences();
            await Idle(window, token);

            var resting = Visible<Button>(window, "AddressLine");
            Check(resting.Width == 340 && Near(resting.ActualHeight, 28), "The compact top strip uses the 340 by 28 DIP address line.");
            resting.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(window, token);
            var inline = Visible<Border>(window, "InlineAddressField");
            var input = AddressEditor(window);
            Check(!window.FloatingAddressVisible && Near(inline.ActualWidth, resting.ActualWidth) &&
                Near(inline.ActualHeight, resting.ActualHeight) && input.FontSize == 12 &&
                input.SelectionLength == input.Text.Length,
                "Editing in place keeps the resting bounds and selects the address.");
            var suggestion = new Uri(origin + "/launcher-visual-suggestion");
            window.Library.Record(new Tab { Title = "Launcher visual suggestion", Url = suggestion.AbsoluteUri });
            input.Text = "launcher visual suggestion";
            await Idle(window, token);
            var below = Visible<Border>(window, "InlineAddressSuggestions");
            Check(Near(below.ActualWidth, inline.ActualWidth) &&
                Near(below.TranslatePoint(default, window).Y - inline.TranslatePoint(default, window).Y,
                    inline.ActualHeight + AddressLine.SuggestionGap) && !below.HasAnimatedProperties,
                "Suggestions hang beneath the inline editor at its width and appear immediately with reduced motion.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(resting.Opacity == 1, "Escape restores the resting address.");

            prefs.Layout = TabLayout.Sidebar;
            prefs.AddressAbovePage = prefs.ShowFullAddress = false;
            prefs.ArcSidebar = true;
            window.RefreshPreferences();
            await Idle(window, token);
            resting = Visible<Button>(window, "AddressLine");
            Check(VisualChildren(resting).OfType<Button>().Any(button => (string?)button.ToolTip == "Site Settings" && button.IsVisible) &&
                VisualChildren(resting).OfType<Button>().Any(button => (string?)button.ToolTip == "Copy Address") &&
                !AutomationProperties.GetHelpText(resting).Contains('/'),
                "The Arc pill exposes the host, copy action, and site settings.");

            prefs.GlobalLauncher = prefs.LauncherInSearch = true;
            prefs.ReturnTakesTop = false;
            prefs.LauncherShortcut = LauncherKey.Suggested;
            prefs.Look = Look.Light;
            app.ToggleLauncher();
            await Idle(window, token);
            launcher = app.GlobalField ?? throw new InvalidOperationException("The launcher is not on screen.");
            var field = Visible<Border>(launcher, "LauncherField");
            var editor = VisualChildren(field).OfType<TextBox>().Single();
            var placeholder = VisualChildren(field).OfType<TextBlock>().Single();
            Check(Near(field.ActualHeight, 50) && Near(field.ActualWidth, launcher.ActualWidth - 64) &&
                field.CornerRadius.TopLeft == 14 && editor.FontSize == 15.5 && placeholder.IsVisible &&
                FocusManager.GetFocusedElement(launcher) == editor && editor.ContextMenu?.Items.OfType<MenuItem>()
                    .Any(item => Equals(item.Header, "Paste and Go")) == true,
                "The launcher draws a rounded 50-DIP field with the release type, placeholder, focus, and Paste and Go.");
            var suggested = Address.Editable(suggestion);
            var lead = suggested[..^4];
            launcher.Type(lead);
            Check(launcher.FinishedPlace == suggestion.AbsoluteUri && editor.SelectedText == suggested[^4..] &&
                launcher.Take(Key.Back) && launcher.FinishedPlace == null && editor.Text == lead,
                "The completion tail is selected and Backspace can remove just the suggested text.");
            launcher.Type("launcher visual suggestion");
            await Idle(window, token);
            var list = Visible<Border>(launcher, "LauncherSuggestions");
            Check(Near(list.ActualWidth, field.ActualWidth) && list.CornerRadius.TopLeft == 14 &&
                Near(list.TranslatePoint(default, launcher).Y - field.TranslatePoint(default, launcher).Y, 58) &&
                !placeholder.IsVisible && !list.HasAnimatedProperties,
                "Launcher suggestions form their own card with the eight-DIP gap and reduced motion.");
            if (!SystemParameters.HighContrast)
            {
                var light = field.Background;
                prefs.Look = Look.Dark;
                launcher.RefreshLook();
                Check(field.Background is SolidColorBrush { Color.R: 25 } && field.Background != light &&
                    field.Effect is DropShadowEffect { BlurRadius: 24, ShadowDepth: 8 } &&
                    list.Effect is DropShadowEffect { BlurRadius: 20, ShadowDepth: 6 },
                    "Launcher surfaces follow the active theme and draw separate shadows.");
            }
            Check(launcher.Take(Key.Tab) && launcher.Picked == 0 && launcher.Completed != launcher.Draft &&
                editor.Text == launcher.Completed && editor.SelectionLength > 0 &&
                launcher.Take(Key.Tab, ModifierKeys.Shift) && launcher.Picked == -1 && editor.Text == launcher.Draft,
                "Tab and Shift+Tab preview a suggestion and restore the typed words after leaving the list.");
            prefs.AlternateSearchEngine = new SearchEngine("Unavailable", origin + "/search");
            Check(launcher.Take(Key.Enter, ModifierKeys.Shift) && app.GlobalField == launcher &&
                AutomationProperties.GetHelpText(editor).Length > 0 && !field.RenderTransform.HasAnimatedProperties,
                "A refused search keeps the draft on screen without shaking when motion is reduced.");
            launcher.Take(Key.Escape);
            launcher = null;
            app.ToggleLauncher();
            await Idle(window, token);
            launcher = app.GlobalField ?? throw new InvalidOperationException("The launcher did not reopen.");
            editor = VisualChildren(launcher).OfType<TextBox>().Single();
            Check(launcher.Draft == "launcher visual suggestion" && editor.SelectionLength == editor.Text.Length,
                "Reopening selects the saved draft so typing replaces it.");
        }
        finally
        {
            (launcher ?? app.GlobalField)?.Dismiss(false, keepDraft: false);
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            (prefs.Layout, prefs.Sidebar, prefs.AlwaysShowAddress, prefs.AddressAbovePage,
                prefs.ShowFullAddress, prefs.AddressWidth, prefs.PaneToolbars, prefs.ArcSidebar, prefs.CompactTabStrip,
                prefs.FloatingAddressOnClick, prefs.InstantMotion, prefs.Look, prefs.GlobalLauncher,
                prefs.LauncherShortcut, prefs.LauncherInSearch, prefs.ReturnTakesTop, prefs.AlternateSearchEngine) = saved;
            window.RefreshPreferences();
        }

        static bool Near(double a, double b) => Math.Abs(a - b) < 1;
        static T Visible<T>(DependencyObject root, string id) where T : FrameworkElement => VisualChildren(root)
            .OfType<T>().Single(item => item.IsVisible && AutomationProperties.GetAutomationId(item) == id);
    }
}
