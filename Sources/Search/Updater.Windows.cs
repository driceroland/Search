using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows.Threading;
using global::Windows.ApplicationModel;
using global::Windows.Services.Store;

namespace Search.Windows;

internal sealed partial class App
{
    private WindowsUpdater? updates;
    private DispatcherTimer? updateTimer;

    internal WindowsUpdater Updates => updates ??= new WindowsUpdater(() => Prefs,
        IsTest ? null : WindowsUpdateSources.ForCurrentInstallation(), PrepareUpdate,
        () => front is { IsVisible: true } owner ? new WindowInteropHelper(owner).Handle : IntPtr.Zero);

    private void StartUpdates()
    {
        if (IsTest || updateTimer is not null || !Updates.HasProvider) return;
        updateTimer = new DispatcherTimer(DispatcherPriority.Background, Dispatcher) { Interval = TimeSpan.FromHours(1) };
        updateTimer.Tick += (_, _) => _ = Updates.CheckAsync(manual: false);
        updateTimer.Start();
        _ = Updates.CheckAsync(manual: false);
    }

    private void StopUpdates()
    {
        updateTimer?.Stop();
        updates?.Stop();
    }

    internal void DismissUpdateNotice()
    {
        Updates.DismissNotice();
        Dirty();
    }

    private string? PrepareUpdate()
    {
        if (Fetches.ActiveCount > 0) return "Finish your downloads before installing the update.";
        if (windows.Any(window => window.HasUnsavedUpdateDocuments)) return "Save your open Markdown documents before installing the update.";
        Save();
        return dataFailure is null ? null : "Search couldn't save its data before installing the update.";
    }
}

internal sealed partial class BrowserWindow
{
    internal bool HasUnsavedUpdateDocuments => documents.Values.Any(document => document.HasChanges);
}

internal sealed record WindowsUpdateProvider(string Description, bool SupportsInstall,
    Func<CancellationToken, Task<WindowsUpdateCheck>> Check);

internal sealed record WindowsUpdateCheck(UpdateStage Stage, string Message, string? Version = null,
    Func<bool, IntPtr, CancellationToken, Task<WindowsUpdateInstall>>? Install = null);

internal enum WindowsUpdateInstall { Completed, Deferred, Canceled, Failed }

internal sealed class WindowsUpdater(Func<Preferences> preferences, WindowsUpdateProvider? provider,
    Func<string?>? prepareInstall = null, Func<IntPtr>? ownerHandle = null)
{
    internal const string PortableMessage = "This copy of Search has no built-in update provider. Get a newer Windows release from the same trusted source you used to install it.";
    private readonly CancellationTokenSource stop = new();
    private WindowsUpdateCheck? offer;
    private (string? Version, DateTimeOffset At)? failure;
    private bool noticeDismissed;

    internal static string RunningVersion { get; } = typeof(App).Assembly.GetName().Version!.ToString(3);
    internal bool HasProvider => provider is not null;
    internal bool SupportsAutomaticInstall => provider?.SupportsInstall == true;
    internal UpdateState State { get; private set; } = provider is null
        ? new(UpdateStage.Unavailable, PortableMessage)
        : new(UpdateStage.Idle, provider.Description);
    internal bool ShouldShowNotice => State.ShowsNotice(preferences(), noticeDismissed);
    internal event Action? Changed;

    internal void Stop() => stop.Cancel();

    internal void DismissNotice()
    {
        if (!ShouldShowNotice) return;
        if (State.Version is { } version) preferences().HiddenUpdateVersion = version;
        else noticeDismissed = true;
        Changed?.Invoke();
    }

    internal async Task CheckAsync(bool manual = true)
    {
        if (stop.IsCancellationRequested || State.IsBusy || State.Stage == UpdateStage.Ready || provider is null) return;
        offer = null;
        Set(new(UpdateStage.Checking, "Checking for updates…", State.LastChecked));
        WindowsUpdateCheck result;
        try { result = await provider.Check(stop.Token); }
        catch (Exception error) when (WindowsUpdateSources.IsProviderError(error))
        {
            result = new(UpdateStage.Failed, "Windows couldn't check for an update. Try again later.");
        }
        if (stop.IsCancellationRequested) return;
        if (result.Stage == UpdateStage.UpToDate)
        {
            noticeDismissed = false;
            failure = null;
        }
        var checkedAt = result.Stage == UpdateStage.Failed ? State.LastChecked : DateTimeOffset.UtcNow;
        offer = result.Install is not null && result.Stage == UpdateStage.Available ? result : null;
        Set(new(result.Stage, result.Message, checkedAt, result.Version, offer is not null));
        if (preferences().InstallsUpdates && (manual || RetryDue(result.Version, DateTimeOffset.UtcNow)))
            await InstallAsync(silent: true);
    }

    internal Task InstallAsync() => InstallAsync(silent: false);

    private async Task InstallAsync(bool silent)
    {
        if (stop.IsCancellationRequested || State.IsBusy || offer?.Install is not { } install) return;
        var available = State;
        if (prepareInstall?.Invoke() is { } reason)
        {
            if (!silent) Set(available with { Message = reason });
            return;
        }
        Set(available with { Stage = UpdateStage.Installing, Message = "Windows is installing the update…", CanInstall = false });
        WindowsUpdateInstall result;
        try { result = await install(silent, silent ? IntPtr.Zero : ownerHandle?.Invoke() ?? IntPtr.Zero, stop.Token); }
        catch (Exception error) when (WindowsUpdateSources.IsProviderError(error)) { result = WindowsUpdateInstall.Failed; }
        if (stop.IsCancellationRequested) return;
        if (result == WindowsUpdateInstall.Completed)
        {
            offer = null;
            failure = null;
            Set(available with { Stage = UpdateStage.Ready, Message = "Update ready. Reopen Search to use it.", CanInstall = false });
            return;
        }

        if (result == WindowsUpdateInstall.Failed) failure = (available.Version, DateTimeOffset.UtcNow);
        Set(available with
        {
            Message = result switch
            {
                WindowsUpdateInstall.Canceled => "Installation was canceled. The update is still available.",
                WindowsUpdateInstall.Failed => "Windows couldn't install the update. Try Install Update again later.",
                _ => "An update is available. Choose Install Update to continue in Microsoft Store."
            }
        });
    }

    private bool RetryDue(string? version, DateTimeOffset now) => failure is not { } failed || failed.Version != version ||
        now < failed.At || now - failed.At >= TimeSpan.FromDays(1);

    private void Set(UpdateState state)
    {
        State = state;
        Changed?.Invoke();
    }
}

