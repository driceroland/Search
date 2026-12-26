namespace Search.Windows;

internal sealed class CaptivePortalBar : Border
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
        Padding = new Thickness(14, 6, 8, 6);
        CornerRadius = new CornerRadius(18);
        BorderThickness = new Thickness(1);
        Design.Use(this, BackgroundProperty, "Ground");
        Design.Use(this, BorderBrushProperty, "Hairline");

        var glyph = Design.Icon("\uE701");
        glyph.Margin = new Thickness(0, 0, 8, 0);
        var message = Design.Text("Wi-Fi sign-in required");
        message.Margin = new Thickness(0, 0, 8, 0);
        OpenButton = Design.Button("Open Login Page", "Open Login Page", () =>
        {
            if (portal.PortalUrl is { } login) open(login);
        }, "Wash");
        DismissButton = Design.Button(Design.Icon("\uE711"), "Dismiss", portal.Dismiss);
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
