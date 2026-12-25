using System.Runtime.InteropServices;
using System.Windows.Interop;

namespace Search.Windows;

internal sealed class Launcher : IDisposable
{
    private const int HotKeyMessage = 0x0312;
    private const int ShortcutId = 0x5341;
    private const uint CtrlAltNoRepeat = 0x4003;
    private const uint SpaceKey = 0x20;
    private static readonly IntPtr MessageOnlyParent = new(-3);
    private readonly HwndSource source;
    private readonly Action open;
    private bool registered;

    internal Launcher(Action open)
    {
        this.open = open;
        source = new HwndSource(new HwndSourceParameters("Search Launcher") { ParentWindow = MessageOnlyParent });
        source.AddHook(Receive);
    }

    internal bool Update(bool enabled)
    {
        if (enabled == registered) return true;
        if (!enabled)
        {
            UnregisterHotKey(source.Handle, ShortcutId);
            registered = false;
            return true;
        }

        registered = RegisterHotKey(source.Handle, ShortcutId, CtrlAltNoRepeat, SpaceKey);
        return registered;
    }

    private IntPtr Receive(IntPtr window, int message, IntPtr command, IntPtr data, ref bool handled)
    {
        if (message == HotKeyMessage && command.ToInt64() == ShortcutId)
        {
            handled = true;
            open();
        }
        return IntPtr.Zero;
    }

    public void Dispose()
    {
        Update(false);
        source.Dispose();
    }

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool UnregisterHotKey(IntPtr window, int id);
}
