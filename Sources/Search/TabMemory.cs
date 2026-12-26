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

    private void MarkKeptAwake(Button button, Border icon, Tab tab, bool selected, bool square)
    {
        if (top || tab.Waiting || tab.PutDown || !Prefs.RingsKeptAwakeTabs || !Prefs.KeepsAwake(tab) ||
            web.GetValueOrDefault(tab.Id)?.Core is not { IsSuspended: false }) return;
        if (square ? selected || OpeningIcons && Prefs.OpenedIconPills : tab == Active || icons || OpeningIcons) return;

        var image = icon.Child switch
        {
            Image mark => mark,
            Grid plate => plate.Children.OfType<Image>().FirstOrDefault(),
            _ => null
        };
        var grey = ((Brush)FindResource("Ink")).Clone();
        grey.Opacity = SystemParameters.HighContrast ? 1 : .2;
        if (square)
        {
            void SizeEdge()
            {
                if (button.Template.FindName("Edge", button) is Border edge)
                    edge.BorderThickness = new Thickness(Math.Min(button.ActualWidth, button.ActualHeight) * 1.25 / 34);
            }
            button.Loaded += (_, _) => SizeEdge();
            button.SizeChanged += (_, _) => SizeEdge();
            PaintKeptAwakeRing(button, image, grey, brush => button.BorderBrush = brush);
            return;
        }

        // The unread or speaker canvas also keeps the ring out of layout.
        if (icon.Parent is not Canvas overlay) return;
        var ring = new Border
        {
            Width = icon.Width + 4, Height = icon.Height + 4,
            BorderThickness = new Thickness(1.25),
            CornerRadius = new CornerRadius((icon.Width + 4) * .26), IsHitTestVisible = false
        };
        Canvas.SetLeft(ring, -2);
        Canvas.SetTop(ring, -2);
        overlay.Children.Insert(1, ring);
        System.Windows.Automation.AutomationProperties.SetAutomationId(ring, "KeptAwakeMark");
        if (PinIconHome.Wandered(tab))
        {
            icon.MouseEnter += (_, _) => ring.Opacity = 0;
            icon.MouseLeave += (_, _) => ring.Opacity = 1;
        }
        PaintKeptAwakeRing(ring, image, grey, brush => ring.BorderBrush = brush);
    }

    private static void PaintKeptAwakeRing(FrameworkElement element, Image? image, Brush grey, Action<Brush> paint)
    {
        if (image?.Source is not BitmapSource bitmap || SystemParameters.HighContrast)
        {
            paint(grey);
            return;
        }
        element.Loaded += async (_, _) =>
        {
            var colours = await IconRaster.Border(bitmap);
            if (element.IsLoaded)
                paint(colours == null ? grey : new ImageBrush(colours) { Stretch = Stretch.Fill, Opacity = .55 });
        };
    }
}
