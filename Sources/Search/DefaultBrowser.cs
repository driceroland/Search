using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32;

namespace Search.Windows;

internal static class DefaultBrowser
{
    private const uint IsProtocol = 0x1000;
    private const uint Executable = 2;
    private const uint FriendlyAppName = 4;
    private const uint ProgId = 20;

    // Ask the shell for the effective handler. UserChoice is owned by Windows.
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport("shlwapi.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int AssocQueryStringW(uint flags, uint kind, string protocol, string? verb,
        StringBuilder output, ref uint length);

    private static bool Test => Application.Current is App { IsTest: true };

    private static string? Handler(string protocol, uint kind)
    {
        if (Test) return null;
        var value = new StringBuilder(32768);
        var length = (uint)value.Capacity;
        return AssocQueryStringW(IsProtocol, kind, protocol, null, value, ref length) == 0 && value.Length != 0
            ? value.ToString() : null;
    }

    internal static string? MailHandlerName => Handler("mailto", FriendlyAppName);
    internal static bool IsBrowserDefault => BrowserRegistration.HandlesWeb(Handler("http", ProgId), Handler("https", ProgId));
    internal static bool IsMailDefault => BrowserRegistration.HandlesMail(Handler("mailto", ProgId), Handler("mailto", Executable));

    // Switching back to "Your mail app" can leave Search registered for mailto. Never
    // invoke ourselves again. Let the user pick another handler if there is no safe default.
    internal static bool PickMailApp
    {
        get
        {
            var id = Handler("mailto", ProgId);
            var app = Handler("mailto", Executable);
            return (id == null && app == null) || BrowserRegistration.HandlesMail(id, app);
        }
    }

    internal static void OpenPicker() => Register(includeMail: false);
    internal static void OpenMailPicker() => Register(includeMail: true);

    private static void Register(bool includeMail)
    {
        if (Test) return;
        var executable = Environment.ProcessPath ?? throw new InvalidOperationException("Search couldn't locate its executable.");
        foreach (var entry in BrowserRegistration.Plan(executable, includeMail))
        {
            using var key = Registry.CurrentUser.CreateSubKey(entry.Key);
            key.SetValue(entry.Name, entry.Value, RegistryValueKind.String);
        }
        App.OpenSystem(BrowserRegistration.SettingsUri);
    }
}
