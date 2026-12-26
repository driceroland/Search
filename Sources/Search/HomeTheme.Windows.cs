using System.Windows.Media.Imaging;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private (string Path, DateTime Written, BitmapImage Image)? homePicture;

    private BitmapImage? HomePicture()
    {
        if (string.IsNullOrEmpty(Prefs.HomeImage)) return null;
        try
        {
            var path = Prefs.HomeImage;
            var changed = File.GetLastWriteTimeUtc(path);
            if (homePicture is { } cached && cached.Path == path && cached.Written == changed) return cached.Image;
            if (Design.ImageFile(path) is not { } image) return null;
            homePicture = (path, changed, image);
            return image;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException
            or FormatException or NotSupportedException) { return null; }
    }

    internal HomeTheme CurrentTheme => HomeBackground.Effective(Prefs,
        Prefs.HomeTheme is null or HomeTheme.Image && HomePicture() != null);

    internal static Color HomeColour(string hex, bool dark)
    {
        var channels = HomeBackground.Channels(hex, dark);
        return Color.FromRgb(channels.Red, channels.Green, channels.Blue);
    }

    internal Brush? HomeWall()
    {
        if (SystemParameters.HighContrast) return null;
        var theme = CurrentTheme;
        if (theme == HomeTheme.Off) return null;
        var t = Prefs.HomeTuning;
        var dark = Design.IsDark(Prefs.Look);
        Brush? wall = theme switch
        {
            HomeTheme.Image => new ImageBrush(HomePicture()) { Stretch = Stretch.UniformToFill },
            _ when Prefs.HomeTheme == null => Paint(Prefs.HomeColor),
            HomeTheme.Solid => new SolidColorBrush(HomeColour(t.Solid, dark)),
            HomeTheme.Gradient => new LinearGradientBrush(HomeColour(t.GradientA, dark), HomeColour(t.GradientB, dark), t.Angle),
            _ => null
        };
        if (wall == null) return null;
        wall.Opacity = t.Intensity;
        wall.Freeze();
        return wall;
    }

    private bool HomeCoversChrome(bool painted) => HomeBackground.BehindChrome(Prefs, painted,
        Active == null || Active.Url == Address.Blank && !web.ContainsKey(Active.Id), browser.Space.Panes.Count > 1);

    private Brush HomeFieldBrush(double clarity)
    {
        var backing = ((Brush)FindResource("Ground")).Clone();
        backing.Opacity = 1 - .7 * clarity;
        return backing;
    }

    private void PaintHomeChrome()
    {
        if (!HomeCoversChrome(true) || HomeWall() is not { } wall) return;
        Design.Use(chrome, Panel.BackgroundProperty, "Ground");
        var background = new Border { Background = wall, IsHitTestVisible = false };
        Grid.SetRowSpan(background, 2);
        Panel.SetZIndex(background, -10);
        chrome.Children.Insert(0, background);
        stageCard.Background = Brushes.Transparent;
        var tint = ((Brush)FindResource("Ground")).Clone();
        tint.Opacity = HomeBackground.ChromeTint;
        sidebar.Background = tint;
        foreach (var strip in chrome.Children.OfType<DockPanel>()) strip.Background = tint;
        foreach (var bar in cardBody.Children.OfType<Panel>().Where(panel => DockPanel.GetDock(panel) == Dock.Top))
            bar.Background = tint;
    }

    // The resting field and the live address editor use the same pane-local
    // geometry, including the sidebar offset and the high field preference.
    private void TuneHomeCard(Border card, double left, double right)
    {
        if (address == null || Active == null) return;
        var spaceHome = UsesSpaceHome(Active);
        if ((!spaceHome && HomeWall() == null) ||
            paneBorders.FirstOrDefault(pane => Equals(pane.Tag, Active.Id))?.Child is not FrameworkElement pane ||
            !pane.IsLoaded) return;
        var high = Prefs.NewTabFieldHigh && browser.Space.Panes.Count == 1;
        var field = spaceHome ? SpaceHomeField(pane.ActualWidth, pane.ActualHeight, high) :
            HomeBackground.Field(pane.ActualWidth, pane.ActualHeight, Prefs.HomeTuning, high);
        var y = pane.TranslatePoint(new Point(), root).Y + field.Top;
        card.Width = field.Width;
        card.Margin = new Thickness(left, y, right, 0);
        card.MaxHeight = Math.Max(field.Height, ActualHeight - y - 10);
        card.CornerRadius = new CornerRadius(14 * field.Scale);
        address.FontSize = 17 * field.Scale;
        address.MinHeight = Math.Max(24, field.Height - 16);
        if (spaceHome)
        {
            Design.Use(card, Border.BackgroundProperty, "Ground");
            card.Effect = null;
        }
        else if (!high)
        {
            card.Background = HomeFieldBrush(Prefs.HomeTuning.FieldClarity);
            if (Prefs.HomeTuning.FieldClarity > 0) card.Effect = null;
        }
    }
}
