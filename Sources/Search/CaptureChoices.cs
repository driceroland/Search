using System.Runtime.InteropServices;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class WpfSettings
{
    private static string? PermissionName(CoreWebView2PermissionKind kind) => kind switch
    {
        CoreWebView2PermissionKind.Camera => "Camera",
        CoreWebView2PermissionKind.Microphone => "Microphone",
        CoreWebView2PermissionKind.Geolocation => "Location",
        CoreWebView2PermissionKind.Notifications => "Notifications",
        _ => null
    };

    private async Task ShowPermissions(StackPanel host)
    {
        try
        {
            if (await browser.BrowserProfile() is not { } profile) return;
            var saved = await profile.GetNonDefaultPermissionSettingsAsync();
            if (!host.IsDescendantOf(contentRows) || browser.IsClosed) return;
            host.Children.Clear();
            foreach (var record in saved.OrderBy(item => item.PermissionOrigin, StringComparer.OrdinalIgnoreCase)
                .ThenBy(item => item.PermissionKind))
            {
                if (PermissionName(record.PermissionKind) is not { } name ||
                    record.PermissionState == CoreWebView2PermissionState.Default) continue;
                var origin = record.PermissionOrigin;
                var state = record.PermissionState == CoreWebView2PermissionState.Allow ? "Allowed" : "Denied";
                var line = new DockPanel { Margin = new Thickness(7, 4, 7, 4) };
                var reset = Design.ActionPill("Reset", $"Reset {name} for {origin}", async () =>
                {
                    if (!host.IsDescendantOf(contentRows)) return;
                    try
                    {
                        await profile.SetPermissionStateAsync(record.PermissionKind, origin, CoreWebView2PermissionState.Default);
                        await ShowPermissions(host);
                    }
                    catch (Exception error) when (error is COMException or InvalidOperationException or ArgumentException)
                    {
                        message.Text = error.Message;
                    }
                });
                reset.VerticalAlignment = VerticalAlignment.Center;
                DockPanel.SetDock(reset, Dock.Right);
                line.Children.Add(reset);
                var info = new StackPanel();
                var address = Design.Text(origin);
                address.ToolTip = origin;
                info.Children.Add(address);
                info.Children.Add(Design.Text($"{name} · {state}", "Muted", 12));
                line.Children.Add(info);
                host.Children.Add(line);
            }
            if (host.Children.Count == 0)
                host.Children.Add(Design.Text("No saved permissions in this profile", "Muted", 12));
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or NotImplementedException)
        {
            message.Text = error.Message;
        }
    }
}
