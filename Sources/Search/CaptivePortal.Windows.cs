using System.Diagnostics;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Windows.Networking.Connectivity;

namespace Search.Windows;

internal sealed class WindowsCaptivePortal
{
    private static readonly TimeSpan checkInterval = TimeSpan.FromSeconds(2);
    private readonly Dispatcher dispatcher;
    private readonly DispatcherTimer timer;
    private readonly Func<(PortalConnectivity Connectivity, string? Identity)> readNetwork;
    private readonly Action<NetworkStatusChangedEventHandler> subscribe;
    private readonly Action<NetworkStatusChangedEventHandler> unsubscribe;
    private long? lastCheck;

    internal CaptivePortal State { get; } = new();

    internal WindowsCaptivePortal(Dispatcher dispatcher) : this(dispatcher, ReadNetwork,
        handler => NetworkInformation.NetworkStatusChanged += handler,
        handler => NetworkInformation.NetworkStatusChanged -= handler) { }

    internal WindowsCaptivePortal(Dispatcher dispatcher,
        Func<(PortalConnectivity Connectivity, string? Identity)> readNetwork,
        Action<NetworkStatusChangedEventHandler> subscribe, Action<NetworkStatusChangedEventHandler> unsubscribe)
    {
        this.dispatcher = dispatcher;
        this.readNetwork = readNetwork;
        this.subscribe = subscribe;
        this.unsubscribe = unsubscribe;
        timer = new DispatcherTimer(DispatcherPriority.Background, dispatcher);
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            Check(force: true);
        };
    }

    internal void SetEnabled(bool enabled)
    {
        if (enabled == State.IsEnabled) return;
        if (enabled)
        {
            try { subscribe(NetworkChanged); }
            catch (Exception error) when (Unavailable(error)) { return; }
            State.SetEnabled(true);
            CheckNow();
        }
        else
        {
            timer.Stop();
            lastCheck = null;
            State.SetEnabled(false);
            try { unsubscribe(NetworkChanged); }
            catch (Exception error) when (Unavailable(error)) { }
        }
    }

    internal void CheckNow() => Check(force: false);

    internal void CheckSoon()
    {
        if (State.IsBehindPortal) Schedule(checkInterval);
    }

    private void NetworkChanged(object sender)
    {
        if (dispatcher.HasShutdownStarted) return;
        _ = dispatcher.BeginInvoke(DispatcherPriority.Background, () => Schedule(TimeSpan.FromSeconds(1.5)));
    }

    private void Schedule(TimeSpan interval)
    {
        if (!State.IsEnabled || timer.IsEnabled) return;
        timer.Interval = interval;
        timer.Start();
    }

    private void Check(bool force)
    {
        if (!State.IsEnabled || !force && (timer.IsEnabled ||
            lastCheck is { } recent && Stopwatch.GetElapsedTime(recent) < checkInterval)) return;
        lastCheck = Stopwatch.GetTimestamp();
        try
        {
            var (connectivity, identity) = readNetwork();
            State.Apply(connectivity, identity);
        }
        catch (Exception error) when (Unavailable(error)) { }
    }

    private static bool Unavailable(Exception error) =>
        error is COMException or UnauthorizedAccessException or PlatformNotSupportedException;

    private static (PortalConnectivity Connectivity, string? Identity) ReadNetwork()
    {
        var primary = NetworkInformation.GetInternetConnectionProfile();
        if (primary != null) return ReadProfile(primary);

        // A portal connection may exist before Windows has selected an Internet profile.
        var profiles = NetworkInformation.GetConnectionProfiles().Select(ReadProfile).ToArray();
        if (profiles.Any(profile => profile.Connectivity == PortalConnectivity.Internet))
            return (PortalConnectivity.Internet, null);
        var restricted = profiles.Where(profile => profile.Connectivity == PortalConnectivity.Constrained).ToArray();
        if (restricted.Length == 1) return restricted[0];
        return profiles.Any(profile => profile.Connectivity != PortalConnectivity.Offline)
            ? (PortalConnectivity.Local, null) : (PortalConnectivity.Offline, null);
    }

    private static (PortalConnectivity Connectivity, string? Identity) ReadProfile(ConnectionProfile profile)
    {
        var connectivity = profile.GetNetworkConnectivityLevel() switch
        {
            NetworkConnectivityLevel.InternetAccess => PortalConnectivity.Internet,
            NetworkConnectivityLevel.ConstrainedInternetAccess => PortalConnectivity.Constrained,
            NetworkConnectivityLevel.LocalAccess => PortalConnectivity.Local,
            NetworkConnectivityLevel.None => PortalConnectivity.Offline,
            _ => PortalConnectivity.Unknown
        };
        return (connectivity, $"{profile.NetworkAdapter?.NetworkAdapterId:N}:{profile.ProfileName}");
    }

    internal static NavigationFailure WebFailure(CoreWebView2WebErrorStatus status) => status switch
    {
        CoreWebView2WebErrorStatus.CannotConnect => NavigationFailure.Refused,
        CoreWebView2WebErrorStatus.Timeout => NavigationFailure.Timeout,
        CoreWebView2WebErrorStatus.ConnectionAborted or CoreWebView2WebErrorStatus.ConnectionReset or
            CoreWebView2WebErrorStatus.Disconnected or CoreWebView2WebErrorStatus.ServerUnreachable => NavigationFailure.ConnectionLost,
        CoreWebView2WebErrorStatus.HostNameNotResolved => NavigationFailure.HostNotFound,
        CoreWebView2WebErrorStatus.CertificateCommonNameIsIncorrect or CoreWebView2WebErrorStatus.CertificateExpired or
            CoreWebView2WebErrorStatus.ClientCertificateContainsErrors or CoreWebView2WebErrorStatus.CertificateRevoked or
            CoreWebView2WebErrorStatus.CertificateIsInvalid => NavigationFailure.Certificate,
        _ => NavigationFailure.Other
    };
}

