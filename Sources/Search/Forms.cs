namespace Search.Core;

public static class FormRelay
{
    // WebKit reports a missing port as zero. WebView2 gives the effective port
    // in the source URI, where an explicit zero must stay distinct.
    public static bool SameOrigin(string scheme, string host, long port, Uri? page)
    {
        if (page is not { IsAbsoluteUri: true, Scheme: "http" or "https" } ||
            !scheme.Equals(page.Scheme, StringComparison.OrdinalIgnoreCase) || host.Length == 0) return false;
        var effective = port == 0 ? (page.Scheme == "https" ? 443 : 80) : port;
        return page.Port == effective &&
            string.Equals(page.IdnHost.Trim('[', ']'), host.Trim('[', ']'), StringComparison.OrdinalIgnoreCase);
    }

    public static bool SameOrigin(Uri frame, Uri? page) =>
        frame.IsAbsoluteUri && frame.Port > 0 && frame.UserInfo.Length == 0 &&
        SameOrigin(frame.Scheme, frame.IdnHost, frame.Port, page);
}
