using System.Runtime.InteropServices;
using WindowsLauncher = global::Windows.System.Launcher;
using LauncherOptions = global::Windows.System.LauncherOptions;

namespace Search.Windows;

internal sealed partial class App
{
    internal Func<MailRoute, bool>? ConfirmMailForTest { get; set; }
    internal Action<MailRoute, Tab?>? DeliverMailForTest { get; set; }
    internal bool PickMailAppForTest { get; set; }

    private void OpenExternalMail(string raw) =>
        DeliverEmail(raw, window: null, source: null, userInitiated: true, external: true);

    internal async void DeliverEmail(string raw, BrowserWindow? window, Tab? source, bool userInitiated, bool external)
    {
        var provider = Prefs.EmailLinks;
        var choose = provider == Webmail.WindowsDefault && (IsTest ? PickMailAppForTest : DefaultBrowser.PickMailApp);
        var route = Mail.Route(provider, raw, userInitiated, external, choose);
        if (route == null)
        {
            window?.Status("This email link couldn't be opened.");
            return;
        }
        // Never allow a smoke run to open Windows UI, send a draft to an app, or contact a provider.
        if (IsTest)
        {
            if (!route.Confirm || ConfirmMailForTest?.Invoke(route) == true) DeliverMailForTest?.Invoke(route, source);
            return;
        }
        if (route.Confirm)
        {
            if (window == null || window.IsClosed) return;
            var question = route.Delivery == MailDelivery.Compose
                ? $"This page wants to start an email in {provider.Title()}. Open a draft?"
                : "Open an email app for this link?";
            if (MessageBox.Show(window, question, "Search", MessageBoxButton.YesNo, MessageBoxImage.Question,
                    MessageBoxResult.No) != MessageBoxResult.Yes || window.IsClosed || Prefs.EmailLinks != provider) return;
        }
        if (route.Delivery == MailDelivery.Compose)
        {
            if (external) OpenExternal(route.Target.AbsoluteUri);
            else window?.OpenCompose(route.Target, source);
            return;
        }
        try
        {
            var options = new LauncherOptions { DisplayApplicationPicker = route.Delivery == MailDelivery.PickApp };
            if (!await WindowsLauncher.LaunchUriAsync(route.Target, options))
                (window ?? NextRegularWindow())?.Status("No email app opened this link.");
        }
        catch (OperationCanceledException) { }
        catch (Exception error) when (error is COMException or UnauthorizedAccessException or
            InvalidOperationException or ArgumentException or NotSupportedException)
        {
            (window ?? NextRegularWindow())?.Status("Windows couldn't open this email link.");
        }
    }
}

internal sealed partial class BrowserWindow
{
    // A Markdown link uses the same path as a web view. The source's privacy never changes
    // the profile where webmail is signed in.
    internal void FollowEmailLink(Uri url, bool isPrivate) =>
        FollowEmailLink(url.OriginalString, Active?.Private == isPrivate ? Active : null);

    internal void FollowEmailLink(string raw, Tab? source, bool userInitiated = true, bool external = false)
    {
        if (closed || !MailDraft.IsMailto(raw)) return;
        app.DeliverEmail(raw, this, source, userInitiated, external);
    }

    internal void OpenCompose(Uri compose, Tab? source)
    {
        if (closed) return;
        if (PrivateWindow || Transient)
        {
            app.RegularWindow(CurrentProfile).OpenTab(compose.AbsoluteUri, isPrivate: false);
            return;
        }
        if (source != null && browser.Space.Tabs.Contains(source))
            Select(Mail.InsertCompose(browser.Space, source, compose));
        else OpenTab(compose.AbsoluteUri, isPrivate: false);
    }
}