internal sealed partial class App
{
    private WindowsCaptivePortal? windowsCaptivePortal;
    internal WindowsCaptivePortal Portal => windowsCaptivePortal ??= new(Dispatcher);

    private void UpdateCaptivePortal() => Portal.SetEnabled(!IsTest && Prefs.DetectsCaptivePortals);
    private void StopCaptivePortal() => windowsCaptivePortal?.SetEnabled(false);
}

internal sealed partial class BrowserWindow
{
    private sealed record GuessedAddress(Uri Target);
    private static readonly ConditionalWeakTable<Tab, GuessedAddress> httpsGuesses = new();

    private static void MarkHTTPSGuess(Tab tab, Uri target) => httpsGuesses.AddOrUpdate(tab, new(target));

    internal static bool TakeHTTPSGuess(Tab tab, Uri target)
    {
        if (!httpsGuesses.TryGetValue(tab, out var guess)) return false;
        httpsGuesses.Remove(tab);
        return guess.Target == target;
    }
}

internal sealed class PrivacyNavigation
{
    private const int TemporaryRedirect = 307;
    private sealed record HTTPSAttempt(Uri Target, Uri? OriginalHTTP = null, bool SyntheticRedirect = false);
    private (Uri Target, HTTPSAttempt? Attempt)? issued;
    private (ulong Id, HTTPSAttempt Attempt)? loadingHTTPS;
    private (ulong Id, HTTPSAttempt Attempt)? redirectToHTTPS;
    private (ulong Id, Uri Address, bool TryHTTPS)? documentRequest;
    private (ulong Id, string Request)? observedTLS;
    private ulong? tlsProtocolFailure;

    internal static void ApplySignal(CoreWebView2HttpRequestHeaders headers, bool enabled)
    {
        const string name = "Sec-GPC";
        if (enabled) headers.SetHeader(name, "1");
        else if (headers.Contains(name)) headers.RemoveHeader(name);
    }

    internal Uri Prepare(Uri url, Preferences prefs, bool privateBrowsing = false, bool guessed = false)
    {
        var clean = Clean(url, prefs, privateBrowsing);
        var upgraded = Upgrade(clean, prefs);
        var target = upgraded ?? clean;
        loadingHTTPS = null;
        redirectToHTTPS = null;
        documentRequest = null;
        issued = (target, upgraded != null ? new(upgraded, clean) : guessed ? new(clean) : null);
        return target;
    }

