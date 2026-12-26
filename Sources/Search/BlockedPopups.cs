namespace Search.Core;

public sealed class BlockedPopups
{
    public const int Limit = 5;
    private readonly List<Uri?> requests = [];
    private readonly HashSet<string> temporary = new(StringComparer.OrdinalIgnoreCase);
    public IReadOnlyList<Uri?> Requests => requests;

    public static Uri? Openable(Uri? url) =>
        url is { IsAbsoluteUri: true, Scheme: "http" or "https", Host.Length: > 0, UserInfo.Length: 0 } ? url : null;

    public static string? Site(Uri? url) =>
        Openable(url) is { } web ? Registrable.Domain(web.IdnHost.Trim('[', ']', '.'), Registrable.PublicSuffix) : null;

    public static string Label(Uri url)
    {
        var path = url.PathAndQuery == "/" ? "" : url.PathAndQuery;
        var label = Address.Displayed(url, siteOnly: true) + Address.Clean(path);
        return label.Length <= 300 ? label : label[..300];
    }

    public bool Note(Uri? url)
    {
        if (url?.IsAbsoluteUri != true) url = null;
        if (requests.Any(old => string.Equals(old?.AbsoluteUri, url?.AbsoluteUri, StringComparison.Ordinal))) return false;
        if (requests.Count == Limit) requests.RemoveAt(0);
        requests.Add(url);
        return true;
    }

    public Uri? Take(Uri? url)
    {
        var index = requests.FindIndex(old => ReferenceEquals(old, url));
        if (index < 0) return null;
        requests.RemoveAt(index);
        return Openable(url);
    }

    public void Committed() => requests.Clear();

    public bool Allows(Preferences prefs, Uri? page, Uri? source) =>
        Site(page) is { } site && (prefs.PopupSites.Contains(site) || temporary.Contains(site)) && site == Site(source);

    public void AllowSite(Preferences prefs, Uri? page, bool isPrivate)
    {
        if (Site(page) is not { } site) return;
        if (isPrivate) temporary.Add(site);
        else if (!prefs.PopupSites.Contains(site)) prefs.PopupSites.Add(site);
        Committed();
    }

    public void Close()
    {
        Committed();
        temporary.Clear();
    }
}
