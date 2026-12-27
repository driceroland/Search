using Microsoft.Web.WebView2.Wpf;
using Microsoft.Win32;
using System.Windows.Interop;
using System.Runtime.InteropServices;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal static class FrameRateWindows
{
    private const int CurrentSettings = -1;
    private const uint DisplayFrequency = 0x00400000;

    // FpsDivider is a registered WPF property in the pinned SDK, but the
    // wrapper is internal. If it disappears, retain native rendering and
    // disable the choice. Never replace requestAnimationFrame in page scripts.
    private static readonly DependencyProperty? DividerProperty =
        typeof(WebView2CompositionControl).GetField("FpsDividerProperty",
            System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Public |
            System.Reflection.BindingFlags.Static)?.GetValue(null) as DependencyProperty;
    private static readonly object DividerKey = new();
    internal static bool Supported => DividerProperty?.PropertyType == typeof(int);

    internal static void Install(App app)
    {
        if (!Supported) return;
        EventManager.RegisterClassHandler(typeof(WebView2CompositionControl), FrameworkElement.LoadedEvent,
            new RoutedEventHandler((sender, _) =>
            {
                if (sender is WebView2CompositionControl view && Window.GetWindow(view) is BrowserWindow)
                    view.SetResourceReference(DividerProperty!, DividerKey);
            }));
        void Changed(object? sender, EventArgs e) => app.Dispatcher.InvokeAsync(RefreshAll);
        SystemEvents.PowerModeChanged += Changed;
        SystemEvents.DisplaySettingsChanged += Changed;
        app.Exit += (_, _) =>
        {
            SystemEvents.PowerModeChanged -= Changed;
            SystemEvents.DisplaySettingsChanged -= Changed;
        };
    }

    internal static void Watch(BrowserWindow window)
    {
        if (!Supported) return;
        var handle = new WindowInteropHelper(window).Handle;
        var monitor = Forms.Screen.FromHandle(handle).DeviceName;
        Apply(window, Read(handle));
        window.LocationChanged += (_, _) =>
        {
            var next = Forms.Screen.FromHandle(handle).DeviceName;
            if (monitor == next) return;
            monitor = next;
            Apply(window, Read(handle));
        };
    }

    internal static void RefreshAll()
    {
        if (!Supported) return;
        foreach (var window in Application.Current.Windows.OfType<BrowserWindow>())
            Apply(window, Read(new WindowInteropHelper(window).Handle));
    }

    internal static void Apply(BrowserWindow window, PageFrameRateStatus status)
    {
        var divider = FrameRate.Divider(window.Prefs.FastPages, status);
        if (!Equals(window.Resources[DividerKey], divider)) window.Resources[DividerKey] = divider;
    }

    internal static int? Divider(WebView2CompositionControl view) =>
        Supported ? (int)view.GetValue(DividerProperty!) : null;

    internal static PageFrameRateStatus Read(nint window)
    {
        var displayHz = RefreshRate(window);
        if (!GetSystemPowerStatus(out var power))
            return new(displayHz, PagePowerSource.Unknown, null);

        var source = power.AcLineStatus switch
        {
            0 => PagePowerSource.Battery,
            1 => PagePowerSource.PluggedIn,
            _ => PagePowerSource.Unknown,
        };
        bool? powerSaving = power.SystemStatusFlag switch
        {
            0 => false,
            1 => true,
            _ => null,
        };
        return new(displayHz, source, powerSaving);
    }

    private static int? RefreshRate(nint window)
    {
        if (window == 0) return null;

        var mode = new DisplayMode { Size = (ushort)Marshal.SizeOf<DisplayMode>() };
        if (!EnumDisplaySettings(Forms.Screen.FromHandle(window).DeviceName, CurrentSettings, ref mode) ||
            (mode.Fields & DisplayFrequency) == 0 || mode.Frequency is < 2 or > int.MaxValue)
            return null;

        return (int)mode.Frequency;
    }

    [DllImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetSystemPowerStatus(out PowerStatus status);

    [DllImport("user32.dll", EntryPoint = "EnumDisplaySettingsW", ExactSpelling = true, CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool EnumDisplaySettings(string device, int mode, ref DisplayMode settings);

    [StructLayout(LayoutKind.Sequential)]
    private struct PowerStatus
    {
        public byte AcLineStatus;
        public byte BatteryFlag;
        public byte BatteryLifePercent;
        public byte SystemStatusFlag;
        public uint BatteryLifeTime;
        public uint BatteryFullLifeTime;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct DisplayMode
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string DeviceName;
        public ushort SpecVersion;
        public ushort DriverVersion;
        public ushort Size;
        public ushort DriverExtra;
        public uint Fields;
        // The display members of the DEVMODE position/orientation union.
        public int PositionX;
        public int PositionY;
        public uint Orientation;
        public uint FixedOutput;
        public short Color;
        public short Duplex;
        public short YResolution;
        public short TTOption;
        public short Collate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string FormName;
        public ushort LogPixels;
        public uint BitsPerPixel;
        public uint Width;
        public uint Height;
        public uint DisplayFlags;
        public uint Frequency;
        public uint ICMMethod;
        public uint ICMIntent;
        public uint MediaType;
        public uint DitherType;
        public uint Reserved1;
        public uint Reserved2;
        public uint PanningWidth;
        public uint PanningHeight;
    }
}