    internal async Task ObserveTLS(CoreWebView2 core)
    {
        try
        {
            using var frames = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getFrameTree", "{}"));
            var mainFrame = frames.RootElement.GetProperty("frameTree").GetProperty("frame").GetProperty("id").GetString();
            core.GetDevToolsProtocolEventReceiver("Network.requestWillBeSent").DevToolsProtocolEventReceived += (_, args) =>
            {
                if ((loadingHTTPS ?? redirectToHTTPS) is not { } loading) return;
                using var message = JsonDocument.Parse(args.ParameterObjectAsJson);
                var request = message.RootElement;
                if (request.TryGetProperty("frameId", out var frame) && frame.GetString() == mainFrame &&
                    request.TryGetProperty("type", out var type) && type.GetString() == "Document" &&
                    Uri.TryCreate(request.GetProperty("request").GetProperty("url").GetString(), UriKind.Absolute, out var address) &&
                    SameRequest(loading.Attempt.Target, address))
                    observedTLS = (loading.Id, request.GetProperty("requestId").GetString()!);
            };
            core.GetDevToolsProtocolEventReceiver("Network.loadingFailed").DevToolsProtocolEventReceived += (_, args) =>
            {
                if ((loadingHTTPS ?? redirectToHTTPS) is not { } loading ||
                    observedTLS is not { } observed || observed.Id != loading.Id) return;
                using var message = JsonDocument.Parse(args.ParameterObjectAsJson);
                var failure = message.RootElement;
                if (failure.GetProperty("requestId").GetString() == observed.Request &&
                    failure.GetProperty("errorText").GetString() is "net::ERR_SSL_PROTOCOL_ERROR" or "net::ERR_SSL_VERSION_OR_CIPHER_MISMATCH")
                    tlsProtocolFailure = loading.Id;
            };
            // WebView2 reports these TLS failures as Unknown. Match only a main-frame
            // request made for our own HTTPS attempt, and leave all other errors alone.
            await core.CallDevToolsProtocolMethodAsync("Network.enable", """{"maxPostDataSize":0}""");
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or JsonException or KeyNotFoundException) { }
    }

    internal void Starting(Uri url, ulong id, bool redirected, bool newDocument)
    {
        var browserRequest = !redirected && issued is { } browser && SameRequest(browser.Target, url);
        if (redirected)
        {
            if (redirectToHTTPS is { } upgrade && upgrade.Id == id && SameRequest(upgrade.Attempt.Target, url))
                loadingHTTPS = upgrade;
            else if (loadingHTTPS?.Id == id)
                loadingHTTPS = null;
        }
        else
        {
            loadingHTTPS = browserRequest && newDocument && issued?.Attempt is { } attempt ? (id, attempt) : null;
            issued = null;
        }
        redirectToHTTPS = null;
        documentRequest = url.Scheme is "http" or "https"
            ? (id, url, !browserRequest && !redirected && newDocument)
            : null;
    }

    internal bool Redirect(CoreWebView2WebResourceRequestedEventArgs args, Uri url, CoreWebView2Environment runtime,
        Preferences prefs, bool privateBrowsing = false)
    {
        if (documentRequest is not { } document || !SameRequest(document.Address, url) ||
            args.ResourceContext != CoreWebView2WebResourceContext.Document ||
            args.RequestedSourceKind != CoreWebView2WebResourceRequestSourceKinds.Document) return false;
        var request = args.Request;
        var headers = request.Headers;
        if (headers.Contains("Sec-Fetch-Dest") && headers.GetHeader("Sec-Fetch-Dest") is "iframe" or "frame") return false;
        documentRequest = null;
        if (request.Method != "GET" || request.Content != null)
        {
            if (loadingHTTPS?.Id == document.Id) loadingHTTPS = null;
            return false;
        }

        var clean = Clean(document.Address, prefs, privateBrowsing);
        var upgraded = document.TryHTTPS ? Upgrade(clean, prefs) : null;
        var target = upgraded ?? clean;
        if (SameRequest(document.Address, target)) return false;

        // A redirect retains WebView2's own navigation, including its referrer and history entry.
        // Only a matching top-level GET can be redirected. POSTs and subframes keep their request.
        args.Response = runtime.CreateWebResourceResponse(null, TemporaryRedirect, "Temporary Redirect",
            $"Location: {target.AbsoluteUri}\r\nCache-Control: no-store");
        if (upgraded != null) redirectToHTTPS = (document.Id, new(upgraded, clean, SyntheticRedirect: true));
        return true;
    }

