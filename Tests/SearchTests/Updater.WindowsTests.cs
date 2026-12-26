using global::Windows.ApplicationModel;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseUpdater()
    {
        var prefs = new Preferences { InstallsUpdates = false };
        var portable = new WindowsUpdater(() => prefs, null);
        await portable.CheckAsync();
        await portable.InstallAsync();
        Check(portable.State.Stage == UpdateStage.Unavailable && !portable.State.CanInstall && !portable.ShouldShowNotice &&
            portable.State.LastChecked is null && portable.State.Message == WindowsUpdater.PortableMessage,
            "Portable Search explains that it has no update provider.");

        var enterprise = WindowsUpdateSources.AppInstallerResult(PackageUpdateAvailability.Required);
        Check(enterprise.Stage == UpdateStage.Available && enterprise.Install is null &&
            WindowsUpdateSources.AppInstallerResult(PackageUpdateAvailability.Unknown).Stage == UpdateStage.Failed &&
            WindowsUpdateSources.IsAppInstallerSource(new Uri("https://example.invalid/Search.appinstaller")) &&
            !WindowsUpdateSources.IsAppInstallerSource(new Uri("http://example.invalid/Search.appinstaller")) &&
            !WindowsUpdateSources.IsAppInstallerSource(new Uri("https://user@example.invalid/Search.appinstaller")),
            "Existing App Installer installations can report availability without supplying an installer to Search.");

        var installed = new Version(1, 0, 30, 0);
        var newer = new Version(1, 0, 31, 0);
        Check(WindowsUpdateSources.IsCurrentStorePackage("Search_pub", installed, "search_pub", newer) &&
            WindowsUpdateSources.IsCurrentStorePackage("Search_pub", installed, "Search_pub", installed) &&
            !WindowsUpdateSources.IsCurrentStorePackage("Search_pub", installed, "Search_other", newer) &&
            !WindowsUpdateSources.IsCurrentStorePackage("Search_pub", installed, "Search_pub", new Version(1, 0, 29, 0)),
            "Store updates must be for the installed package family and cannot name an older version.");

        var checkedResult = new TaskCompletionSource<WindowsUpdateCheck>(TaskCreationOptions.RunContinuationsAsynchronously);
        var checks = 0;
        var installs = new List<bool>();
        var result = WindowsUpdateInstall.Failed;
        var offered = new WindowsUpdateCheck(UpdateStage.Available, "Search 1.0.31.0 is available.", "1.0.31.0",
            (silent, _, _) => { installs.Add(silent); return Task.FromResult(result); });
        var provider = new WindowsUpdateProvider("Fake Windows Store", true, _ =>
        {
            checks++;
            return checkedResult.Task;
        });
        var updater = new WindowsUpdater(() => prefs, provider);
        var pending = updater.CheckAsync();
        await updater.CheckAsync();
        await updater.InstallAsync();
        Check(checks == 1 && updater.State.IsBusy && installs.Count == 0, "Update checks and installs are single-flight.");
        checkedResult.SetResult(offered);
        await pending;
        Check(updater.State.CanInstall && updater.ShouldShowNotice && updater.State.LastChecked is not null && installs.Count == 0,
            "With automatic installation off, a check offers the update for manual installation.");

        updater.DismissNotice();
        Check(!updater.ShouldShowNotice && updater.State.CanInstall && prefs.HiddenUpdateVersion == offered.Version,
            "Dismissing the notice keeps manual installation available and saves the known version.");

        prefs.InstallsUpdates = true;
        await updater.CheckAsync(manual: false);
        await updater.CheckAsync(manual: false);
        Check(installs.SequenceEqual([true]) && updater.State.CanInstall,
            "A failed automatic installation can be retried manually during the background retry delay.");
        result = WindowsUpdateInstall.Completed;
        await updater.InstallAsync();
        var afterInstall = checks;
        await updater.CheckAsync();
        await updater.InstallAsync();
        Check(installs.SequenceEqual([true, false]) && checks == afterInstall && updater.State.Stage == UpdateStage.Ready &&
            !updater.State.CanInstall && !updater.ShouldShowNotice,
            "A completed update stays ready and cannot be installed twice in this run.");

        prefs.InstallsUpdates = false;
        var next = offered with { Version = null };
        var unknown = new WindowsUpdater(() => prefs, provider with { Check = _ => Task.FromResult(next) });
        await unknown.CheckAsync();
        unknown.DismissNotice();
        await unknown.CheckAsync();
        Check(!unknown.ShouldShowNotice && prefs.HiddenUpdateVersion == offered.Version,
            "When the target version is unknown, dismissal only lasts for this run.");
        next = new(UpdateStage.UpToDate, "No update available");
        await unknown.CheckAsync();
        next = offered with { Version = null };
        await unknown.CheckAsync();
        Check(unknown.ShouldShowNotice, "The notice returns when a new offer follows a successful check with no update.");

        next = new(UpdateStage.Failed, "Check failed");
        await unknown.CheckAsync();
        Check(unknown.State.Stage == UpdateStage.Failed && !unknown.State.CanInstall && !unknown.ShouldShowNotice,
            "Failed checks do not claim Search is up to date or allow stale offers to install.");
    }
}
