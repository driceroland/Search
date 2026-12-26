using System.Runtime.InteropServices;
using System.Windows;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static class Tracking
{
    // sites.keep is the inverse of the visible switch. Keep Windows' normal
    // Balanced protection when off. Private profiles always request Strict.
    internal static void Apply(CoreWebView2Profile profile, Preferences prefs)
    {
        try
        {
            var level = profile.IsInPrivateModeEnabled || !prefs.KeepsSignIns
                ? CoreWebView2TrackingPreventionLevel.Strict : CoreWebView2TrackingPreventionLevel.Balanced;
            if (profile.PreferredTrackingPreventionLevel != level)
                profile.PreferredTrackingPreventionLevel = level;
        }
        catch (Exception error) when (error is COMException or NotImplementedException)
        {
            // Older or managed runtimes can retain their own policy. Keep navigation available.
        }
    }
}

internal sealed partial class TabPage
{
    private void AddCleanLinkMenu(CoreWebView2 core, CoreWebView2ContextMenuRequestedEventArgs args)
    {
        var target = args.ContextMenuTarget;
        var raw = target.HasLinkUri ? target.LinkUri :
            target.Kind == CoreWebView2ContextMenuTargetKind.Page && !target.IsEditable ? target.PageUri : null;
        if (!Uri.TryCreate(raw, UriKind.Absolute, out var link) || link.Scheme is not ("http" or "https")) return;

        var items = args.MenuItems;
        var after = PageMenuIndex(items, target.HasLinkUri ? "copyLinkLocation" : "reload");
        var command = core.Environment.CreateContextMenuItem("Copy Clean Link", null, CoreWebView2ContextMenuItemKind.Command);
        command.CustomItemSelected += (_, _) => owner.Dispatcher.BeginInvoke(() =>
        {
            if (disposed || owner.IsClosed) return;
            try
            {
                Clipboard.SetText(Address.ForCopy(Shield.CleanLink(link)));
                owner.Status("Clean link copied.");
            }
            catch (COMException) { owner.Status("The clipboard is busy."); }
        });
        items.Insert(after < 0 ? items.Count : after + 1, command);
    }
}

internal sealed partial class BrowserWindow
{
    // Resolve the profile again after the prompt and after asynchronous controller creation.
    // Switching spaces must not clear a different profile from the one the user confirmed.
    internal async Task<bool> ClearProfileCookies(string confirmedProfile)
    {
        if (closed || PrivateWindow || Active?.Private != false || CurrentProfile != confirmedProfile) return false;
        var expectedStore = CurrentSignInStore;
        var profile = await BrowserProfile();
        if (profile == null || profile.IsInPrivateModeEnabled || closed || Active?.Private != false ||
            CurrentProfile != confirmedProfile || CurrentSignInStore != expectedStore || !profile.ProfileName.Equals(expectedStore, StringComparison.OrdinalIgnoreCase))
            return false;
        await profile.ClearBrowsingDataAsync(CoreWebView2BrowsingDataKinds.Cookies);
        return true;
    }
}

internal sealed partial class WpfSettings
{
    private async Task ClearCookies()
    {
        var profile = browser.CurrentProfile;
        if (!Confirm("Clear cookies for every site in the current profile? This may sign you out. Other site data and saved passwords will stay.")) return;
        try
        {
            message.Text = await browser.ClearProfileCookies(profile)
                ? "Cookies cleared for this profile."
                : "Cookies were left in place. Open Settings in the profile you want to clear.";
        }
        catch (Exception error) when (error is InvalidOperationException or COMException or NotImplementedException)
        {
            message.Text = error.Message;
        }
    }
}
