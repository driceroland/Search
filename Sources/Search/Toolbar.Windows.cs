using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    internal int? PageColor { get; private set; }
    internal event Action? PageTintChanged;
    private bool sampledHeader;
    private int headerRevision;

    private void ObservePageTint(CoreWebView2 core)
    {
        if (IsPeek) return;
        core.SourceChanged += (_, args) =>
        {
            if (!args.IsNewDocument) return;
            ++headerRevision;
            sampledHeader = false;
            SetPageColor(null);
        };
        core.NavigationCompleted += (_, args) =>
        {
            if (disposed || !args.IsSuccess || currentNavigationId != args.NavigationId) return;
            // Allow time for WebView2's first frame and a site's theme to land.
            RefreshPageTint(300);
        };
        control.IsVisibleChanged += (_, _) => { if (control.IsVisible) RefreshPageTint(); };
        control.SizeChanged += (_, _) => RefreshPageTint(160);
    }

    private void SetPageColor(int? rgb)
    {
        if (PageColor == rgb) return;
        PageColor = rgb;
        PageTintChanged?.Invoke();
    }

    private bool CanSampleHeader => !disposed && visible && !IsPeek && control.IsVisible && control.ActualWidth > 8 &&
        PageTintChanged != null && app.Prefs.Toolbar && app.Prefs.TintsAddress && !SystemParameters.HighContrast &&
        Source is { Scheme: "https" or "http" };

    internal void RefreshPageTint(int delay = 0)
    {
        if (delay == 0 && sampledHeader || !CanSampleHeader) return;
        var serial = ++headerRevision;
        var navigation = currentNavigationId;
        _ = SamplePageHeader();

        async Task SamplePageHeader()
        {
            bool Current() => serial == headerRevision && navigation == currentNavigationId && CanSampleHeader && !Loading;
            try
            {
                await Task.Delay(delay == 0 ? 50 : delay);
                if (!Current() || Core is not { } core) return;
                using var metrics = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getLayoutMetrics", "{}"));
                if (!Current()) return;
                var viewport = metrics.RootElement.GetProperty("cssVisualViewport");
                var zoom = CaptureZoom;
                var width = viewport.GetProperty("clientWidth").GetDouble() * zoom;
                if (width <= 8) return;
                // Read the two visible pixels beside the toolbar. No page script,
                // full-document capture, saved screenshot or cross-tab cache.
                var request = JsonSerializer.Serialize(new
                {
                    format = "png", fromSurface = true, captureBeyondViewport = false,
                    clip = new
                    {
                        x = viewport.GetProperty("pageX").GetDouble() * zoom,
                        y = viewport.GetProperty("pageY").GetDouble() * zoom,
                        width, height = 2, scale = 1
                    }
                });
                using var result = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.captureScreenshot", request));
                if (!Current() || zoom != CaptureZoom) return;
                using var stream = new MemoryStream(result.RootElement.GetProperty("data").GetBytesFromBase64(), false);
                var strip = BitmapFrame.Create(stream, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
                var pixels = IconRaster.Pixels(strip, 96, 2);
                sampledHeader = true;
                SetPageColor(PageTint.CommonColor(pixels));
            }
            catch (Exception error) when (error is COMException or InvalidOperationException or ArgumentException or
                JsonException or KeyNotFoundException or FormatException or IOException or NotSupportedException or OperationCanceledException)
            {
                // A renderer or its document can disappear while the frame is in flight.
                if (serial == headerRevision && !disposed) sampledHeader = false;
            }
        }
    }
}

internal sealed partial class BrowserWindow
{
    private bool ExtensionsInToolbar => !little && Prefs.Toolbar && !PaneToolbarsShown;

    private Border MakePageToolbar()
    {
        var card = Prefs.DrawPageCard(top, barHidden, fullScreen);
        var row = new DockPanel { Margin = new Thickness(10, 0, 10, 0), VerticalAlignment = VerticalAlignment.Center };
        void Add(FrameworkElement child, Dock side)
        {
            DockPanel.SetDock(child, side);
            row.Children.Add(child);
        }
        if (Toolbar.KeepsFoldDoor(Prefs, barHidden))
            Add(Design.Button(Design.Icon("\uE8A0"), "Fold or show tabs (Ctrl+S)", Fold),
                Prefs.SidebarOnRight ? Dock.Right : Dock.Left);
        var navigation = MakeNav(false);
        if (navigation.Children.Count > 0) Add(navigation, Dock.Left);
        if (ExtensionButtonsVisible && !Prefs.HideExtensionsButton) Add(ExtensionButton(), Dock.Right);
        foreach (var button in PinnedExtensions()) Add(button, Dock.Right);
        var addressLine = MakeRestingAddress();
        addressLine.Margin = new Thickness(8, 0, 8, 0);
        if (!Prefs.ShowFullAddress) addressLine.HorizontalContentAlignment = HorizontalAlignment.Center;
        row.Children.Add(addressLine);
        var strip = new Border
        {
            Child = row, BorderThickness = new Thickness(0, 0, 0, 1),
            Height = Toolbar.RowHeight(Prefs, fullScreen, barHidden, card),
            CornerRadius = card ? new CornerRadius(Design.CardRadius, Design.CardRadius, 0, 0) : new CornerRadius()
        };
        AutomationProperties.SetAutomationId(strip, "PageToolbar");
        Design.Use(strip, Border.BackgroundProperty, "Ground");
        Design.Use(strip, Border.BorderBrushProperty, "Hairline");
        if (Active is { } tab) AttachPageTint(strip, tab);
        return strip;
    }

    private void AttachPageTint(Border strip, Tab tab)
    {
        if (!Prefs.TintsAddress || SystemParameters.HighContrast) return;
        TabPage? source = null;
        void Paint()
        {
            if (source?.PageColor is not { } rgb)
            {
                foreach (var key in new[] { "Ink", "Muted", "Tile", "Hover" }) strip.Resources.Remove(key);
                Design.Use(strip, Border.BackgroundProperty, "Ground");
                Design.Use(strip, Border.BorderBrushProperty, "Hairline");
                return;
            }
            var color = Color.FromRgb((byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);
            var dark = PageTint.Dark(color.R / 255d, color.G / 255d, color.B / 255d);
            var ink = dark ? Colors.White : Colors.Black;
            SolidColorBrush Ink(byte alpha) => new(Color.FromArgb(alpha, ink.R, ink.G, ink.B));
            strip.Background = new SolidColorBrush(color);
            strip.BorderBrush = Ink(dark ? (byte)51 : (byte)36);
            strip.Resources["Ink"] = strip.Resources["Muted"] = Ink(255);
            strip.Resources["Tile"] = Ink(dark ? (byte)24 : (byte)13);
            strip.Resources["Hover"] = Ink(dark ? (byte)40 : (byte)27);
        }
        strip.Loaded += (_, _) =>
        {
            if (!web.TryGetValue(tab.Id, out source)) return;
            source.PageTintChanged += Paint;
            Paint();
            source.RefreshPageTint();
        };
        strip.Unloaded += (_, _) =>
        {
            if (source != null) source.PageTintChanged -= Paint;
            source = null;
        };
    }
}