    internal void CertificateError(Uri url)
    {
        if (loadingHTTPS is { } loading && SameRequest(loading.Attempt.Target, url)) loadingHTTPS = null;
    }

    internal Uri? Complete(ulong id, Uri? url, int httpStatus, NavigationFailure failure)
    {
        DocumentLoaded(id);
        if (loadingHTTPS is not { } loading || loading.Id != id) return null;
        loadingHTTPS = null;
        if (failure == NavigationFailure.Other && tlsProtocolFailure == id) failure = NavigationFailure.TLSProtocol;
        observedTLS = null;
        tlsProtocolFailure = null;
        var attempt = loading.Attempt;
        // On a TLS failure WebView2 may retain the status of our own HTTP redirect.
        if ((httpStatus != 0 && !(attempt.SyntheticRedirect && httpStatus == TemporaryRedirect)) ||
            url == null || !SameRequest(url, attempt.Target) ||
            HTTPSGuess.Fallback(attempt.Target, attempt.Target, failure) is not { } fallback) return null;

        var target = attempt.OriginalHTTP ?? fallback;
        issued = (target, null);
        return target;
    }

    internal void DocumentLoaded(ulong id)
    {
        if (documentRequest?.Id == id) documentRequest = null;
    }

    private static Uri Clean(Uri url, Preferences prefs, bool privateBrowsing) =>
        prefs.StripTracking || privateBrowsing ? Shield.RemoveClickIdentifiers(url) : url;

    private static Uri? Upgrade(Uri url, Preferences prefs) =>
        HTTPSFirst.Upgrade(url, prefs.TriesHTTPSFirst && url != CaptivePortal.LoginPage);

    private static bool SameRequest(Uri first, Uri second) =>
        Uri.Compare(first, second, UriComponents.HttpRequestUrl, UriFormat.UriEscaped, StringComparison.Ordinal) == 0;
}

internal sealed partial class TabPage
{
    private readonly PrivacyNavigation privacyNavigation = new();

    private Uri PrepareHTTPSNavigation(Uri url) =>
        privacyNavigation.Prepare(url, app.Prefs, Tab.Private, BrowserWindow.TakeHTTPSGuess(Tab, url));

    private void TrackHTTPSNavigation(Uri url, CoreWebView2NavigationStartingEventArgs args) =>
        privacyNavigation.Starting(url, args.NavigationId, args.IsRedirected,
            args.NavigationKind == CoreWebView2NavigationKind.NewDocument);

    private void ObserveCaptivePortal(CoreWebView2 core)
    {
        core.ServerCertificateErrorDetected += (_, args) =>
        {
            if (!Uri.TryCreate(args.RequestUri, UriKind.Absolute, out var url)) return;
            privacyNavigation.CertificateError(url);
            if (CaptivePortal.MayBeIntercepted(url.IdnHost)) app.Portal.CheckNow();
        };
    }

    private bool CompleteNetworkNavigation(CoreWebView2NavigationCompletedEventArgs args)
    {
        if (args.NavigationId != currentNavigationId) return false;
        var failure = args.IsSuccess ? NavigationFailure.Other : WindowsCaptivePortal.WebFailure(args.WebErrorStatus);
        var fallback = privacyNavigation.Complete(args.NavigationId, navigationSite, args.HttpStatusCode, failure);
        if (args.IsSuccess)
        {
            app.Portal.CheckSoon();
            return false;
        }

        if (CaptivePortal.LooksLikeGateway(failure)) app.Portal.CheckNow();
        if (fallback == null || Core is not { } core) return false;

        // The retry bypasses Go so the original HTTP URL cannot be upgraded again.
        pending = fallback;
        core.Navigate(pending.AbsoluteUri);
        return true;
    }
}
