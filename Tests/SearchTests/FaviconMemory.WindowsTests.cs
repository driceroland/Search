using System.Net;
using System.Net.Http;
using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private sealed class IconResponse(Task<HttpContent> body) : HttpMessageHandler
    {
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token) =>
            new(HttpStatusCode.OK) { Content = await body.WaitAsync(token) };
    }

    private sealed class StreamingIcon(byte[] bytes) : MemoryStream(bytes, writable: false)
    {
        public override bool CanSeek => false;
        public long Consumed { get; private set; }

        protected override void Dispose(bool disposing)
        {
            if (CanRead) Consumed = Position;
            base.Dispose(disposing);
        }
    }

    private static async Task ExerciseFaviconMemory(App app, string origin, CancellationToken token)
    {
        var url = new Uri(origin + "/icon-memory");
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var saved = app.Prefs.SiteIcons;
        app.Prefs.SiteIcons = false;
        var tab = new Tab { Url = url.AbsoluteUri };
        var space = new Workspace { Profile = profile, ActiveId = tab.Id, Tabs = [tab] };
        var window = app.OpenWindow(new WindowSession { Spaces = [space], SpaceId = space.Id });
        try
        {
            var page = window.GetPage(tab);
            await WaitFor(page, url.AbsolutePath, token);
            // Change the real browser icon while Search displays a letter.
            await page.Execute("""
                (() => {
                    const canvas = document.createElement('canvas');
                    canvas.width = canvas.height = 32;
                    const image = canvas.getContext('2d');
                    image.fillStyle = '#224488';
                    image.fillRect(0,0,32,32);
                    const link = document.createElement('link');
                    link.rel = 'icon';
                    link.href = canvas.toDataURL();
                    document.head.append(link);
                })()
                """);
            await Poll(() => page.Core?.FaviconUri?.StartsWith("data:image/png", StringComparison.Ordinal) == true ? page : null,
                token, "The loopback page installed a favicon.");
            Check(page.Favicon == null, "Letters mode does not request a decoded favicon.");
            app.Prefs.SiteIcons = true;
            window.RefreshPreferences();
            var icon = await Poll(() => page.Favicon as BitmapSource, token,
                "Selecting Site icons updates the current document without a reload.");
            Check(app.TileIcons.Cached(profile, url) == icon, "The normal page contributed its icon to this profile.");
            await Poll(() => VisualChildren(window).OfType<Image>().FirstOrDefault(image =>
                    image.IsVisible && image.Source == icon && image.Clip is RectangleGeometry),
                token, "The tab displays the real WebView2 icon with rounded corners.");
            const string other = "Other profile";
            app.TileIcons.Keep(other, url, icon);
            app.ClearHistory(profile);
            Check(app.TileIcons.Cached(profile, url) == null && page.Favicon == icon &&
                app.TileIcons.Cached(other, url) == icon, "Clearing history releases only its decoded cache. Open pages retain their icons.");
            app.TileIcons.Forget(other);

            app.Prefs.SiteIcons = false;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(!VisualChildren(window).OfType<Image>().Any(image => image.IsVisible && image.Source == icon),
                "Selecting Letters replaces an already loaded site icon in the tab.");
            app.Prefs.SiteIcons = true;
            window.RefreshPreferences();
            await Idle(window, token);
            var png = new PngBitmapEncoder();
            png.Frames.Add(BitmapFrame.Create(icon));
            using var buffer = new MemoryStream();
            png.Save(buffer);
            var held = new TaskCompletionSource<HttpContent>(TaskCreationOptions.RunContinuationsAsynchronously);
            var cache = new Favicons(() => new IconResponse(held.Task));
            var request = cache.FetchOnce(profile, url, token);
            cache.Forget(profile);
            held.SetResult(new ByteArrayContent(buffer.ToArray()));
            Check(!await request && cache.Cached(profile, url) == null,
                "An outstanding response cannot restore an evicted icon.");

            // Start with a valid image so decoding alone cannot reject an oversized reply.
            var large = new byte[2 * 1024 * 1024];
            buffer.ToArray().CopyTo(large, 0);
            foreach (var declared in new[] { true, false })
            {
                using var source = new StreamingIcon(large);
                var content = new StreamContent(source);
                if (declared) content.Headers.ContentLength = large.Length;
                var oversized = new Favicons(() => new IconResponse(Task.FromResult<HttpContent>(content)));
                Check(!await oversized.FetchOnce(profile, url, token) && source.Consumed < large.Length &&
                    oversized.Cached(profile, url) == null, "Known and streamed icon sizes are bounded before decoding.");
            }
        }
        finally
        {
            app.Prefs.SiteIcons = saved;
            window.Close();
        }
    }
}