internal static class WindowsUpdateSources
{
    internal static WindowsUpdateProvider? ForCurrentInstallation()
    {
        const int insufficientBuffer = 122;
        uint length = 0;
        if (GetCurrentPackageFullName(ref length, IntPtr.Zero) != insufficientBuffer) return null;

        try
        {
            var package = Package.Current;
            if (package.IsDevelopmentMode || !package.Status.VerifyIsOK()) return null;
            if (package.SignatureKind == PackageSignatureKind.Store)
                return new("Search gets signed updates from Microsoft Store.", true, token => CheckStore(package.Id, token));
            if (package.SignatureKind == PackageSignatureKind.Enterprise && IsAppInstallerSource(package.GetAppInstallerInfo()?.Uri))
                return new("Windows App Installer manages updates for this copy of Search.", false, token => CheckAppInstaller(package, token));
        }
        catch (Exception error) when (IsProviderError(error)) { }
        return null;
    }

    internal static bool IsAppInstallerSource(Uri? uri) => uri is { IsAbsoluteUri: true, Scheme: "https", UserInfo.Length: 0 } &&
        !string.IsNullOrEmpty(uri.Host);

    internal static bool IsCurrentStorePackage(string family, Version current, string candidateFamily, Version candidate) =>
        !string.IsNullOrEmpty(family) && string.Equals(family, candidateFamily, StringComparison.OrdinalIgnoreCase) && candidate >= current;

    internal static bool IsProviderError(Exception error) => error is ExternalException or InvalidOperationException or
        UnauthorizedAccessException or NotSupportedException or IOException or ArgumentException or OperationCanceledException;

    private static async Task<WindowsUpdateCheck> CheckStore(PackageId current, CancellationToken token)
    {
        var context = StoreContext.GetDefault();
        var installedVersion = VersionOf(current.Version);
        var updates = await context.GetAppAndOptionalStorePackageUpdatesAsync().AsTask(token);
        var matches = updates.Where(update => IsCurrentStorePackage(current.FamilyName, installedVersion,
            update.Package.Id.FamilyName, VersionOf(update.Package.Id.Version)))
            .OrderByDescending(update => VersionOf(update.Package.Id.Version));
        if (matches.FirstOrDefault() is not { } match) return new(UpdateStage.UpToDate, "Microsoft Store reports no Search update available.");

        // Store can report the installed package as the package with an update. In that case the target version is unknown.
        var version = VersionOf(match.Package.Id.Version);
        return new(UpdateStage.Available, version > installedVersion ? $"Search {version} is available." : "A Search update is available.",
            version > installedVersion ? version.ToString() : null,
            (silent, owner, cancellation) => InstallStore(context, match, silent, owner, cancellation));
    }

    private static async Task<WindowsUpdateInstall> InstallStore(StoreContext context, StorePackageUpdate update,
        bool silent, IntPtr owner, CancellationToken token)
    {
        // Store takes its own update object, scoped to the current signed package family. No package address is passed in.
        StorePackageUpdateResult result;
        if (silent)
        {
            if (!context.CanSilentlyDownloadStorePackageUpdates) return WindowsUpdateInstall.Deferred;
            result = await context.TrySilentDownloadAndInstallStorePackageUpdatesAsync([update]).AsTask(token);
        }
        else
        {
            if (owner == IntPtr.Zero) return WindowsUpdateInstall.Deferred;
            global::WinRT.Interop.InitializeWithWindow.Initialize(context, owner);
            result = await context.RequestDownloadAndInstallStorePackageUpdatesAsync([update]).AsTask(token);
        }

        return result.OverallState switch
        {
            StorePackageUpdateState.Completed => WindowsUpdateInstall.Completed,
            StorePackageUpdateState.Canceled => WindowsUpdateInstall.Canceled,
            _ => WindowsUpdateInstall.Failed
        };
    }

    private static async Task<WindowsUpdateCheck> CheckAppInstaller(Package package, CancellationToken token)
    {
        var result = await package.CheckUpdateAvailabilityAsync().AsTask(token);
        return AppInstallerResult(result.Availability);
    }

    internal static WindowsUpdateCheck AppInstallerResult(PackageUpdateAvailability availability) => availability switch
    {
        PackageUpdateAvailability.Available or PackageUpdateAvailability.Required => new(UpdateStage.Available,
            "An update is available. Windows App Installer manages installation for this copy of Search."),
        PackageUpdateAvailability.NoUpdates => new(UpdateStage.UpToDate, "Windows App Installer reports no Search update available."),
        _ => new(UpdateStage.Failed, "Windows App Installer couldn't check for an update. Try again later.")
    };

    private static Version VersionOf(PackageVersion version) => new(version.Major, version.Minor, version.Build, version.Revision);

    [DllImport("kernel32.dll", ExactSpelling = true)]
    private static extern int GetCurrentPackageFullName(ref uint packageFullNameLength, IntPtr packageFullName);
}
