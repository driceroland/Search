using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Shell;
using Microsoft.Win32;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    // One desktop material behind the whole frame. Keep the WebView opaque
    // unless the user also opts in to showing glass through transparent sites.
    internal bool GlassActive { get; private set; }
    internal bool PagesOnGlass { get; private set; }
    private Grid? glassSurface;
    private (bool requested, bool dark, GlassStyle style)? backdrop;
    private bool systemBackdrop;
    private bool glassRefreshPending;

    private void WatchGlass()
    {
        if (PresentationSource.FromVisual(this) is not HwndSource source) return;
        source.AddHook(GlassSettingsChanged);
        Closed += (_, _) => { if (!source.IsDisposed) source.RemoveHook(GlassSettingsChanged); };
    }

    private IntPtr GlassSettingsChanged(IntPtr hwnd, int message, IntPtr value, IntPtr data, ref bool handled)
    {
        // WM_SETTINGCHANGE, WM_DWMCOMPOSITIONCHANGED and WM_THEMECHANGED.
        if (message is 0x001A or 0x031E or 0x031A && Prefs.Glass && !glassRefreshPending && !closed)
        {
            glassRefreshPending = true;
            Dispatcher.InvokeAsync(() =>
            {
                glassRefreshPending = false;
                backdrop = null;
                if (!closed) DrawChrome();
            });
        }
        return IntPtr.Zero;
    }

    private static bool AllowsBackdrop()
    {
        if (SystemParameters.HighContrast || !OperatingSystem.IsWindowsVersionAtLeast(10, 0, 17763)) return false;
        try
        {
            return Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                "EnableTransparency", 1) is not 0;
        }
        catch (Exception e) when (e is UnauthorizedAccessException or System.Security.SecurityException or IOException)
        {
            return false;
        }
    }

    private void SetWindowMaterial(string ground)
    {
        glassSurface = null;
        // Keep the maximized frame opaque as it occupies the entire work area.
        var requested = Prefs.Glass && WindowState == WindowState.Normal && !fullScreen &&
            !Welcoming && !SystemParameters.HighContrast;
        var dark = requested && Design.IsDark(Prefs.Look);
        var style = Prefs.GlassStyle;
        if (backdrop != (requested, dark, style) && PresentationSource.FromVisual(this) is HwndSource source)
        {
            var enabled = requested && AllowsBackdrop();
            if (systemBackdrop) Set(38, 1); // DWMSBT_NONE
            else if (GlassActive && !enabled) SetBlur(source.Handle, false, dark, style);
            systemBackdrop = false;
            GlassActive = enabled && SetBlur(source.Handle, true, dark, style);
            if (enabled && !GlassActive && OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22621))
            {
                Set(20, dark ? 1 : 0); // DWMWA_USE_IMMERSIVE_DARK_MODE
                GlassActive = systemBackdrop = Set(38, 3); // DWMSBT_TRANSIENTWINDOW
            }
            backdrop = (requested, dark, style);

            bool Set(int attribute, int option) =>
                SetBackdropAttribute(source.Handle, attribute, ref option, sizeof(int)) >= 0;
        }

        // Full screen detaches the frame and restores it on exit.
        if (WindowChrome.GetWindowChrome(this) is { } frame)
        {
            var margins = GlassActive ? WindowChrome.GlassFrameCompleteThickness : new Thickness(1);
            if (frame.GlassFrameThickness != margins) frame.GlassFrameThickness = margins;
        }
        if (GlassActive)
        {
            Background = root.Background = chrome.Background = Brushes.Transparent;
        }
        else
        {
            Design.Use(this, BackgroundProperty, ground);
            Design.Use(root, Panel.BackgroundProperty, ground);
            Design.Use(chrome, Panel.BackgroundProperty, ground);
        }

        if (PagesOnGlass != (GlassActive && Prefs.GlassPages))
        {
            PagesOnGlass = GlassActive && Prefs.GlassPages;
            foreach (var tab in web.Values) tab.RefreshGlassCanvas();
            foreach (var tab in peekStacks.Values.SelectMany(stack => stack)) tab.RefreshGlassCanvas();
            peek?.RefreshGlassCanvas();
        }
    }

    private void PaintPageGround(CardEdge card)
    {
        card.GlassPage = PagesOnGlass;
        if (PagesOnGlass) card.Background = Brushes.Transparent;
        else Design.Use(card, Border.BackgroundProperty, "Ground");
    }

    internal void RefreshGlassAppearance()
    {
        if (!GlassActive || glassSurface is not { Background: { } tint } surface) return;
        tint.Opacity = (1 - Prefs.GlassClear) * .31;
        surface.Children.Clear();
        if (Prefs.GlassGrain > 0)
            surface.Children.Add(new Border
            {
                Background = new ImageBrush(Grain.Value)
                {
                    TileMode = TileMode.Tile, ViewportUnits = BrushMappingMode.Absolute,
                    Viewport = new Rect(0, 0, 64, 64), Opacity = Prefs.GlassGrain * .113
                }
            });
        if (Prefs.GlassStyle == GlassStyle.Liquid)
        {
            // A Windows approximation. Light catches the top and the opposite
            // rim, over the same acrylic and space tint as the frosted style.
            var light = new LinearGradientBrush
            {
                StartPoint = new Point(0, 0), EndPoint = new Point(1, 1),
                GradientStops =
                {
                    new GradientStop(Color.FromArgb(32, 255, 255, 255), 0),
                    new GradientStop(Color.FromArgb(0, 255, 255, 255), .32),
                    new GradientStop(Color.FromArgb(0, 255, 255, 255), .77),
                    new GradientStop(Color.FromArgb(16, 255, 255, 255), 1)
                }
            };
            surface.Children.Add(new Border
            {
                Background = light,
                BorderThickness = new Thickness(1), BorderBrush = new SolidColorBrush(Color.FromArgb(42, 255, 255, 255))
            });
        }
    }

    // The full-window DWM backdrop can return success but remain opaque on
    // custom frames. Prefer the acrylic accent when available. It accepts a
    // base tint as ABGR, independent of the space's colour and grain.
    [StructLayout(LayoutKind.Sequential)]
    private struct AccentPolicy
    {
        public int State, Flags;
        public uint Color;
        public int Animation;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct AttributeData
    {
        public int Attribute;
        public IntPtr Data;
        public nuint Size;
    }

    [DllImport("user32.dll", EntryPoint = "SetWindowCompositionAttribute")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetAccent(IntPtr handle, ref AttributeData attribute);

    private static bool SetBlur(IntPtr handle, bool on, bool dark, GlassStyle style)
    {
        const int AcrylicBlurBehind = 4;
        var alpha = style == GlassStyle.Liquid ? 0x5C000000u : 0x84000000u;
        var accent = new AccentPolicy { State = on ? AcrylicBlurBehind : 0,
            Color = alpha | (dark ? 0x101010u : 0xFFFFFFu) };
        var size = Marshal.SizeOf<AccentPolicy>();
        var memory = Marshal.AllocHGlobal(size);
        try
        {
            Marshal.StructureToPtr(accent, memory, false);
            var data = new AttributeData { Attribute = 19, Data = memory, Size = (nuint)size };
            return SetAccent(handle, ref data);
        }
        catch (EntryPointNotFoundException) { return false; }
        finally { Marshal.FreeHGlobal(memory); }
    }

    [DllImport("dwmapi.dll", EntryPoint = "DwmSetWindowAttribute")]
    private static extern int SetBackdropAttribute(IntPtr handle, int attribute, ref int value, int size);
}

internal sealed partial class TabPage
{
    internal void RefreshGlassCanvas()
    {
        if (disposed || Core == null) return;
        UpdateWebCanvas();
        RefreshDusk();
    }
}
