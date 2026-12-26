namespace Search.Core;

public enum PinWay { Stays, Tab, Peek }

public static class Peek
{
    private static readonly HashSet<string> SignIn = new(StringComparer.OrdinalIgnoreCase)
    {
        "login", "log-in", "log_in", "logon", "signin", "sign-in", "sign_in", "signon", "logout", "log-out",
        "signout", "sign-out", "auth", "oauth", "oauth2", "sso", "saml", "authorize"
    };

    public static PinWay Route(Uri url, Uri? page, bool newWindow, bool pinsPeek, bool newTab)
    {
        var web = IsWeb(url);
        if (newWindow) return !newTab && pinsPeek && web ? PinWay.Peek : PinWay.Tab;
        if (!web) return PinWay.Stays;
        if (newTab)
        {
            if (page is { IsAbsoluteUri: true } &&
                page.GetLeftPart(UriPartial.Query) == url.GetLeftPart(UriPartial.Query)) return PinWay.Stays;
            var label = url.IdnHost.Split('.')[0];
            if (SignIn.Contains(label) || label is "accounts" or "account" or "id" or "idp") return PinWay.Stays;
            var paths = Uri.UnescapeDataString(url.AbsolutePath).Split('/');
            if (paths.Any(part => SignIn.Contains(part.Split('.')[0]))) return PinWay.Stays;
            return PinWay.Tab;
        }
        return pinsPeek && page is { IsAbsoluteUri: true, Host.Length: > 0 } &&
               !Registrable.SameSite(url.IdnHost, page.IdnHost, Registrable.PublicSuffix) ? PinWay.Peek : PinWay.Stays;
    }

    public static bool IsWeb(Uri url) =>
        url.IsAbsoluteUri && url.Scheme is "http" or "https" && url.Host.Length != 0;
}
