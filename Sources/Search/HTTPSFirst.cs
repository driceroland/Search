using System.Net;

namespace Search.Core;

public static class HTTPSFirst
{
    public static bool Local(Uri url)
    {
        if (!url.IsAbsoluteUri || url.Host.Length == 0) return true;
        return Address.IsLocalForHTTPS(url.IdnHost.TrimEnd('.'));
    }

    public static Uri? Upgrade(Uri url, bool enabled)
    {
        if (!enabled || !url.IsAbsoluteUri || url.Scheme != "http" || url.UserInfo.Length != 0 || Local(url))
            return null;
        return new UriBuilder(url) { Scheme = "https", Port = url.IsDefaultPort ? -1 : url.Port }.Uri;
    }
}

public static partial class Address
{
    internal static bool IsLocalForHTTPS(string host) => !host.Contains('.') ||
        IPAddress.TryParse(host.Trim('[', ']'), out _) || IsLocal(host) ||
        host.EndsWith(".test", StringComparison.OrdinalIgnoreCase);
}
