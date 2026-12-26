namespace Search.Core;

public static class HomeGrid
{
    public const int Limit = 16;
    public const int Columns = 4;
    public const double RowHeight = 50;
    public const double Gap = 8;

    public static bool ShowsSites(bool blank, string typed) => blank && typed.Length == 0;

    public static double Height(int count)
    {
        var rows = (Math.Clamp(count, 0, Limit) + Columns - 1) / Columns;
        return rows == 0 ? 0 : rows * RowHeight + (rows - 1) * Gap;
    }

    internal static BookmarkNode? Folder(IEnumerable<BookmarkNode> nodes) =>
        nodes.FirstOrDefault(node => node.IsFolder && node.Label.Trim().Equals("Home", StringComparison.OrdinalIgnoreCase));

    public static IReadOnlyList<Bookmark> Sites(Library profile, int limit = Limit, Func<Uri, bool>? accepting = null)
    {
        if (limit < 1 || Folder(profile.BookmarkTree()) is not { } folder) return [];
        var result = new List<Bookmark>();
        foreach (var child in folder.Children)
        {
            if (child.Site is not { } site || !Uri.TryCreate(site.Url, UriKind.Absolute, out var url) ||
                url.Scheme is not ("http" or "https") || url.UserInfo.Length != 0 ||
                accepting?.Invoke(url) == false) continue;
            result.Add(site);
            if (result.Count == limit) break;
        }
        return result;
    }
}
