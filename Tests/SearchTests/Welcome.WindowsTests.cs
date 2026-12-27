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
        Button LayoutChoice(string id) => VisualChildren(window).OfType<Button>().Single(b =>
            b.IsVisible && AutomationProperties.GetAutomationId(b) == id);
        var sidebar = LayoutChoice("WelcomeSidebar");
        var strip = LayoutChoice("WelcomeTabStrip");
        var width = window.Width;
        var height = window.Height;
        var size = window.WindowState;
        window.WindowState = WindowState.Normal;
        window.Width = 740;
        window.Height = 540;
        await Layout();
        var cardOffset = strip.TranslatePoint(new Point(), sidebar);
        Check(Math.Abs(sidebar.ActualWidth - 254) <= 1 && Math.Abs(sidebar.ActualHeight - 156) <= 1 &&
            Math.Abs(cardOffset.X - sidebar.ActualWidth - 12) <= 1 && Math.Abs(cardOffset.Y) <= 1,
            "Two 254 × 156 layout choices share the 520-point column with a 12-point gap.");
        var preview = VisualChildren(window).OfType<Grid>().Where(view =>
            AutomationProperties.GetAutomationId(view) == "WelcomeMiniature").ToArray();
        Check(preview.Length == 2 && preview.All(p => Math.Abs(p.ActualHeight - 110) <= 1 &&
            Math.Abs(p.ActualWidth - 234) <= 1), "Each preview is 110 points tall, inset ten points.");
        var track = VisualChildren(window).OfType<Border>().Single(b => AutomationProperties.GetName(b) == "Tabs wear");
        Check(Math.Abs(track.ActualHeight - 28) < 1 && Math.Abs(track.TranslatePoint(new Point(), sidebar).Y -
            sidebar.ActualHeight - 22) <= 1, "The glyph picker sits 22 points below the layout choices.");
        var arc = VisualChildren(window).OfType<Grid>().Single(item => AutomationProperties.GetAutomationId(item) == "WelcomeArc");
        Check(Math.Abs(arc.TranslatePoint(new Point(), track).Y - track.ActualHeight - 22) <= 1 &&
            arc.TranslatePoint(new Point(0, arc.ActualHeight), window).Y < advanceOnThisPage().TranslatePoint(new Point(), window).Y,
            "The Arc card clears the footer on a short window.");
        Button advanceOnThisPage() => VisualChildren(window).OfType<Button>().Single(b =>
            b.IsVisible && AutomationProperties.GetName(b) == "Continue");
        Border[] Swatches(Grid view) => VisualChildren(view).OfType<Border>().Where(b =>
            AutomationProperties.GetAutomationId(b) == "WelcomeIcon").ToArray();
        void CheckPreviews()
        {
            foreach (var view in preview)
            {
                var marks = Swatches(view);
                var points = marks.Select(b => b.TranslatePoint(new Point(), view)).ToArray();
                var column = view == preview[0];
                Check(points.Length == 4 && points.All(p => p.X >= 7 && p.X + 10 <= view.ActualWidth - 7) &&
                    (column ? points.All(p => Math.Abs(p.X - 8) <= 1) && Math.Abs(points[3].Y - points[0].Y - 42) < 1
                            : points.All(p => Math.Abs(p.Y - 8) <= 1) && Math.Abs(points[0].X - 38) <= 1 &&
                              points[3].X > points[0].X + 80),
                    "The sidebar dots and icons align at the left. Four strip icons fit even at minimum width.");
            }
        }
        CheckPreviews();
        window.Width = window.MinWidth;
        await Layout();
        CheckPreviews();
        window.Width = width;
        window.Height = height;
        window.WindowState = size;
        await Layout();
        var icons = preview.SelectMany(Swatches).ToArray();
        Check(icons.All(i => Math.Abs(i.Opacity - .7) < .001) && (SystemParameters.HighContrast ||
            icons.Select(i => ((SolidColorBrush)i.Background).Color).Distinct().Count() == 4),
            "Both previews show four different site colours by default.");
        await Click("Tab strip");
        await Click("Letters");
        Check(ReferenceEquals(strip, LayoutChoice("WelcomeTabStrip")) && AutomationProperties.GetItemStatus(strip) == "Selected" &&
            AutomationProperties.GetItemStatus(sidebar) == "" && icons.All(i => i.Opacity == 0) &&
            preview.All(view => VisualChildren(view).OfType<TextBlock>().Select(t => t.Text).SequenceEqual(["G", "M", "Y", "W"])),
            "A layout change preserves both controls and switching glyphs updates both previews.");
        await Click("Set Up Like Arc");
        Check(prefs.LooksLikeArc() && AutomationProperties.GetItemStatus(sidebar) == "Selected" && OnPage("Undo"),
            "Arc setup selects the left-hand layout and offers Undo immediately.");
        await Click("Undo");
        Check(prefs.Layout == TabLayout.AcrossTop && !prefs.SiteIcons && !prefs.LooksLikeArc() &&
            AutomationProperties.GetItemStatus(strip) == "Selected", "Undo restores the strip without changing the icon choice.");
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
        var doors = VisualChildren(footer).OfType<Button>().Where(button => button.IsVisible).ToArray();
        Check(doors.Select(AutomationProperties.GetName).SequenceEqual(["Extensions (Ctrl+Alt+E)", "Bookmarks"]),
            "A fresh profile exposes both Extensions and Bookmarks at the foot of the sidebar.");
        var origin = doors[0].TranslatePoint(new Point(), window);
        Check(doors.All(button => button.ActualWidth == 26 && button.ActualHeight == 26) && Math.Abs(origin.X - 10) < 1 &&
            Math.Abs(window.ActualHeight - origin.Y - 36) < 1,
            "The fresh profile's footer buttons stay ten points from the left and bottom edges.");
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
                    color.R == (look == Look.Dark ? 25 : 255) &&
                    !VisualChildren(window).OfType<Border>().Any(b => b.IsVisible && b.Background is GradientBrush &&
                        b.ActualWidth >= window.ActualWidth - 2 && b.ActualHeight >= window.ActualHeight - 2),
                    "A fresh space has neutral colours without a full-window gradient.");
                var web = Design.WebBackground(look);
                Check(web.R == color.R && web.G == color.G && web.B == color.B,
                    "WebView2 starts with the same neutral colour as the page card.");
                if (look == Look.Dark)
                {
                    window.FocusAddress(true);
                    await Layout();
                    var outline = VisualChildren(window).OfType<Border>().Single(item =>
                        AutomationProperties.GetAutomationId(item) == "FloatingAddressField");
                    var content = (FrameworkElement)window.Content;
                    var bitmap = new System.Windows.Media.Imaging.RenderTargetBitmap((int)content.ActualWidth,
                        (int)content.ActualHeight, 96, 96, PixelFormats.Pbgra32);
                    bitmap.Render(content);
                    void Sample(FrameworkElement element, double x, double y, int expected, string surface, int tolerance = 0)
                    {
                        var point = element.TranslatePoint(new Point(x, y), content);
                        var pixel = new byte[4];
                        bitmap.CopyPixels(new Int32Rect((int)point.X, (int)point.Y, 1, 1), pixel, 4, 0);
                        Check(pixel[3] == 255 && pixel[0] == pixel[1] && pixel[1] == pixel[2] &&
                            Math.Abs(pixel[0] - expected) <= tolerance,
                            $"{surface} expected grey {expected}, rendered {pixel[2]}, {pixel[1]}, {pixel[0]}.");
                    }
                    // Unoccupied areas in the dark reference window, away from text and shadows.
                    Sample(content, 42, content.ActualHeight * .6, 16, "Sidebar");
                    Sample(content, 112, 66, 37, "Selected tab", 1);
                    Sample(card, card.ActualWidth / 2, 64, 25, "Page card");
                    if (VisualTreeHelper.GetDpi(content).DpiScaleX == 1)
                    {
                        Sample(card, 0, 100, 38, "Page rim", 1);
                        Sample(outline, outline.ActualWidth / 2, 0, 42, "Address rim", 1);
                    }
                    Sample(outline, outline.ActualWidth * .8, outline.ActualHeight / 2, 25, "Address fill");
                    Check(outline.BorderBrush is SolidColorBrush { Color.R: 42, Color.G: 42, Color.B: 42 },
                        "The dark address edge is subtler than other dividers.");
                    window.RunShortcut(Key.Escape, ModifierKeys.None);
                    await Layout();
                }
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
