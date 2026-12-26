namespace Search.Windows;

internal sealed class CaptivePortalBar : CapsuleBorder
{
    private readonly CaptivePortal portal;
    internal Button OpenButton { get; }
    internal Button DismissButton { get; }

    internal CaptivePortalBar(CaptivePortal portal, Action<Uri> open)
    {
        this.portal = portal;
        HorizontalAlignment = HorizontalAlignment.Center;
        VerticalAlignment = VerticalAlignment.Bottom;
        Margin = new Thickness(12, 0, 12, 16);
        Padding = new Thickness(15, 8, 9, 8);
        if (!SystemParameters.HighContrast)
            Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 20, ShadowDepth = 6, Direction = 270, Opacity = .12 };
        BorderThickness = new Thickness(1);
        Design.Use(this, BackgroundProperty, "Ground");
        Design.Use(this, BorderBrushProperty, "Hairline");

        var glyph = Design.Icon("\uE701", size: 11);
        glyph.Margin = new Thickness(0, 0, 12, 0);
        var message = Design.Text("Wi-Fi sign-in required", size: 12.5);
        message.Margin = new Thickness(0, 0, 12, 0);
        OpenButton = Design.ActionPill("Open Login Page", "Open Login Page", () =>
        {
            if (portal.PortalUrl is { } login) open(login);
        }, filled: true);
        ((TextBlock)OpenButton.Content).FontSize = 12;
        OpenButton.Padding = new Thickness(11, 5, 11, 5);
        DismissButton = Design.Quick(Symbols.Draw("xmark", "Muted", 9.5), "Dismiss", portal.Dismiss, icon: true);
        DismissButton.Width = DismissButton.Height = 18;
        DismissButton.Margin = new Thickness(12, 0, 0, 0);
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        row.Children.Add(glyph);
        row.Children.Add(message);
        row.Children.Add(OpenButton);
        row.Children.Add(DismissButton);
        Child = row;
        portal.Changed += Refresh;
        Refresh();
    }

    internal void Detach() => portal.Changed -= Refresh;

    private void Refresh() => Visibility = portal.PortalUrl == null ? Visibility.Collapsed : Visibility.Visible;
}

internal sealed partial class BrowserWindow
{
    private CaptivePortalBar? captivePortalBar;

    private void InstallCaptivePortalBar()
    {
        captivePortalBar = new CaptivePortalBar(app.Portal.State, login => OpenTab(login.AbsoluteUri));
        stageSurface.Children.Add(captivePortalBar);
    }

    private void RemoveCaptivePortalBar() => captivePortalBar?.Detach();
}
