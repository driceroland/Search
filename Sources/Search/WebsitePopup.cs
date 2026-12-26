using System.Windows.Interop;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal bool WebsitePopup { get; private set; }
    internal bool Transient => WebsitePopup || LittlePreview;

    internal static Rect PopupFrame(double? width, double? height, Rect area)
    {
        static double Dimension(double? value, double minimum, double fallback, double limit) =>
            Math.Min(limit, Math.Max(minimum, value is double d && double.IsFinite(d) ? d : fallback));

        var w = Dimension(width, 200, 480, area.Width);
        var h = Dimension(height, 150, 600, area.Height);
        return new Rect(area.Left + (area.Width - w) / 2, area.Top + (area.Height - h) / 2, w, h);
    }

    private Rect OpenerWorkArea()
    {
        var handle = new WindowInteropHelper(this).Handle;
        var pixels = Forms.Screen.FromHandle(handle).WorkingArea;
        var scale = VisualTreeHelper.GetDpi(this);
        return new Rect(pixels.Left / scale.DpiScaleX, pixels.Top / scale.DpiScaleY,
            pixels.Width / scale.DpiScaleX, pixels.Height / scale.DpiScaleY);
    }

    internal TabPage OpenWebsitePopup(TabPage opener, Uri destination, string runtimeProfile, double? width, double? height)
    {
        var tab = new Tab { Private = opener.Tab.Private, Url = destination.AbsoluteUri };
        var space = new Workspace { Profile = opener.Profile, Tabs = [tab], ActiveId = tab.Id };
        var window = app.OpenWindow(new WindowSession
        {
            SpaceId = space.Id, Spaces = [space], PrivateWindow = tab.Private
        }, show: false);
        try
        {
            window.WebsitePopup = window.little = true;
            var bounds = PopupFrame(width, height, OpenerWorkArea());
            window.WindowStartupLocation = WindowStartupLocation.Manual;
            window.MinWidth = Math.Min(200, bounds.Width);
            window.MinHeight = Math.Min(150, bounds.Height);
            window.Left = bounds.X;
            window.Top = bounds.Y;
            window.Width = bounds.Width;
            window.Height = bounds.Height;
            var page = new TabPage(window, app, tab, opener.Profile, popup: true, inheritedProfile: runtimeProfile);
            window.web.Add(tab.Id, page);
            window.Show();
            return page;
        }
        catch
        {
            window.CloseRequested();
            throw;
        }
    }
}
