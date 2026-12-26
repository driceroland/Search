using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Interop;
using Microsoft.Win32;
using global::Windows.Security.Credentials.UI;

namespace Search.Windows;

internal sealed class PasswordProofWindows
{
    internal static readonly PasswordProofWindows Shared = new();
    internal readonly PasswordProof Proof = new();
    private readonly object sessionGate = new();
    private bool locked;
    private bool disconnected;
    private bool suspended;

    private PasswordProofWindows()
    {
        Preferences.PasswordProofDisabled += Proof.Invalidate;
        try
        {
            SystemEvents.SessionSwitch += SessionChanged;
            SystemEvents.PowerModeChanged += PowerChanged;
        }
        catch (Exception error) when (error is InvalidOperationException or ExternalException)
        {
            SystemEvents.SessionSwitch -= SessionChanged;
            SystemEvents.PowerModeChanged -= PowerChanged;
            Proof.SetSessionAvailable(false);
        }
    }

    private void SessionChanged(object sender, SessionSwitchEventArgs args)
    {
        lock (sessionGate)
        {
            switch (args.Reason)
            {
                case SessionSwitchReason.SessionLock: locked = true; break;
                case SessionSwitchReason.SessionUnlock: locked = false; break;
                case SessionSwitchReason.SessionLogoff:
                case SessionSwitchReason.ConsoleDisconnect:
                case SessionSwitchReason.RemoteDisconnect: disconnected = true; break;
                case SessionSwitchReason.SessionLogon:
                case SessionSwitchReason.ConsoleConnect:
                case SessionSwitchReason.RemoteConnect: disconnected = false; break;
                default: return;
            }
            Proof.SetSessionAvailable(!locked && !disconnected && !suspended);
        }
    }

    private void PowerChanged(object sender, PowerModeChangedEventArgs args)
    {
        if (args.Mode is not (PowerModes.Suspend or PowerModes.Resume)) return;
        lock (sessionGate)
        {
            suspended = args.Mode == PowerModes.Suspend;
            Proof.SetSessionAvailable(!locked && !disconnected && !suspended);
        }
    }

    internal static async Task<bool> Verify(BrowserWindow window, string origin, Func<bool> isCurrent)
    {
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000) || !window.IsActive) return false;
        var handle = new WindowInteropHelper(window).Handle;
        if (handle == IntPtr.Zero) return false;

        try
        {
            var available = await UserConsentVerifier.CheckAvailabilityAsync();
            if (available != UserConsentVerifierAvailability.Available || !isCurrent() || !window.IsActive ||
                new WindowInteropHelper(window).Handle != handle) return false;

            var request = UserConsentVerifierInterop.RequestVerificationForWindowAsync(handle,
                "Verify to fill a saved Search login for " + origin);
            return await request == UserConsentVerificationResult.Verified;
        }
        catch (Exception error) when (error is ExternalException or InvalidOperationException or
            UnauthorizedAccessException or OperationCanceledException or TypeInitializationException or
            NotSupportedException)
        {
            return false;
        }
    }
}

internal sealed class WindowsSavedLoginStore(string dataPath) : ISavedLoginStore
{
    private readonly string directory = Path.Combine(dataPath, "SavedLogins");

    public bool Contains(SavedLoginSite site) => File.Exists(Entry(site));

    public SavedLogin? Read(SavedLoginSite site)
    {
        using var entry = OpenEntry(site);
        if (entry is null || entry.Length is <= 0 or > 65536) return null;
        var encrypted = new byte[entry.Length];
        entry.ReadExactly(encrypted);
        var clear = ProtectedData.Unprotect(encrypted, Scope(site), DataProtectionScope.CurrentUser);
        try
        {
            return JsonSerializer.Deserialize<SavedLogin>(clear);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(clear);
        }
    }

    public void Save(SavedLoginSite site, SavedLogin login)
    {
        if (!login.IsValid) throw new ArgumentException("The saved login has an invalid field.", nameof(login));
        var profile = ProfileDirectory(site.Profile);
        Directory.CreateDirectory(profile);
        var clear = JsonSerializer.SerializeToUtf8Bytes(login);
        byte[] encrypted;
        try
        {
            encrypted = ProtectedData.Protect(clear, Scope(site), DataProtectionScope.CurrentUser);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(clear);
        }

        var temporary = Path.Combine(profile, Guid.NewGuid().ToString("N") + ".tmp");
        try
        {
            using (var file = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                file.Write(encrypted);
                file.Flush(flushToDisk: true);
            }
            File.Move(temporary, Entry(site), overwrite: true);
        }
        finally
        {
            File.Delete(temporary);
        }
    }

    public void Remove(SavedLoginSite site)
    {
        try { File.Delete(Entry(site)); }
        catch (DirectoryNotFoundException) { }
    }

    internal void Clear(string profile)
    {
        var folder = ProfileDirectory(profile);
        try
        {
            foreach (var file in Directory.EnumerateFiles(folder))
                if (Path.GetExtension(file) is ".login" or ".tmp") File.Delete(file);
        }
        catch (DirectoryNotFoundException) { }
    }

    private FileStream? OpenEntry(SavedLoginSite site)
    {
        try { return File.Open(Entry(site), FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete); }
        catch (FileNotFoundException) { return null; }
        catch (DirectoryNotFoundException) { return null; }
    }

    private static byte[] Scope(SavedLoginSite site) =>
        Encoding.UTF8.GetBytes("Search Saved Login v1\n" + site.Profile + "\n" + site.Origin);

    private string ProfileDirectory(string profile) =>
        Path.Combine(directory, Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(profile))));

    private string Entry(SavedLoginSite site) =>
        Path.Combine(ProfileDirectory(site.Profile), Convert.ToHexString(SHA256.HashData(Scope(site))) + ".login");
}

internal sealed partial class WpfSettings
{
    private void PasswordProofSetting(Func<string, bool> found)
    {
        const string title = "Require Windows Hello to fill Search logins";
        const string detail = "Applies to logins you add with Manage saved login for this site. " +
            "Requires Windows 11 with Windows Hello set up. Verification lasts one minute in this window and ends when Windows locks or sleeps. " +
            "WebView2 and extensions manage their own autofill.";
        if (!found(title + " passwords.fill.prove autofill verify authenticate biometrics PIN fingerprint")) return;
        var toggle = Design.Toggle(title, Prefs.ProvePasswordFill);
        toggle.ToolTip = detail;
        AutomationProperties.SetHelpText(toggle, detail);
        toggle.Click += (_, _) =>
        {
            Prefs.ProvePasswordFill = toggle.IsChecked == true;
            Changed();
        };
        Row(title, toggle, subrow: detail);
    }
}
