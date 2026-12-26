using System.Net.Http;
using System.Runtime.InteropServices;
using System.Windows.Media.Imaging;

namespace Search.Windows;

internal sealed class Favicons(Func<HttpMessageHandler>? connection = null)
{
    // Null also records a request in flight or an icon missing this session.
    private readonly Dictionary<(string Profile, string Origin), ImageSource?> homeIcons = [];

    private readonly Dictionary<string, int> generations = new(StringComparer.Ordinal);

    internal int Generation(string profile) => generations.GetValueOrDefault(profile);

    // Clearing history drops decoded images and failed requests in this profile.
    // Open pages keep their own icon. Late downloads cannot refill a cleared cache.
    internal void Forget(string profile)
    {
        generations[profile] = Generation(profile) + 1;
        foreach (var key in homeIcons.Keys.Where(key => key.Profile == profile).ToArray())
            homeIcons.Remove(key);
    }

    internal ImageSource? Cached(string profile, Uri page, Library? library = null)
    {
        var existing = homeIcons.GetValueOrDefault((profile, page.GetLeftPart(UriPartial.Authority)));
        if (existing != null || library?.TileIcon(page) is not { } pixels) return existing;
        var restored = BitmapSource.Create(Library.TileIconSide, Library.TileIconSide, 96, 96, PixelFormats.Pbgra32,
            null, pixels, Library.TileIconSide * 4);
        restored.Freeze();
        Keep(profile, page, restored);
        return restored;
    }

    internal bool Persist(string profile, Uri page, Library library, bool isPrivate)
    {
        if (isPrivate || Cached(profile, page) is not { } image || !library.IsHomeTile(page)) return false;
        try
        {
            const int side = Library.TileIconSide;
            var drawing = new DrawingVisual();
            using (var context = drawing.RenderOpen()) context.DrawImage(image, new Rect(0, 0, side, side));
            var thumbnail = new RenderTargetBitmap(side, side, 96, 96, PixelFormats.Pbgra32);
            thumbnail.Render(drawing);
            var pixels = new byte[Library.TileIconBytes];
            thumbnail.CopyPixels(pixels, side * 4, 0);
            return library.RememberTileIcon(page, pixels, isPrivate);
        }
        catch (Exception error) when (error is InvalidOperationException or NotSupportedException or COMException
            or ArgumentException or IOException) { return false; }
    }

    internal void Keep(string profile, Uri page, ImageSource image)
    {
        var key = (profile, page.GetLeftPart(UriPartial.Authority));
        if (homeIcons.Count >= 256 && !homeIcons.ContainsKey(key)) homeIcons.Remove(homeIcons.Keys.First());
        homeIcons[key] = image;
    }

    // Only the explicit save of a typed site requests an icon. Opening a
    // blank page, reading a profile or entering private mode never does.
    internal async Task<bool> FetchOnce(string profile, Uri page, CancellationToken token)
    {
        if (TileAddress.Check(page) != null) return false;
        var key = (profile, page.GetLeftPart(UriPartial.Authority));
        if (homeIcons.ContainsKey(key)) return false;
        if (homeIcons.Count >= 256) homeIcons.Remove(homeIcons.Keys.First());
        var generation = Generation(profile);
        homeIcons.Add(key, null);
        try
        {
            using var client = new HttpClient(connection?.Invoke() ?? new HttpClientHandler { UseCookies = false, AllowAutoRedirect = false })
            {
                Timeout = TimeSpan.FromSeconds(8), MaxResponseContentBufferSize = 512 * 1024
            };
            var bytes = await client.GetByteArrayAsync(new Uri(page, "/favicon.ico"), token);
            if (token.IsCancellationRequested || generation != Generation(profile) ||
                !homeIcons.TryGetValue(key, out var cached) || cached != null) return false;
            using var stream = new MemoryStream(bytes, writable: false);
            var icon = new BitmapImage();
            icon.BeginInit();
            icon.StreamSource = stream;
            icon.CacheOption = BitmapCacheOption.OnLoad;
            icon.DecodePixelWidth = icon.DecodePixelHeight = 32;
            icon.EndInit();
            icon.Freeze();
            Keep(profile, page, icon);
            return true;
        }
        catch (Exception error) when (error is HttpRequestException or OperationCanceledException or IOException
            or ArgumentException or InvalidOperationException or NotSupportedException or FormatException or COMException) { return false; }
    }
}
