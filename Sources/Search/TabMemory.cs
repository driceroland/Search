using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    // One renderer can host more than one tab. Read the main frame's process,
    // never the browser process shared by the entire profile.
    internal async Task<string?> TabMemory(Tab tab)
    {
        if (!web.TryGetValue(tab.Id, out var page) || page.Core is not { IsSuspended: false } core) return null;
        try
        {
            var id = core.FrameId;
            if (id == 0) return null;
            var processes = await app.Runtime.GetProcessExtendedInfosAsync();
            var process = processes.FirstOrDefault(entry => entry.ProcessInfo.Kind == CoreWebView2ProcessKind.Renderer &&
                entry.AssociatedFrameInfos.Any(frame => frame.FrameId == id));
            if (process == null || page.Core != core || core.IsSuspended || core.FrameId != id) return null;
            using var renderer = Process.GetProcessById(process.ProcessInfo.ProcessId);
            var megabytes = renderer.WorkingSet64 / (1024d * 1024);
            return megabytes switch { <= 0 => null, >= 1024 => $"{megabytes / 1024:0.#} GB", _ => $"{megabytes:N0} MB" };
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or NotImplementedException or
            System.ComponentModel.Win32Exception or ArgumentException or NotSupportedException) { return null; }
    }

    private void WatchTabMemory(FrameworkElement row, TextBlock label, Tab tab)
    {
        if (!Prefs.ShowsTabMemory) return;
        var normal = label.Text;
        var generation = 0;
        row.MouseEnter += async (_, _) =>
        {
            var request = ++generation;
            await Task.Delay(1000);
            if (request != generation || !row.IsLoaded || !row.IsMouseOver || !Prefs.ShowsTabMemory || closed) return;
            if (await TabMemory(tab) is { } memory && request == generation && row.IsLoaded && row.IsMouseOver)
                label.Text = memory;
        };
        row.MouseLeave += (_, _) => { generation++; label.Text = normal; };
        row.Unloaded += (_, _) => { generation++; label.Text = normal; };
    }

    private void MarkKeptAwake(Button button, Tab tab, bool selected)
    {
        if (selected || !Prefs.RingsKeptAwakeTabs || !Prefs.KeepsAwake(tab) || tab.PutDown ||
            !web.TryGetValue(tab.Id, out var page) || page.Core is not { IsSuspended: false }) return;
        Design.Use(button, Control.BorderBrushProperty, "Muted");
        if (tab.PinLetter != null || page.Favicon is not BitmapSource image) return;
        try
        {
            // A small thumbnail keeps this bounded even for a site's full-sized icon.
            var scale = Math.Min(1, 16d / Math.Max(image.PixelWidth, image.PixelHeight));
            var icon = new FormatConvertedBitmap(new TransformedBitmap(image, new ScaleTransform(scale, scale)),
                PixelFormats.Bgra32, null, 0);
            var pixels = new byte[icon.PixelWidth * icon.PixelHeight * 4];
            icon.CopyPixels(pixels, icon.PixelWidth * 4, 0);
            var colors = new Dictionary<int, int>();
            for (var i = 0; i < pixels.Length; i += 4)
            {
                if (pixels[i + 3] < 128) continue;
                var key = ((pixels[i + 2] & 240) << 16) | ((pixels[i + 1] & 240) << 8) | (pixels[i] & 240);
                colors[key] = colors.GetValueOrDefault(key) + 1;
            }
            if (colors.Count > 0)
            {
                var shade = colors.MaxBy(pair => pair.Value).Key;
                button.BorderBrush = new SolidColorBrush(Color.FromArgb(200, (byte)(shade >> 16), (byte)(shade >> 8), (byte)shade));
            }
        }
        catch (Exception error) when (error is InvalidOperationException or NotSupportedException or ArgumentException) { }
    }
}
