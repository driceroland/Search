using System.Windows.Interop;
using System.Windows.Shell;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private Button? maximizeButton;
    private const int NcHitTest = 0x0084;
    private const int NcMouseMove = 0x00A0;
    private const int NcMouseLeave = 0x02A2;
    private const int HitMaximize = 9;

    protected override void OnSourceInitialized(EventArgs args)
    {
        base.OnSourceInitialized(args);
        UpdateFoldCorners();
        if (PresentationSource.FromVisual(this) is HwndSource source)
        {
            source.AddHook(CaptionMessages);
            source.AddHook(SpaceMessages);
        }
    }

    private StackPanel MakeWindowControls(bool vertical)
    {
        if (fullScreen) return MakeFullScreenControls(vertical);
        var controls = new StackPanel
        {
            Orientation = vertical ? Orientation.Vertical : Orientation.Horizontal,
            HorizontalAlignment = vertical ? HorizontalAlignment.Center : HorizontalAlignment.Left
        };
        Control("\uE921", "Minimize", () => SystemCommands.MinimizeWindow(this));
        maximizeButton = Control(WindowState == WindowState.Maximized ? "\uE923" : "\uE922",
            WindowState == WindowState.Maximized ? "Restore" : "Maximize", ToggleMaximize);
        Control("\uE8BB", "Close", () => SystemCommands.CloseWindow(this), true);
        return controls;

        Button Control(string glyph, string name, Action action, bool close = false)
        {
            var button = Design.Button(Design.Icon(glyph, "Muted", 9.5), name, action, close: close);
            button.Width = 29;
            button.MinHeight = vertical ? 23 : 26;
            button.Padding = new Thickness(0);
            WindowChrome.SetIsHitTestVisibleInChrome(button, true);
            controls.Children.Add(button);
            return button;
        }
    }

    private void ToggleMaximize()
    {
        if (fullScreen) { ToggleFullScreen(); return; }
        if (WindowState == WindowState.Maximized) SystemCommands.RestoreWindow(this);
        else SystemCommands.MaximizeWindow(this);
    }

    private IntPtr CaptionMessages(IntPtr window, int message, IntPtr value, IntPtr coordinates, ref bool handled)
    {
        if (maximizeButton is not { IsLoaded: true, IsVisible: true } button || fullScreen ||
            !OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000))
            return IntPtr.Zero;
        if (message == NcHitTest)
        {
            var screen = coordinates.ToInt64();
            var point = button.PointFromScreen(new Point((short)(screen & 0xFFFF), (short)((screen >> 16) & 0xFFFF)));
            if (point.X >= 0 && point.Y >= 0 && point.X < button.ActualWidth && point.Y < button.ActualHeight)
            {
                handled = true;
                return new IntPtr(HitMaximize);
            }
        }
        else if (message == NcMouseMove && value.ToInt64() == HitMaximize)
            Design.Use(button, Control.BackgroundProperty, "Hover");
        else if (message is NcMouseMove or NcMouseLeave)
            button.Background = Brushes.Transparent;
        return IntPtr.Zero;
    }
}
