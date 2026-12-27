using System.Windows.Automation;
using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseIconBackdrop(BrowserWindow window, Tab tab, CancellationToken token)
    {
        using var budget = CancellationTokenSource.CreateLinkedTokenSource(token);
        budget.CancelAfter(TimeSpan.FromSeconds(30));
        token = budget.Token;
        await CheckIconRaster();

        var app = (App)Application.Current;
        var page = window.GetPage(tab);
        var origin = page.Source ?? throw new InvalidOperationException("The icon fixture needs a loaded page.");
        Check(app.IsTest && origin.IsLoopback, "Icon appearance uses the private smoke profile and loopback pages.");
        var prefs = window.Prefs;
        var saved = (prefs.Look, prefs.Sidebar, prefs.Layout, prefs.ListPins, prefs.ListedPinTiles,
            prefs.RingsKeptAwakeTabs, prefs.KeepsSitesAwake, prefs.AwakeSites, prefs.FoldToIcons, prefs.OpenedIconPills);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.ListPins = prefs.ListedPinTiles = prefs.RingsKeptAwakeTabs = false;
        prefs.SiteIcons = true;
        prefs.PinColours = false;
        tab.SetPin(true);
        tab.Name = "Toolbar specimen";
        var looseUrl = new Uri(origin, "/icon-backdrop-loose");
        var loose = window.OpenTab(looseUrl.AbsoluteUri, foreground: false);
        loose.Name = "Loose icon specimen";
        var shared = new SpacesExport.Pin("Shared icon specimen", new Uri(origin, "/icon-backdrop-shared").AbsoluteUri);
        window.Library.SharedPins.Add(shared);
        try
        {
            window.Select(tab, false);
            await Refresh(Look.Light);
            var white = await ReplaceIcon("white", IconBackdrop.Plate.Dark, dark: false);
            await Poll(() => Mark(tab.Label, white), token, "The active square displays the real white favicon.");
            Check(Plate(tab.Label, white)?.Background is SolidColorBrush { Color: { R: 0, A: 184 } } &&
                Tile(tab.Label)?.BorderBrush is not ImageBrush,
                "A pale favicon has its plate even with pin colours off.");

            prefs.PinColours = true;
            await Refresh(Look.Light);
            if (!SystemParameters.HighContrast) await CheckOutline(tab.Label, white);
            else Check(Tile(tab.Label)?.BorderBrush == SystemColors.HighlightBrush,
                "High contrast uses the Windows highlight edge.");

            window.Select(loose, false);
            await WaitFor(window.GetPage(loose), looseUrl.AbsolutePath, token);
            await Idle(window, token);
            await Poll(() => Mark(loose.Label, white), token, "A loose tab can display the cached favicon.");
            Check(Plate(loose.Label, white) == null && Plate(tab.Label, white) != null &&
                Tile(tab.Label) is { } inactive && inactive.TryFindResource("PinColourHover") == null &&
                ReferenceEquals(inactive.Background, inactive.FindResource("PinRest")),
                "A loose tab draws the same favicon without a plate and the inactive square has its regular ground.");

            var black = await ReplaceIcon("black", IconBackdrop.Plate.Light, dark: true);
            await Poll(() => Mark(tab.Label, black), token, "A favicon changed by a background page replaces its visible mark.");
            Check(Plate(tab.Label, black) == null && Mark(tab.Label, white) == null,
                "The pale icon's plate leaves with the old image on the light square.");
            await Refresh(Look.Dark);
            Check(Plate(tab.Label, black)?.Background is SolidColorBrush { Color: { R: 255, A: 235 } } &&
                Plate(shared.Title, black) != null && Mark(loose.Label, black) != null && Plate(loose.Label, black) == null,
                "Both dark squares plate the replacement while the loose tab shows the updated cached image on its own.");

            prefs.KeepsSitesAwake = prefs.RingsKeptAwakeTabs = true;
            prefs.AwakeSites = [];
            prefs.KeepAwake(tab, true);
            await Refresh(Look.Dark);
            if (!SystemParameters.HighContrast)
            {
                var ring = await Poll(() => Tile(tab.Label)?.BorderBrush is ImageBrush { Opacity: .55 } brush ? brush : null,
                    token, "A kept-awake inactive pin wears its replacement favicon's ring.");
                Check(ReferenceEquals(ring.ImageSource, await IconRaster.Border(black)),
                    "The kept-awake ring uses the field for the new icon.");
            }
            prefs.RingsKeptAwakeTabs = false;
            window.Select(tab, false);
            await Idle(window, token);
            if (!SystemParameters.HighContrast) await CheckOutline(tab.Label, black);

            tab.SetPin(true, row: true);
            prefs.ListPins = true;
            await Refresh(Look.Dark);
            Check(Mark(tab.Label, black) != null && Plate(tab.Label, black) == null &&
                Tile(tab.Label)?.TryFindResource("PinColourHover") == null, "A listed row uses the row mark and ground.");
            prefs.ListedPinTiles = true;
            await Refresh(Look.Dark);
            if (!SystemParameters.HighContrast) await CheckOutline(tab.Label, black);
            Check(Plate(tab.Label, black) != null, "A listed pin displayed as a tile uses the square treatment.");
            prefs.ListPins = prefs.ListedPinTiles = false;

            foreach (var (layout, sidebar) in new[]
            {
                (TabLayout.AcrossTop, SidebarState.Full), (TabLayout.Sidebar, SidebarState.Icons)
            })
            {
                prefs.Layout = layout;
                prefs.Sidebar = sidebar;
                await Refresh(Look.Dark);
                Check(Plate(tab.Label, black) != null && Tile(tab.Label)?.TryFindResource("PinColourHover") == null &&
                    Tile(tab.Label)?.BorderBrush is not ImageBrush,
                    "Icon-only and top-strip pins retain their contrast plates and usual active fill.");
            }

            prefs.FoldToIcons = true;
            foreach (var pill in new[] { false, true })
            {
                prefs.OpenedIconPills = pill;
                await Refresh(Look.Dark);
                window.ShowEdgeColumn(true);
                await Idle(window, token);
                Check(window.IsFloatingColumn && Plate(tab.Label, black) != null &&
                    Tile(tab.Label)?.TryFindResource("PinColourHover") == null && Tile(tab.Label)?.BorderBrush is not ImageBrush,
                    "Opening the icon column keeps the pin's plate without applying the full column's colour field.");
                window.ShowEdgeColumn(false);
            }
            prefs.Sidebar = SidebarState.Full;
            await Refresh(Look.Dark);
            window.OpenSharedPin(shared);
            await Idle(window, token);
            if (!SystemParameters.HighContrast) await CheckOutline(shared.Title, black);
            Check(Plate(shared.Title, black) != null, "The active shared square uses the same cached image for its plate and rim.");

            window.Select(tab, false);
            tab.PinLetter = "Q";
            await Refresh(Look.Dark);
            Check(Tile(tab.Label) is { } letter && VisualChildren(letter).OfType<TextBlock>().Any(label => label.Text == "Q") &&
                Mark(tab.Label, black) == null && (SystemParameters.HighContrast ? letter.BorderBrush == SystemColors.HighlightBrush :
                    letter.BorderBrush is SolidColorBrush { Opacity: .35 }),
                "An active letter pin has a neutral outline and no favicon plate.");
        }
        finally
        {
            window.Library.SharedPins.Remove(shared);
            (prefs.Look, prefs.Sidebar, prefs.Layout, prefs.ListPins, prefs.ListedPinTiles,
                prefs.RingsKeptAwakeTabs, prefs.KeepsSitesAwake, prefs.AwakeSites, prefs.FoldToIcons, prefs.OpenedIconPills) = saved;
        }

        async Task Refresh(Look look)
        {
            prefs.Look = look;
            window.RefreshPreferences();
            await Idle(window, token);
        }

        Button? Tile(string title) => VisualChildren(window).OfType<Button>().FirstOrDefault(button =>
            button.IsVisible && AutomationProperties.GetName(button) == title);
        Image? Mark(string title, BitmapSource icon) => Tile(title) is { } tile ? VisualChildren(tile).OfType<Image>()
            .FirstOrDefault(image => ReferenceEquals(image.Source, icon) && image.Clip is RectangleGeometry) : null;
        Border? Plate(string title, BitmapSource icon) => Mark(title, icon)?.Parent is Grid grid &&
            grid.Children[0] is Border plate ? plate : null;

        async Task<BitmapSource> ReplaceIcon(string colour, IconBackdrop.Plate plate, bool dark)
        {
            var previous = page.Favicon;
            var value = await page.Execute($$"""
                (() => {
                    const canvas = document.createElement('canvas');
                    canvas.width = canvas.height = 32;
                    const paint = canvas.getContext('2d');
                    paint.fillStyle = '{{colour}}';
                    paint.fillRect(6, 6, 20, 20);
                    const link = document.querySelector('link[rel=icon]') || document.createElement('link');
                    link.rel = 'icon';
                    link.href = canvas.toDataURL();
                    document.head.append(link);
                    return link.href;
                })()
                """);
            var uri = value == null ? null : System.Text.Json.JsonSerializer.Deserialize<string>(value);
            Check(uri?.StartsWith("data:image/png", StringComparison.Ordinal) == true, "The page installed a PNG favicon.");
            var icon = await Poll(() => page.Core?.FaviconUri is { } reported && Uri.UnescapeDataString(reported) == uri &&
                page.Favicon is BitmapSource image &&
                !ReferenceEquals(image, previous) ? image : null, token, $"WebView2 decoded the {colour} replacement favicon.");
            Check(icon is { IsDownloading: false, PixelWidth: > 1, PixelHeight: > 1 } && IconRaster.Plate(icon, dark) == plate,
                $"The {colour} favicon has its real pixels and contrast plate as soon as it is published.");
            return icon;
        }

        async Task CheckOutline(string title, BitmapSource icon)
        {
            // Rasterizing can yield while an icon event rebuilds the column.
            // Look up the live tile after the await so its window resources still resolve.
            var expected = await IconRaster.Border(icon);
            var tile = await Poll(() => Tile(title) is { BorderBrush: ImageBrush { Opacity: .65 } brush } target &&
                ReferenceEquals(brush.ImageSource, expected) ? target : null,
                token, "The active pin uses its visible favicon's colour field.");
            var field = (ImageBrush)tile.BorderBrush;
            var edge = (Border)tile.Template.FindName("Edge", tile);
            var hover = tile.Template.Triggers.OfType<Trigger>().Single(trigger => trigger.Property == UIElement.IsMouseOverProperty);
            Check(ReferenceEquals(field.ImageSource, expected) &&
                ReferenceEquals(tile.Background, tile.FindResource("Ground")),
                "The active square uses the same image as its rim and the window ground at rest.");
            Check(Math.Abs(edge.BorderThickness.Left - Math.Min(tile.ActualHeight, tile.ActualWidth) * 1.5 / 34) < .001 &&
                edge.CornerRadius.Equals(tile.Tag), "The rim follows the configured radius and scale.");
            var highlight = (Border)tile.Template.FindName("HoverFill", tile);
            Check(hover.Setters.OfType<Setter>().Any(setter => setter.TargetName == "HoverFill") &&
                ReferenceEquals(highlight.Background, tile.FindResource("PinColourHover")),
                "The active square animates its own colour field over the resting ground.");
            Check(tile.TryFindResource("PinColourHover") is DrawingBrush { Drawing: DrawingGroup drawing } &&
                drawing.Children[0] is GeometryDrawing ground && ReferenceEquals(ground.Brush, tile.Background) &&
                drawing.Children[1] is DrawingGroup { ClipGeometry: RectangleGeometry clip } inside &&
                Math.Abs(clip.Rect.Left * tile.ActualWidth - edge.BorderThickness.Left) < .001 &&
                inside.Children[0] is GeometryDrawing { Brush: ImageBrush wash } &&
                ReferenceEquals(wash.ImageSource, field.ImageSource) && Math.Abs(wash.Opacity - .65 * .15) < .001,
                "The hover tint reveals fifteen percent of the same colour field over the ground.");
        }
    }

    private static async Task CheckIconRaster()
    {
        static BitmapSource Icon(byte channel)
        {
            var pixels = new byte[32 * 32 * 4];
            for (var y = 6; y < 26; y++)
            for (var x = 6; x < 26; x++)
            {
                var i = (y * 32 + x) * 4;
                pixels[i] = pixels[i + 1] = pixels[i + 2] = channel;
                pixels[i + 3] = 255;
            }
            return BitmapSource.Create(32, 32, 96, 96, PixelFormats.Pbgra32, null, pixels, 128);
        }

        var white = Icon(255);
        var measured = IconRaster.Measured;
        var made = IconRaster.BordersMade;
        Check(IconRaster.Plate(white, false) == IconBackdrop.Plate.Dark && IconRaster.Plate(white, true) == null &&
            IconRaster.Measured == measured + 1 && IconRaster.BordersMade == made,
            "The same image is measured once and asking for a plate does not make a border.");
        var first = IconRaster.Border(white);
        var second = IconRaster.Border(white);
        var field = await first;
        Check(field is { PixelWidth: 128, PixelHeight: 128 } && ReferenceEquals(field, await second) &&
            ReferenceEquals(field, await IconRaster.Border(white)) && IconRaster.BordersMade == made + 1,
            "Concurrent and later border requests share one picture.");
        var badge = new Border { Child = new Image { Width = 16, Height = 16, Source = white } };
        IconRaster.AddPlate(badge, false);
        Check(badge.Child is Grid g && g.Children[0] is Border { Background: SolidColorBrush { Color: var plate } } &&
            plate.R == 0 && plate.A == 184, "A white icon has a dark plate on the light square.");
        var black = new Border { Child = new Image { Width = 16, Height = 16, Source = Icon(0) } };
        IconRaster.AddPlate(black, true);
        Check(black.Child is Grid dark && dark.Children[0] is Border { Background: SolidColorBrush { Color: var light } } &&
            light.R == 255 && light.A == 235, "A black icon has a light plate in a dark window.");
    }
}
