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
        if (selected || !Prefs.RingsKeptAwakeTabs || !Prefs.KeepsAwake(tab) || tab.PutDown ||
            !web.TryGetValue(tab.Id, out var page) || page.Core is not { IsSuspended: false }) return;
        var bitmap = Prefs.SiteIcons && tab.PinLetter == null ? page.Favicon as BitmapSource : null;
        var grey = ((Brush)FindResource("Ink")).Clone();
        grey.Opacity = SystemParameters.HighContrast ? 1 : .2;
        Border? ring = null;
        if (square) button.BorderBrush = grey;
        else
        {
            // Keep the 2-point outset out of measure so the label stays aligned.
            var content = icon.Child;
            icon.Child = null;
            ring = new Border
            {
                BorderBrush = grey, BorderThickness = new Thickness(1.25), Margin = new Thickness(-2),
                CornerRadius = new CornerRadius((icon.Width + 4) * .26), IsHitTestVisible = false
            };
            System.Windows.Automation.AutomationProperties.SetAutomationId(ring, "KeptAwakeMark");
            icon.Child = new Grid { Children = { content, ring } };
        }
        if (bitmap == null || SystemParameters.HighContrast) return;
        button.Loaded += async (_, _) =>
        {
            if (await IconRaster.Border(bitmap) is not { } colours || !button.IsLoaded) return;
            var brush = new ImageBrush(colours) { Stretch = Stretch.Fill };
            if (ring == null) button.BorderBrush = brush;
            else ring.BorderBrush = brush;
        };
    }
}
