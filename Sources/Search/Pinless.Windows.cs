using System.Runtime.InteropServices;
using System.Windows.Interop;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class TabPage
{
    internal void TransferTo(BrowserWindow window)
    {
        CancelPermission();
        ReleaseWebInspector();
        ReleaseDeveloperLite();
        owner.FinishStartup(View);
        owner = window;
        RefreshGlassCanvas();
    }
}

internal sealed partial class BrowserWindow
{
    private bool OffersPinless => !Transient && !little && browser.OffersPinless;

    internal void TogglePinless()
    {
        if (!OffersPinless) return;
        EndSwitcher();
        DismissOverlay();
        ReleaseFind();
        browser.TogglePinless();
        Draw();
        app.Dirty();
    }

    internal BrowserWindow? MoveToWindow(Tab tab, System.Drawing.Point? drop = null, bool show = true)
    {
        if (!CanTransferTab(tab)) return null;
        if (drop == null && OpenTwinInNewWindow(tab, drop, show) is { } twinWindow) return twinWindow;
        var record = browser.NewWindowRecord(tab, !Transient && !little);
        if (tab.IsPin) record.Pinless = false;
        var placeholder = new Tab { Private = record.PrivateWindow };
        record.Spaces[0].Tabs = [placeholder];
        record.Spaces[0].ActiveId = placeholder.Id;
        var window = app.OpenWindow(record, show: false);
        if (drop is { } location)
        {
            window.WindowStartupLocation = WindowStartupLocation.Manual;
            window.SourceInitialized += (_, _) => window.PlaceAtDrop(location);
        }
        if (!TransferTabPage(tab, window))
        {
            window.browser.Space.Tabs.Remove(placeholder);
            window.browser.Space.ActiveId = null;
            window.CloseRequested();
            return null;
        }
        DetachMovedTab(tab, leaveBlank: drop != null);
        window.browser.Space.Tabs.Remove(placeholder);
        window.AcceptMovedTab(tab, 0, group: null, fromDrag: drop != null);
        if (show)
        {
            window.Show();
            window.Activate();
        }
        return window;
    }

    // Work in physical coordinates when moving across monitors with different scaling.
    private void PlaceAtDrop(System.Drawing.Point cursor)
    {
        var screen = Forms.Screen.FromPoint(cursor);
        var area = screen.WorkingArea;
        var logical = LittleWorkArea(screen);
        var scaleX = area.Width / logical.Width;
        var scaleY = area.Height / logical.Height;
        var width = Math.Min(area.Width, (int)Math.Round(Width * scaleX));
        var height = Math.Min(area.Height, (int)Math.Round(Height * scaleY));
        var inset = (int)Math.Round(95 * scaleX);
        var offset = Prefs.SidebarOnRight ? width - inset : inset;
        var x = Math.Clamp(cursor.X - offset, area.Left, area.Right - width);
        var y = Math.Clamp(cursor.Y - (int)Math.Round(48 * scaleY), area.Top, area.Bottom - height);
        const uint noZOrder = 0x0004, noActivate = 0x0010;
        PlaceWindow(new WindowInteropHelper(this).Handle, 0, x, y, width, height, noZOrder | noActivate);
    }

    [DllImport("user32.dll", EntryPoint = "SetWindowPos")]
    private static extern bool PlaceWindow(nint hwnd, nint after, int x, int y, int width, int height, uint flags);
}
