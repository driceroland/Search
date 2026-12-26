using System.Windows.Automation;
using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseIconBackdrop(BrowserWindow window, Tab tab, CancellationToken token)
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

        window.Prefs.PinColours = true;
        tab.SetPin(true);
        tab.PinLetter = "Q";
        tab.Name = "Toolbar specimen";
        window.RefreshPreferences();
        await Idle(window, token);
        var pin = VisualChildren(window).OfType<Button>().First(button =>
            AutomationProperties.GetName(button) == "Toolbar specimen");
        Check(pin.BorderBrush != null && pin.Opacity == 1, "The active letter pin has a neutral outline.");
    }
}
