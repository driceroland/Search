using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    // Run before opening any settings tabs, using the real first window of a clean data directory.
    private static async Task ExerciseWelcome(App app, BrowserWindow window, CancellationToken token)
    {
        var prefs = app.Prefs;
        Check(!prefs.Welcomed && window.Welcoming && prefs.PageCard && prefs.SiteIcons &&
            prefs.Layout == TabLayout.Sidebar && prefs.Look == Look.System && prefs.HomeTheme == null,
            "The first regular window opens Welcome with system colours, a page card and site icons.");
        Check(System.Text.Json.JsonSerializer.Deserialize<Preferences>("{}")?.Welcomed == true,
            "Profiles saved before Welcome was introduced keep opening straight into the browser.");
        var instant = prefs.InstantMotion;
        prefs.InstantMotion = true;
        await Layout();
        Check(OnPage("Search") && !VisualChildren(window).OfType<CardEdge>().Any(card => card.IsVisible), "Welcome covers the browser before the first step.");
        var advance = VisualChildren(window).OfType<Button>().Single(b => AutomationProperties.GetName(b) == "Continue");
        Check(advance.ActualHeight == 34 && advance.Tag is CornerRadius { TopLeft: 17 } && advance.Padding.Left == 16,
            "The primary action is a full capsule with sixteen-point horizontal insets.");
        await Click("Continue");
        Check(OnPage("Bring things over."), "The import step can be visited without reading a live profile.");
        var file = VisualChildren(window).OfType<Button>().Single(b => b.IsVisible &&
            AutomationProperties.GetName(b) == "From a file another browser exported…");
        Check(file.ActualHeight == 24 && file.Tag is CornerRadius { TopLeft: 12 } && file.Padding.Left == 10 &&
            file.BorderBrush == window.FindResource("Hairline"), "File import uses the smaller outlined capsule.");
        var fixture = new WelcomePanel(window, app, new StackPanel(), () => { });
        var sources = fixture.Bring([new("Edge · Default", "one", null), new("Chrome · Work", null, "two"),
            new("Chrome · Home", "three", "four")]);
        sources.Measure(new Size(520, 600));
        sources.Arrange(new Rect(0, 0, 520, 600));
        var profiles = VisualChildren(sources).OfType<RadioButton>().ToArray();
        var choices = VisualChildren(sources).OfType<CheckBox>().ToArray();
        Check(profiles.Select(p => AutomationProperties.GetName(p)).SequenceEqual(["Edge", "Chrome · Work", "Chrome · Home"]) &&
            choices[0].IsEnabled && !choices[1].IsEnabled, "The profile selector disambiguates multiple profiles from one browser.");
        profiles[1].IsChecked = true;
        Check(!choices[0].IsEnabled && choices[1].IsEnabled, "Changing the import source refreshes the available choices.");
        profiles[2].IsChecked = true;
        Check(choices.All(c => c.IsEnabled), "A source with both stores offers both choices.");
        await Click("Continue");
        Check(OnPage("Two ways to hold it."), "The layout step follows import.");
        await Click("Tab strip");
        await Click("Letters");
        await Click("Back");
        await Click("Continue");
        Check(prefs.Layout == TabLayout.AcrossTop && !prefs.SiteIcons, "Back and Continue preserve layout choices.");
        await Click("Sidebar");
        await Click("Site icons");
        await Click("Continue");
        Check(OnPage("Links from other apps."), "Windows default-app help is available without changing the OS default.");
        await Click("Continue");
        Check(OnPage("Search for iPhone, early."), "The optional last step needs no sign-up to finish.");
        await Click("Start browsing");
        Check(!window.Welcoming && prefs.Welcomed && prefs.SiteIcons && prefs.Layout == TabLayout.Sidebar,
            "Finishing Welcome retains choices and returns to the browser.");
        var footer = VisualChildren(window).OfType<WrapPanel>().Single(item =>
            AutomationProperties.GetAutomationId(item) == "SidebarFooter");
        var bookmark = VisualChildren(footer).OfType<Button>().Single(button => button.IsVisible);
        var origin = bookmark.TranslatePoint(new Point(), window);
        Check(AutomationProperties.GetName(bookmark) == "Bookmarks" && bookmark.ActualWidth == 26 &&
            bookmark.ActualHeight == 26 && Math.Abs(origin.X - 10) < 1 &&
            Math.Abs(window.ActualHeight - origin.Y - 36) < 1,
            "On a fresh profile the foot contains just Bookmarks, ten points from the left and bottom edges.");
        foreach (var look in new[] { Look.Dark, Look.Light })
        {
            prefs.Look = look;
            window.RefreshPreferences();
            await Layout();
            var card = Card();
            Check(card is { IsVisible: true, HasCard: true, Child.Clip: not null } &&
                card.CornerRadius.TopLeft == 9.5 && card.Margin == new Thickness(0, 8, 8, 8),
                "A new page has a clipped 9.5-point card inset eight points from the window.");
            if (!SystemParameters.HighContrast)
            {
                Check(card.Background is SolidColorBrush { Color: var color } && color.R == color.G && color.G == color.B &&
                    (look == Look.Dark ? color.R < 60 : color.R > 225) &&
                    !VisualChildren(window).OfType<Border>().Any(b => b.IsVisible && b.Background is GradientBrush &&
                        b.ActualWidth >= window.ActualWidth - 2 && b.ActualHeight >= window.ActualHeight - 2),
                    "A fresh space has neutral colours without a full-window gradient.");
            }
        }
        window.FocusAddress(true);
        await Layout();
        var field = VisualChildren(window).OfType<Border>().Single(item =>
            AutomationProperties.GetAutomationId(item) == "FloatingAddressField");
        Check(field.CornerRadius.TopLeft == 14 && field.BorderThickness.Top == 1 && field.ActualHeight == 50 &&
            AddressEditor(window).FontSize == 15.5 && field.Background == Card().Background,
            "The focused field keeps the page colour, hairline, release type size and radius.");
        if (!SystemParameters.HighContrast)
            Check(field.Effect is System.Windows.Media.Effects.DropShadowEffect { BlurRadius: 24, ShadowDepth: 8 } &&
                VisualChildren(window).OfType<Border>().Any(item => item.IsVisible &&
                    AutomationProperties.GetAutomationId(item) == "AddressGlow"),
                "A plain Home field has both the drop shadow and separate ink glow.");
        window.RunShortcut(Key.Escape, ModifierKeys.None);
        prefs.Look = Look.System;
        using var tray = app.CreateTrayMenu();
        tray.Items.Cast<System.Windows.Forms.ToolStripItem>().Single(item => item.Text == "Welcome…").PerformClick();
        await Layout();
        Check(window.Welcoming && OnPage("Search"), "Welcome can be reopened from the tray.");
        await Click("Skip");
        Check(!window.Welcoming && prefs.Welcomed && Card().IsVisible, "Skip returns to the same window.");
        prefs.InstantMotion = instant;

        CardEdge Card() => VisualChildren(window).OfType<CardEdge>().Single(item => AutomationProperties.GetAutomationId(item) == "PageCard");
        bool OnPage(string title) => VisualChildren(window).OfType<TextBlock>().Any(label => label.IsVisible && label.Text == title);
        async Task Layout()
        {
            await Idle(window, token);
            window.UpdateLayout();
        }
        async Task Click(string name)
        {
            var panel = VisualChildren(window).OfType<WelcomePanel>().Single();
            var control = VisualChildren(panel).OfType<System.Windows.Controls.Primitives.ButtonBase>()
                .Single(b => b.IsVisible && AutomationProperties.GetName(b) == name);
            if (control is RadioButton option) option.IsChecked = true;
            else control.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Layout();
        }
    }
}
