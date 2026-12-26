using System.Runtime.InteropServices;
using System.Windows.Interop;

namespace Search.Windows;

internal readonly record struct LauncherKey(uint Modifiers, uint VirtualKey)
{
    internal const string Suggested = "Ctrl+Shift+Space";

    internal static LauncherKey? Parse(string? gesture)
    {
        if (string.IsNullOrWhiteSpace(gesture) || !BrowserWindow.ParseShortcut(gesture, out var key, out var mods) ||
            key is Key.None or Key.System or Key.ImeProcessed or Key.F12 || mods.HasFlag(ModifierKeys.Windows) ||
            key == Key.Space && mods == ModifierKeys.Control ||
            key == Key.F4 && mods == ModifierKeys.Alt || key == Key.Tab && mods.HasFlag(ModifierKeys.Alt) ||
            key == Key.Escape && mods.HasFlag(ModifierKeys.Control) ||
            (mods & (ModifierKeys.Alt | ModifierKeys.Control)) == 0 && key is not (>= Key.F1 and <= Key.F24)) return null;
        var code = KeyInterop.VirtualKeyFromKey(key);
        if (code is < 1 or > 254) return null;
        uint flags = 0;
        if (mods.HasFlag(ModifierKeys.Alt)) flags |= 1;
        if (mods.HasFlag(ModifierKeys.Control)) flags |= 2;
        if (mods.HasFlag(ModifierKeys.Shift)) flags |= 4;
        return new LauncherKey(flags, (uint)code);
    }
}

internal sealed class HotKey : IDisposable
{
    private const int Message = 0x0312;
    private const int Id = 0x5341;
    private const uint NoRepeat = 0x4000;
    private readonly HwndSource source;
    private readonly Action open;
    internal LauncherKey? Registered { get; private set; }

    internal HotKey(Action open)
    {
        this.open = open;
        source = new HwndSource(new HwndSourceParameters("Search Launcher") { ParentWindow = new IntPtr(-3) });
        source.AddHook(Receive);
    }

    internal bool Update(LauncherKey? next)
    {
        if (next == Registered) return true;
        if (Registered != null) UnregisterHotKey(source.Handle, Id);
        Registered = null;
        if (next == null) return true;
        if (!RegisterHotKey(source.Handle, Id, next.Value.Modifiers | NoRepeat, next.Value.VirtualKey)) return false;
        Registered = next;
        return true;
    }

    private IntPtr Receive(IntPtr window, int message, IntPtr command, IntPtr data, ref bool handled)
    {
        if (message == Message && command.ToInt64() == Id && Registered != null)
        {
            handled = true;
            source.Dispatcher.BeginInvoke(open);
        }
        return IntPtr.Zero;
    }

    public void Dispose()
    {
        Update(null);
        source.RemoveHook(Receive);
        source.Dispose();
    }

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool UnregisterHotKey(IntPtr window, int id);
}
