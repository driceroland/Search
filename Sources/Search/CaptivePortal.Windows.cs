using System.Diagnostics;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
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

internal sealed partial class TabPage
{
    private sealed record HTTPSAttempt(Uri Target, Uri? OriginalHTTP = null);
    private HTTPSAttempt? issuedHTTPS;
    private (ulong Id, HTTPSAttempt Attempt)? loadingHTTPS;

    private Uri PrepareHTTPSNavigation(Uri url)
    {
        // Go supplies WebView2 with a fresh browser-owned GET. NavigationStarting also
        // sees forms, redirects and history navigations with no reliable method signal.
        var guessed = BrowserWindow.TakeHTTPSGuess(Tab, url);
        loadingHTTPS = null;
        var upgraded = HTTPSFirst.Upgrade(url, app.Prefs.TriesHTTPSFirst &&
            url != CaptivePortal.LoginPage);
        issuedHTTPS = upgraded != null ? new(upgraded, url) : guessed ? new(url) : null;
        return upgraded ?? url;
    }

    private void TrackHTTPSNavigation(Uri url, CoreWebView2NavigationStartingEventArgs args)
    {
        if (args.IsRedirected)
        {
            if (loadingHTTPS?.Id == args.NavigationId) loadingHTTPS = null;
            return;
        }

        loadingHTTPS = issuedHTTPS is { } issued && issued.Target == url &&
            args.NavigationKind == CoreWebView2NavigationKind.NewDocument ? (args.NavigationId, issued) : null;
        issuedHTTPS = null;
    }

    private void ObserveCaptivePortal(CoreWebView2 core)
    {
        core.ServerCertificateErrorDetected += (_, args) =>
        {
            if (Uri.TryCreate(args.RequestUri, UriKind.Absolute, out var url))
            {
                if (loadingHTTPS is { } loading && loading.Attempt.Target == url) loadingHTTPS = null;
                if (CaptivePortal.MayBeIntercepted(url.IdnHost)) app.Portal.CheckNow();
            }
        };
    }

    private void ObserveHTTPSRequest(CoreWebView2WebResourceRequestedEventArgs args, Uri url)
    {
        if (loadingHTTPS is { } loading && loading.Attempt.Target == url &&
            args.ResourceContext == CoreWebView2WebResourceContext.Document &&
            (args.Request.Method != "GET" || args.Request.Content != null)) loadingHTTPS = null;
    }

    private bool CompleteNetworkNavigation(CoreWebView2NavigationCompletedEventArgs args)
    {
        if (args.NavigationId != currentNavigationId) return false;
        var attempt = loadingHTTPS is { } loading && loading.Id == args.NavigationId ? loading.Attempt : null;
        loadingHTTPS = null;
        if (args.IsSuccess)
        {
            app.Portal.CheckSoon();
            return false;
        }

        var failure = WindowsCaptivePortal.WebFailure(args.WebErrorStatus);
        if (CaptivePortal.LooksLikeGateway(failure)) app.Portal.CheckNow();
        if (attempt == null || Core is not { } core || args.HttpStatusCode != 0 || navigationSite != attempt.Target ||
            HTTPSGuess.Fallback(attempt.Target, attempt.Target, failure) is not { } fallback) return false;

        // The retry bypasses Go so the original HTTP URL cannot be upgraded again.
        pending = attempt.OriginalHTTP ?? fallback;
        core.Navigate(pending.AbsoluteUri);
        return true;
    }
}
