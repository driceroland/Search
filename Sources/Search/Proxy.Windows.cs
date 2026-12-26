using System.Net;
using System.Net.Http;

namespace Search.Windows;

internal static class ProxyWindows
{
    private const string EnvironmentArguments = "WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS";
    private static readonly string[] RoutingSwitches =
    [
        "no-proxy-server", "proxy-server", "proxy-bypass-list", "proxy-pac-url", "proxy-auto-detect",
        "use-system-proxy-resolver", "host-resolver-rules", "host-rules", "webrtc-ip-handling-policy"
    ];
    private static Uri? activeEndpoint;
    internal static bool Active => activeEndpoint is not null;

    // Both transports use the settings loaded at startup. HttpClient handlers
    // can retain the default proxy as soon as they send their first request.
    internal static string ConfigureAtStartup(ProxySettingsValue? settings, string existingArguments) =>
        ConfigureAtStartup(settings, existingArguments, Environment.GetEnvironmentVariable(EnvironmentArguments), proxy =>
        {
            HttpClient.DefaultProxy = proxy;
            activeEndpoint = proxy.Address;
        });

    internal static string ConfigureAtStartup(ProxySettingsValue? settings, string existingArguments,
        string? environmentArguments, Action<WebProxy> install)
    {
        if (settings is null) throw new InvalidOperationException("Search's proxy setting is missing.");
        if (!settings.IsEnabled) return existingArguments;
        if (settings.Endpoint is not { } endpoint)
            throw new InvalidOperationException("Search's saved proxy setting is invalid. " + settings.Validation);

        // WebView2 appends external launch arguments to the app's arguments.
        if (OverridesRouting(existingArguments) || OverridesRouting(environmentArguments))
            throw new InvalidOperationException("WebView2 launch arguments conflict with Search's manual proxy.");

        var authority = FormattableString.Invariant($"{endpoint.Scheme}://{endpoint.Host}:{endpoint.Port}");
        // Subtract Chromium's implicit direct routes, including loopback.
        // Only the proxy needs local DNS. Match IPv6 literals regardless of
        // Chromium's canonical spelling, which can differ for mapped addresses.
        var resolverHost = endpoint.HostNameType == UriHostNameType.IPv6 ? "*:*" : endpoint.DnsSafeHost;
        var arguments = $"--proxy-server={authority} --proxy-bypass-list=\"<-loopback>\" " +
            $"--host-resolver-rules=\"MAP * ~NOTFOUND, EXCLUDE {resolverHost}\" " +
            "--webrtc-ip-handling-policy=disable_non_proxied_udp";
        install(new WebProxy(endpoint, BypassOnLocal: false));
        return string.IsNullOrWhiteSpace(existingArguments) ? arguments : existingArguments + " " + arguments;
    }

    internal static bool IsProxyAuthentication(string address) => IsProxyAuthentication(activeEndpoint, address);

    internal static bool IsProxyAuthentication(Uri? endpoint, string address) =>
        endpoint?.Scheme == Uri.UriSchemeHttp && Uri.TryCreate(address, UriKind.Absolute, out var challenge) &&
        challenge.Scheme == endpoint.Scheme && challenge.Port == endpoint.Port &&
        string.Equals(challenge.IdnHost.TrimEnd('.'), endpoint.IdnHost.TrimEnd('.'), StringComparison.OrdinalIgnoreCase);

    private static bool OverridesRouting(string? arguments)
    {
        if (arguments is null) return false;
        var unquoted = arguments.Replace("\"", "", StringComparison.Ordinal);
        return RoutingSwitches.Any(name => unquoted.Contains("-" + name, StringComparison.OrdinalIgnoreCase) ||
            unquoted.Contains("/" + name, StringComparison.OrdinalIgnoreCase));
    }
}
