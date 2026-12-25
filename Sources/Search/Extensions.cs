using System.Net;
using System.Net.Http;
using System.Text.Json;

namespace Search.Windows;

internal static class ExtensionStore
{
    private static readonly HttpClient Client = new(new HttpClientHandler
    {
        UseCookies = false, AllowAutoRedirect = false
    }) { Timeout = TimeSpan.FromSeconds(45) };

    internal static async Task<ChromeExtensionPackage> Fetch(string id, string productVersion,
        CancellationToken token)
    {
        var version = productVersion.Split(' ', 2)[0];
        if (!Version.TryParse(version, out _)) throw new InvalidOperationException("The WebView2 version is unavailable.");
        var request = new Uri("https://clients2.google.com/service/update2/crx?response=redirect&prodversion=" +
            Uri.EscapeDataString(version) + "&acceptformat=crx3&x=" + Uri.EscapeDataString($"id={id}&installsource=ondemand&uc"));
        for (var tries = 0; tries < 5; tries++)
        {
            using var response = await Client.GetAsync(request, HttpCompletionOption.ResponseHeadersRead, token).ConfigureAwait(false);
            if (response.StatusCode is HttpStatusCode.MovedPermanently or HttpStatusCode.Redirect or HttpStatusCode.SeeOther or
                HttpStatusCode.TemporaryRedirect or HttpStatusCode.PermanentRedirect)
            {
                if (response.Headers.Location is not { } location) throw new InvalidDataException("The store returned an empty redirect.");
                request = location.IsAbsoluteUri ? location : new Uri(request, location);
                var host = request.IdnHost;
                if (request.Scheme != "https" || request.UserInfo.Length > 0 || !request.IsDefaultPort ||
                    !(host.EndsWith(".google.com", StringComparison.Ordinal) ||
                      host.EndsWith(".googleusercontent.com", StringComparison.Ordinal) || host.EndsWith(".gvt1.com", StringComparison.Ordinal)))
                    throw new InvalidDataException("The Chrome Web Store returned an unrecognized download address.");
                continue;
            }
            if (!response.IsSuccessStatusCode)
                throw new HttpRequestException($"The Chrome Web Store returned HTTP {(int)response.StatusCode}.");
            if (response.Content.Headers.ContentLength > ChromeExtensionPackage.MaximumDownloadSize)
                throw new InvalidDataException("The extension is too large to install.");
            await using var stream = await response.Content.ReadAsStreamAsync(token).ConfigureAwait(false);
            using var output = new MemoryStream();
            var buffer = new byte[64 * 1024];
            int length;
            while ((length = await stream.ReadAsync(buffer, token).ConfigureAwait(false)) != 0)
            {
                if (output.Length + length > ChromeExtensionPackage.MaximumDownloadSize)
                    throw new InvalidDataException("The extension is too large to install.");
                output.Write(buffer, 0, length);
            }
            return ChromeExtensionPackage.Verify(output.ToArray(), id);
        }
        throw new HttpRequestException("The Chrome Web Store redirected the download too many times.");
    }

    internal static (string Name, string Access) Manifest(string directory)
    {
        using var json = JsonDocument.Parse(File.ReadAllText(Path.Combine(directory, "manifest.json")));
        var self = json.RootElement;
        var title = self.TryGetProperty("name", out var name) && name.ValueKind == JsonValueKind.String
            ? name.GetString()! : Path.GetFileName(directory);
        if (title.StartsWith("__MSG_", StringComparison.Ordinal) && title.EndsWith("__", StringComparison.Ordinal) &&
            self.TryGetProperty("default_locale", out var locale) && locale.ValueKind == JsonValueKind.String &&
            locale.GetString() is { Length: > 0 and < 24 } culture &&
            culture.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-'))
        {
            var source = Path.Combine(directory, "_locales", culture, "messages.json");
            if (File.Exists(source) && new FileInfo(source).Length < 1024 * 1024)
            {
                using var messages = JsonDocument.Parse(File.ReadAllText(source));
                if (messages.RootElement.TryGetProperty(title[6..^2], out var item) &&
                    item.TryGetProperty("message", out var translated) && translated.ValueKind == JsonValueKind.String)
                    title = translated.GetString()!;
            }
        }
        var grants = new List<string>();
        Add(self, "permissions");
        Add(self, "host_permissions");
        if (self.TryGetProperty("content_scripts", out var scripts) && scripts.ValueKind == JsonValueKind.Array)
            foreach (var script in scripts.EnumerateArray().Where(script => script.ValueKind == JsonValueKind.Object))
                Add(script, "matches");
        var access = string.Join(", ", grants.Select(Address.Clean).Distinct().Take(14));
        return (Address.Clean(title), access.Length == 0 ? "No host access listed" : "Requested access  " + access);

        void Add(JsonElement obj, string property)
        {
            if (obj.TryGetProperty(property, out var array) && array.ValueKind == JsonValueKind.Array)
                grants.AddRange(array.EnumerateArray().Where(item => item.ValueKind == JsonValueKind.String)
                    .Select(item => item.GetString()!).Where(value => value.Length < 250));
        }
    }
}
