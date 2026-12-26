namespace Search.Core;

public enum PortalConnectivity
{
    Unknown,
    Offline,
    Local,
    Constrained,
    Internet
}

public sealed class CaptivePortal
{
    public static Uri LoginPage { get; } = new("http://www.msftconnecttest.com/redirect");

    private string? network;
    private bool dismissed;

    public bool IsEnabled { get; private set; }
    public bool IsBehindPortal { get; private set; }
    public Uri? PortalUrl => IsBehindPortal && !dismissed ? LoginPage : null;
    public event Action? Changed;

    public static bool LooksLikeGateway(NavigationFailure failure) => failure is NavigationFailure.Timeout or
        NavigationFailure.Refused or NavigationFailure.ConnectionLost or NavigationFailure.HostNotFound or NavigationFailure.Certificate;

    public static bool IsPortalHost(string host) =>
        string.Equals(host.TrimEnd('.'), LoginPage.IdnHost, StringComparison.OrdinalIgnoreCase);

    public static bool MayBeIntercepted(string host) => !IsPortalHost(host) &&
        Uri.CheckHostName(host) == UriHostNameType.Dns &&
        Uri.TryCreate("https://" + host, UriKind.Absolute, out var url) && !HTTPSFirst.Local(url);

    public void SetEnabled(bool enabled)
    {
        IsEnabled = enabled;
        if (!enabled) Clear();
    }

    public void Apply(PortalConnectivity connectivity, string? networkIdentity = null)
    {
        if (!IsEnabled || connectivity == PortalConnectivity.Unknown) return;
        if (connectivity is PortalConnectivity.Offline or PortalConnectivity.Internet)
        {
            Clear();
            return;
        }

        var before = PortalUrl;
        if (network != networkIdentity)
        {
            network = networkIdentity;
            IsBehindPortal = false;
            dismissed = false;
        }
        if (connectivity == PortalConnectivity.Constrained) IsBehindPortal = true;
        if (before != PortalUrl) Changed?.Invoke();
    }

    public void Dismiss()
    {
        if (PortalUrl == null) return;
        dismissed = true;
        Changed?.Invoke();
    }

    private void Clear()
    {
        var visible = PortalUrl != null;
        network = null;
        dismissed = false;
        IsBehindPortal = false;
        if (visible) Changed?.Invoke();
    }
}
