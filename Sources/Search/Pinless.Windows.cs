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

    private void DragTab(Button button, Tab tab)
    {
        // A cancelled drag and a release on the desktop both return None.
        // QueryContinueDrag distinguishes a physical release from Escape.
        var released = false;
        void Observe(object sender, QueryContinueDragEventArgs args) =>
            released = !args.EscapePressed && !args.KeyStates.HasFlag(DragDropKeyStates.LeftMouseButton) &&
                args.Action != DragAction.Cancel;
        button.QueryContinueDrag += Observe;
        try
        {
            var result = DragDrop.DoDragDrop(button, new DataObject(TabDragFormat, tab.Id.ToString()), DragDropEffects.Move);
            if (!released || result != DragDropEffects.None || closed || tab.IsPin || Transient || little ||
                !browser.Space.Tabs.Contains(tab)) return;
            var at = Forms.Cursor.Position;
            var point = PointFromScreen(new Point(at.X, at.Y));
            if (new Rect(RenderSize).Contains(point)) return;
            MoveToWindow(tab, at);
        }
        finally { button.QueryContinueDrag -= Observe; }
    }

    internal BrowserWindow? MoveToWindow(Tab tab, System.Drawing.Point? drop = null, bool show = true)
    {
        if (closed || !browser.Space.Tabs.Contains(tab) || !CanCloseDocument(tab)) return null;
        if (web.TryGetValue(tab.Id, out var current) && PageFillsScreen(current))
        {
            Status("Exit full screen before moving this page.");
            return null;
        }
        if (OpenTwinInNewWindow(tab, drop, show) is { } twinWindow) return twinWindow;
        var record = browser.NewWindowRecord(tab, !Transient && !little);
        if (tab.IsPin) record.Pinless = false;
        var window = app.OpenWindow(record, show: false);
        tab.GroupId = null;
        // Transfer the existing controller before CloseTab disposes the source row.
        // Both windows use the same dispatcher, environment and profile.
        if (web.Remove(tab.Id, out var page))
        {
            if (page.View.Parent is Border host) host.Child = null;
            page.TransferTo(window);
            window.web.Add(tab.Id, page);
        }
        if (privateSites.Remove(tab.Id, out var local)) window.privateSites.Add(tab.Id, local);
        CloseTab(tab, single: true, remember: false);
        if (show)
        {
            if (drop is { } location)
            {
                window.WindowStartupLocation = WindowStartupLocation.Manual;
                window.SourceInitialized += (_, _) => window.PlaceAtDrop(location);
            }
            window.Show();
            window.Activate();
        }
        app.Dirty();
        return window;
    }

    // Work in physical coordinates when moving across monitors with different scaling.
    private void PlaceAtDrop(System.Drawing.Point cursor)
    {
        var area = Forms.Screen.FromPoint(cursor).WorkingArea;
        var dpi = System.Windows.Media.VisualTreeHelper.GetDpi(this);
        var width = Math.Min(area.Width, (int)Math.Round(Width * dpi.DpiScaleX));
        var height = Math.Min(area.Height, (int)Math.Round(Height * dpi.DpiScaleY));
        var offset = Prefs.SidebarOnRight ? width - 95 : 95;
        var x = Math.Clamp(cursor.X - offset, area.Left, area.Right - width);
        var y = Math.Clamp(cursor.Y - 48, area.Top, area.Bottom - height);
        const uint noZOrder = 0x0004, noActivate = 0x0010;
        PlaceWindow(new WindowInteropHelper(this).Handle, 0, x, y, width, height, noZOrder | noActivate);
    }

    [DllImport("user32.dll", EntryPoint = "SetWindowPos")]
    private static extern bool PlaceWindow(nint hwnd, nint after, int x, int y, int width, int height, uint flags);
}
