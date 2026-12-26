using System.Windows.Automation;
using Kind = Microsoft.Web.WebView2.Core.CoreWebView2PermissionKind;
using State = Microsoft.Web.WebView2.Core.CoreWebView2PermissionState;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePermissionList(BrowserWindow window, App app, CancellationToken token)
    {
        window.Activate();
        window.OpenSettings();
        await Idle(window, token);
        var profile = await window.BrowserProfile().WaitAsync(token) ?? throw new InvalidOperationException("No permission profile.");
        const string origin = "https://example.test";
        var entries = new[] { (Kind.Camera, origin, State.Allow), (Kind.Geolocation, origin, State.Deny),
            (Kind.Geolocation, origin + ":8843", State.Allow), (Kind.Notifications, origin + ":8443", State.Deny) };
        try
        {
            foreach (var (kind, site, state) in entries)
                await profile.SetPermissionStateAsync(kind, site, state).WaitAsync(token);
            var view = VisualChildren(window).OfType<WpfSettings>().Single();
            view.SwitchTo("Privacy");
            var name = "Reset Location for " + origin + ":8843";
            Button? Reset() => VisualChildren(view).OfType<Button>().SingleOrDefault(b =>
                AutomationProperties.GetName(b).TrimEnd('/') == name);
            for (var n = 0; n < 80 && Reset() == null; n++) await Task.Delay(20, token);
            Check(Reset() != null, "Privacy lists a separate location permission at a nonstandard port.");
            Invoke(window, AutomationProperties.GetName(Reset()!));
            for (var n = 0; n < 80 && Reset() != null; n++) await Task.Delay(20, token);
            Check(Reset() == null, "The reset permission leaves the list.");
            var saved = await profile.GetNonDefaultPermissionSettingsAsync().WaitAsync(token);
            foreach (var (kind, site, state) in entries)
            {
                var record = saved.SingleOrDefault(item =>
                    item.PermissionKind == kind && item.PermissionOrigin.TrimEnd('/') == site);
                if (site.EndsWith(":8843")) Check(record == null, "The selected permission returns to Ask.");
                else Check(record?.PermissionState == state, $"The entry for {kind} on {site} stays unchanged.");
            }
        }
        finally
        {
            foreach (var (kind, site, _) in entries) await profile.SetPermissionStateAsync(kind, site, State.Default);
            window.CloseSettings();
        }
    }
}
