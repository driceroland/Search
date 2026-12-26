using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Interop;
using Microsoft.Web.WebView2.Core;
using Prevention = Microsoft.Web.WebView2.Core.CoreWebView2TrackingPreventionLevel;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseTracking(App app, BrowserWindow window, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback &&
            Path.GetFullPath(app.Runtime.UserDataFolder).Equals(Path.Combine(app.DataPath, "WebView2"), StringComparison.OrdinalIgnoreCase),
            "Cookie checks require the dedicated test environment and loopback server.");
        var prefs = app.Prefs;
        var saved = prefs.KeepsSignIns;
        Check(Preferences.FreshInstall().KeepsSignIns, "The release starts with the tracker switch off for regular tabs.");
        prefs.KeepsSignIns = true;
        Workspace Sample(string path)
        {
            var tab = new Tab { Url = origin + path };
            return new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N"), Tabs = [tab], ActiveId = tab.Id };
        }
        var a = Sample("/profile-a");
        var b = Sample("/profile-b");
        var test = app.OpenWindow(new WindowSession { SpaceId = a.Id, Spaces = [a, b] });
        BrowserWindow? privateWindow = null;
        try
        {
            var first = test.GetPage(a.Tabs[0]);
            await WaitFor(first, "/profile-a", token);
            Check(first.Core!.Profile.PreferredTrackingPreventionLevel == Prevention.Balanced, "Regular tabs retain Windows' normal protection.");
            await first.Execute("document.cookie='onlyA=1; Path=/'");
            test.ChangeSpace(b);
            var second = test.GetPage(b.Tabs[0]);
            await WaitFor(second, "/profile-b", token);
            await second.Execute("document.cookie='onlyB=1; Path=/'; localStorage.setItem('test-item', 'kept')");
            Check(await second.Execute("document.cookie === 'onlyB=1'") == "true", "The two test profiles start isolated.");

            privateWindow = app.OpenPrivateWindow(b.Profile, origin + "/profile-private", focus: false);
            var page = privateWindow.GetPage(privateWindow.Active!);
            await WaitFor(page, "/profile-private", token);
            Check(page.Core!.Profile.PreferredTrackingPreventionLevel == Prevention.Strict &&
                await page.Execute("document.cookie === '' && localStorage.getItem('test-item') === null") == "true" &&
                !await privateWindow.ClearProfileCookies(b.Profile), "Private tabs isolate their data, enforce prevention and cannot clear regular profiles.");

            test.ShowSettingsCategory("Privacy");
            await Idle(test, token);
            void Toggle(bool on)
            {
                var control = VisualChildren(test).OfType<CheckBox>().Single(box =>
                    AutomationProperties.GetName(box) == "Stop trackers following you between sites");
                control.IsChecked = on;
                control.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));
            }
            Toggle(true);
            await Idle(test, token);
            Check(!prefs.KeepsSignIns && first.Core.Profile.PreferredTrackingPreventionLevel == Prevention.Strict &&
                second.Core!.Profile.PreferredTrackingPreventionLevel == Prevention.Strict,
                "The privacy switch updates both open regular profiles.");
            Toggle(false);
            await Idle(test, token);
            Check(prefs.KeepsSignIns && second.Core!.Profile.PreferredTrackingPreventionLevel == Prevention.Balanced &&
                page.Core.Profile.PreferredTrackingPreventionLevel == Prevention.Strict,
                "Returning to Balanced leaves private tabs protected.");
            Check(!await test.ClearProfileCookies(a.Profile), "A stale prompt cannot clear an unrelated profile.");
            Check(await test.ClearProfileCookies(b.Profile), "The selected profile accepts cookie clearing.");
            Check(await second.Execute("document.cookie === '' && localStorage.getItem('test-item') === 'kept'") == "true" &&
                await first.Execute("document.cookie === 'onlyA=1'") == "true",
                "Cookie clearing preserves local storage and the other profile's cookies.");
        }
        finally
        {
            prefs.KeepsSignIns = saved;
            if (privateWindow?.IsClosed == false) privateWindow.CloseRequested();
            if (!test.IsClosed) test.CloseRequested();
            app.ClearHistory(a.Profile);
            app.ClearHistory(b.Profile);
            app.PreferencesChanged();
        }

        await ProbeSessionRestart(app, window, new Uri(origin + "/native-session"), token);
    }

    // Characterize this runtime's native behavior without copying a cookie into Search.
    // Use two distinct WebView2 browser processes, both confined to a brand-new test folder.
    private static async Task ProbeSessionRestart(App app, BrowserWindow window, Uri address, CancellationToken token)
    {
        Check(app.IsTest && address.IsLoopback && string.IsNullOrEmpty(Environment.GetEnvironmentVariable("WEBVIEW2_USER_DATA_FOLDER")),
            "The native session probe must use an isolated WebView2 folder.");
        for (var folder = new DirectoryInfo(app.DataPath); folder != null; folder = folder.Parent)
            Check(!folder.Attributes.HasFlag(FileAttributes.ReparsePoint), "The session probe root must not be redirected.");
        var root = Path.Combine(app.DataPath, "session-probe-" + Guid.NewGuid().ToString("N"));
        var hwnd = new WindowInteropHelper(window).EnsureHandle();

        async Task<bool> Launch(bool seed)
        {
            var session = await CoreWebView2Environment.CreateAsync(userDataFolder: root,
                options: new CoreWebView2EnvironmentOptions { AreBrowserExtensionsEnabled = true }).WaitAsync(token);
            Check(Path.GetFullPath(session.UserDataFolder).Equals(root, StringComparison.OrdinalIgnoreCase),
                "The session probe never uses the app's active WebView2 environment.");
            var exited = new TaskCompletionSource<CoreWebView2BrowserProcessExitKind>(TaskCreationOptions.RunContinuationsAsynchronously);
            session.BrowserProcessExited += (_, args) => exited.TrySetResult(args.BrowserProcessExitKind);
            var options = session.CreateCoreWebView2ControllerOptions();
            options.ProfileName = "SessionProbe";
            var controller = await session.CreateCoreWebView2ControllerAsync(hwnd, options).WaitAsync(token);
            try
            {
                controller.IsVisible = false;
                var core = controller.CoreWebView2;
                Tracking.Apply(core.Profile, app.Prefs);
                var loaded = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
                core.NavigationCompleted += (_, args) => loaded.TrySetResult(args.IsSuccess && core.Source == address.AbsoluteUri);
                core.Navigate(address.AbsoluteUri);
                Check(await loaded.Task.WaitAsync(token), "The session probe loaded a loopback page.");
                if (seed)
                {
                    await core.ExecuteScriptAsync("""
                        document.cookie = 'sessionMarker=1; Path=/';
                        document.cookie = 'persistentMarker=1; Path=/; Max-Age=600';
                        localStorage.setItem('restartMarker','1');
                        """).WaitAsync(token);
                }
                Check(await core.ExecuteScriptAsync("""
                    localStorage.getItem('restartMarker') === '1' &&
                        document.cookie.split('; ').includes('persistentMarker=1')
                    """).WaitAsync(token) == "true", "The native probe's persistent control survives a normal shutdown.");
                return await core.ExecuteScriptAsync("document.cookie.split('; ').includes('sessionMarker=1')").WaitAsync(token) == "true";
            }
            finally
            {
                controller.Close();
                Check(await exited.Task.WaitAsync(TimeSpan.FromSeconds(15), token) == CoreWebView2BrowserProcessExitKind.Normal,
                    "The native session probe completed a clean browser-process shutdown.");
            }
        }

        Check(await Launch(true), "The disposable session marker was present before shutdown.");
        var restored = await Launch(false);
        var report = Path.Combine(app.DataPath, "session-cookie-probe.txt");
        Check(!File.Exists(report) || !File.GetAttributes(report).HasFlag(FileAttributes.ReparsePoint), "The test report cannot be redirected.");
        await File.WriteAllTextAsync(report, $"Native session cookie survived clean restart = {restored}\n", token);
    }
}
