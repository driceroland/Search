using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Shell;

namespace Search.Windows;

internal sealed class WindowCorners
{
    private const int NcDestroy = 0x0082;
    private const int NcCalcSize = 0x0083;
    private const int DwmCompositionChanged = 0x031E;
    private const int NcRenderingPolicy = 2;
    private const int CornerPreference = 33;
    private const int BorderColor = 34;
    private readonly Window window;
    private readonly SubclassProc frameMessage;
    private bool fullScreen;
    internal bool Square { get; private set; }

    internal WindowCorners(Window window, double resize)
    {
        this.window = window;
        frameMessage = FrameMessage;
        window.SourceInitialized += (_, _) =>
        {
            if (PresentationSource.FromVisual(window) is HwndSource source)
            {
                SetWindowSubclass(source.Handle, frameMessage, 0, 0);
                ApplyFrame();
            }
        };
        window.StateChanged += (_, _) => ApplyFrame();

        // A nonzero glass margin keeps WindowChrome from creating a GDI region,
        // which would prevent DWM from rounding the frame and drawing its shadow.
        WindowChrome.SetWindowChrome(window, new WindowChrome
        {
            CaptionHeight = 0,
            ResizeBorderThickness = new Thickness(resize),
            GlassFrameThickness = new Thickness(1),
            UseAeroCaptionButtons = false,
            CornerRadius = new CornerRadius(0)
        });
    }

    internal void Update(bool square, bool fullScreen)
    {
        if (Square == square && this.fullScreen == fullScreen) return;
        Square = square;
        this.fullScreen = fullScreen;
        ApplyFrame();
    }

    private void ApplyFrame()
    {
        if (PresentationSource.FromVisual(window) is not HwndSource source) return;
        if (fullScreen)
        {
            DisableFrame(source.Handle);
            return;
        }
        SetAttribute(source.Handle, NcRenderingPolicy, 2); // DWMNCRP_ENABLED
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000)) return;

        var normal = window.WindowState == WindowState.Normal;
        SetAttribute(source.Handle, CornerPreference, normal && !Square ? 2 : 1); // DWMWCP_ROUND / DONOTROUND
        SetAttribute(source.Handle, BorderColor, normal ? -1 : -2); // DWMWA_COLOR_DEFAULT / NONE
    }

    private nint FrameMessage(nint hwnd, uint message, nint wParam, nint lParam, nuint id, nuint data)
    {
        if (message == NcDestroy) RemoveWindowSubclass(hwnd, frameMessage, id);
        if (message == DwmCompositionChanged) ApplyFrame();
        if (message != NcCalcSize || fullScreen || !IsZoomed(hwnd))
            return DefSubclassProc(hwnd, message, wParam, lParam);

        // A maximized resize frame extends beyond the work area. Inset the
        // client before WindowChrome consumes WM_NCCALCSIZE, so the WPF and
        // WebView2 layouts see the same visible area on this monitor.
        var client = Marshal.PtrToStructure<NativeRect>(lParam);
        var monitor = MonitorFromRect(ref client, 2); // MONITOR_DEFAULTTONEAREST
        var info = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        if (!GetMonitorInfo(monitor, ref info)) return DefSubclassProc(hwnd, message, wParam, lParam);

        client.Left = Math.Max(client.Left, info.Work.Left);
        client.Top = Math.Max(client.Top, info.Work.Top);
        client.Right = Math.Min(client.Right, info.Work.Right);
        client.Bottom = Math.Min(client.Bottom, info.Work.Bottom);
        if (client.Right <= client.Left || client.Bottom <= client.Top)
            return DefSubclassProc(hwnd, message, wParam, lParam);
        Marshal.StructureToPtr(client, lParam, false);
        return 0;
    }

    internal static void DisableFrame(nint hwnd)
    {
        SetAttribute(hwnd, NcRenderingPolicy, 1); // DWMNCRP_DISABLED
        if (OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000))
        {
            SetAttribute(hwnd, CornerPreference, 1);
            SetAttribute(hwnd, BorderColor, -2);
        }
    }

    private static void SetAttribute(nint hwnd, int attribute, int value) =>
        _ = DwmSetWindowAttribute(hwnd, attribute, ref value, sizeof(int));

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeRect
    {
        public int Left, Top, Right, Bottom;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MonitorInfo
    {
        public int Size;
        public NativeRect Monitor, Work;
        public uint Flags;
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(nint hwnd, int attribute, ref int value, int size);

    private delegate nint SubclassProc(nint hwnd, uint message, nint wParam, nint lParam, nuint id, nuint data);

    [DllImport("comctl32.dll")]
    private static extern bool SetWindowSubclass(nint hwnd, SubclassProc callback, nuint id, nuint data);

    [DllImport("comctl32.dll")]
    private static extern bool RemoveWindowSubclass(nint hwnd, SubclassProc callback, nuint id);

    [DllImport("comctl32.dll")]
    private static extern nint DefSubclassProc(nint hwnd, uint message, nint wParam, nint lParam);

    [DllImport("user32.dll")]
    private static extern bool IsZoomed(nint hwnd);

    [DllImport("user32.dll")]
    private static extern nint MonitorFromRect(ref NativeRect bounds, uint flags);

    [DllImport("user32.dll", EntryPoint = "GetMonitorInfoW")]
    private static extern bool GetMonitorInfo(nint monitor, ref MonitorInfo info);
}
