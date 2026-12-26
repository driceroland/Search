namespace Search.Core;

public sealed record Archived(Guid Id, string Url, string Title, DateTimeOffset Closed);

public static class Archive
{
    public const int Cap = 500;
    public static readonly TimeSpan Lifetime = TimeSpan.FromDays(30);

    public static string? AddressOf(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var page) && page.Scheme is "http" or "https" or "file" &&
        Address.IsWebContent(page) ? Address.WithoutCredentials(page).AbsoluteUri : null;

    public static List<Archived> Trimmed(IEnumerable<Archived> entries, DateTimeOffset now) =>
        entries.Where(item => item != null && item.Closed >= now - Lifetime && AddressOf(item.Url) != null)
            .OrderByDescending(item => item.Closed).Take(Cap)
            .Select(item => item with { Url = AddressOf(item.Url)!, Title = item.Title ?? "" }).ToList();

    public static IEnumerable<Archived> Listed(IEnumerable<Archived> entries, string search, DateTimeOffset now)
    {
        var words = search.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        foreach (var item in entries)
        {
            if (item.Closed < now - Lifetime) yield break;
            if (words.All(word => item.Title.Contains(word, StringComparison.OrdinalIgnoreCase) ||
                item.Url.Contains(word, StringComparison.OrdinalIgnoreCase))) yield return item;
        }
    }
}

public sealed partial class Library
{
    private List<Archived> archived = [];
    public List<Archived> ArchivedTabs
    {
        get => archived;
        set => archived = Archive.Trimmed(value ?? [], DateTimeOffset.UtcNow);
    }

    public void ArchiveTab(Tab tab, DateTimeOffset now)
    {
        if (tab.Private || Archive.AddressOf(tab.Url) is not { } address) return;
        archived.RemoveAll(entry => entry.Url == address || entry.Closed < now - Archive.Lifetime);
        archived.Insert(0, new Archived(Guid.NewGuid(), address, tab.Title ?? "", now));
        if (archived.Count > Archive.Cap) archived.RemoveRange(Archive.Cap, archived.Count - Archive.Cap);
    }

    public void ClearArchive(DateTimeOffset? cutoff = null) =>
        archived.RemoveAll(entry => cutoff == null || entry.Closed >= cutoff.Value);
}
