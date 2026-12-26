using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Media.Imaging;

namespace Search.Windows;

/// <summary>A frozen, in-memory preview. WebView2 can ask for one document and its validated images.</summary>
internal sealed class LocalMarkdownPreview
{
    internal sealed record Resource(string Mime, byte[] Bytes);

    private readonly Dictionary<string, Resource> resources = new(StringComparer.Ordinal);
    private readonly Dictionary<string, Uri> links = new(StringComparer.Ordinal);
    internal Uri Address { get; } = new($"https://{Guid.NewGuid():N}.search-markdown.invalid/document");

    internal bool IsDocument(Uri url) => url.GetLeftPart(UriPartial.Path) == Address.AbsoluteUri && url.Query.Length == 0;

    internal Resource? Find(Uri url) => resources.GetValueOrDefault(IsDocument(url) ? Address.AbsoluteUri : url.AbsoluteUri);

    // Keep file paths out of WebView2. Only explicit clicks can hand these URLs back to the host.
    private Uri FileLink(Uri target)
    {
        var alias = new Uri(Address, $"/link-{links.Count}");
        links.Add(alias.AbsoluteUri, target);
        return alias;
    }

    internal Uri? Link(Uri alias) => links.GetValueOrDefault(alias.AbsoluteUri);

    internal static LocalMarkdownPreview Render(string source, Uri file, bool dark, bool fullWidth, CancellationToken token)
    {
        var preview = new LocalMarkdownPreview();
        var images = new RasterAssets(file, preview, token);
        var html = MarkdownDocument.Render(source, file, dark, token, fullWidth, images.Resolve, preview.FileLink);
        token.ThrowIfCancellationRequested();
        preview.resources.Add(preview.Address.AbsoluteUri, new("text/html; charset=utf-8", Encoding.UTF8.GetBytes(html)));
        return preview;
    }

    private sealed class RasterAssets(Uri file, LocalMarkdownPreview preview, CancellationToken token)
    {
        private readonly Dictionary<string, string?> attempted = new(StringComparer.OrdinalIgnoreCase);
        private const int FileLimit = 4 * 1024 * 1024;
        private int remainingBytes = 16 * 1024 * 1024;
        private int remainingPixels = 32_000_000;

        internal string? Resolve(string address)
        {
            token.ThrowIfCancellationRequested();
            if (!file.IsFile || !MarkdownDocument.IsLink(file) || address.Length is 0 or > 4096 ||
                address.IndexOfAny(['?', '#', '\\', ':']) >= 0) return null;
            var relative = Uri.UnescapeDataString(address);
            if (relative.StartsWith('/') || relative.IndexOfAny(['?', '#', '\\', ':']) >= 0 || relative.Any(char.IsControl))
                return null;
            var parts = relative.Split('/', StringSplitOptions.RemoveEmptyEntries).Where(p => p != ".").ToArray();
            if (parts.Length == 0 || parts.Any(UnsafeComponent)) return null;

            try
            {
                var folder = Path.GetDirectoryName(file.LocalPath);
                if (folder == null || parts.Length > 1 && !AllowsSubdirectories(folder)) return null;
                var path = Path.GetFullPath(Path.Combine(folder, Path.Combine(parts)));
                if (attempted.TryGetValue(path, out var cached)) return cached;
                if (remainingPixels <= 0 || remainingBytes <= 0 || attempted.Count >= 64) return null;
                var format = Path.GetExtension(path).ToLowerInvariant() switch
                {
                    ".png" => "image/png",
                    ".jpg" or ".jpeg" => "image/jpeg",
                    ".gif" => "image/gif",
                    ".webp" => "image/webp",
                    _ => null
                };
                if (format == null) return null;

                attempted[path] = null;
                // ImportFile checks every parent for reparse points and verifies the open handle's final path.
                var bytes = ImportFile.Read(path, Math.Min(FileLimit, remainingBytes));
                remainingBytes -= bytes.Length;
                if (!Signature(bytes, format)) return null;

                using var stream = new MemoryStream(bytes, writable: false);
                var decoder = BitmapDecoder.Create(stream, BitmapCreateOptions.IgnoreColorProfile, BitmapCacheOption.None);
                if (decoder.Frames.Count != 1) return null;
                var frame = decoder.Frames[0];
                var width = frame.PixelWidth;
                var height = frame.PixelHeight;
                if (width is < 1 or > 8192 || height is < 1 or > 8192 ||
                    width * height > Math.Min(16_000_000, remainingPixels)) return null;
                remainingPixels -= width * height;
                var url = new Uri(preview.Address, $"/image-{preview.resources.Count}").AbsoluteUri;
                preview.resources.Add(url, new(format, bytes));
                attempted[path] = url;
                return url;
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidDataException or
                ArgumentException or NotSupportedException or COMException or InvalidOperationException or FormatException)
            {
                return null;
            }
        }

        private static bool UnsafeComponent(string value)
        {
            if (value.EndsWith('.') || value.EndsWith(' ') || value.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0)
                return true;
            var name = value.Split('.', 2)[0].TrimEnd().ToUpperInvariant();
            return name is "CON" or "NUL" or "PRN" or "AUX" or "CONIN$" or "CONOUT$" ||
                name.Length == 4 && (name.StartsWith("COM", StringComparison.Ordinal) || name.StartsWith("LPT", StringComparison.Ordinal))
                && "0123456789¹²³".Contains(name[3]);
        }

        private static bool AllowsSubdirectories(string folder)
        {
            var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            return Path.GetDirectoryName(folder) != null &&
                !folder.Equals(home, StringComparison.OrdinalIgnoreCase) &&
                !folder.Equals(Path.GetDirectoryName(home), StringComparison.OrdinalIgnoreCase);
        }

        private static bool Signature(ReadOnlySpan<byte> bytes, string format) => format switch
        {
            "image/png" => bytes.StartsWith((ReadOnlySpan<byte>)[0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10]) &&
                bytes.IndexOf("acTL"u8) < 0,
            "image/jpeg" => bytes.StartsWith((ReadOnlySpan<byte>)[0xff, 0xd8, 0xff]),
            "image/gif" => bytes.StartsWith("GIF87a"u8) || bytes.StartsWith("GIF89a"u8),
            "image/webp" => bytes.Length >= 12 && bytes.StartsWith("RIFF"u8) && bytes[8..].StartsWith("WEBP"u8)
                && bytes.IndexOf("ANIM"u8) < 0,
            _ => false
        };
    }
}
