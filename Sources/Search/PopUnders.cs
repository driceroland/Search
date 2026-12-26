namespace Search.Core;

public static class PopUnders
{
    // Apply the PSL's implicit one-label wildcard to popup classification.
    // Keep permission grants and search discovery on exact hosts when the
    // suffix is unknown.
    private static string? Site(Uri? url) => BlockedPopups.Openable(url) is { } web ?
        Registrable.Domain(web.IdnHost, name => !name.Contains('.') || Registrable.PublicSuffix(name)) : null;

    public static bool Refuses(Uri? target, Uri? page, Uri? frame, Uri? link, bool sized)
    {
        if (sized || Site(target) is not { } site) return false;
        return site != Site(page) && site != Site(frame) && site != Site(link);
    }
}
