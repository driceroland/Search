using System.Net;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Text.Json;

namespace Search.Windows;

internal static class ExtensionStore
{
    internal const string Home = "https://chromewebstore.google.com/category/extensions";
    private const string Host = "chromewebstore.google.com";

    internal static string? ListingId(Uri? source, Uri? sender)
    {
        if (source is not { IsAbsoluteUri: true, IdnHost: Host } || sender is not { IsAbsoluteUri: true, IdnHost: Host })
            return null;
        var id = ChromeExtensionPackage.StoreId(source.AbsoluteUri);
        return id != null && id == ChromeExtensionPackage.StoreId(sender.AbsoluteUri) ? id : null;
    }

    internal static string DocumentStart(string channel) => $$"""

        (() => {
            if (window !== window.top || location.origin !== 'https://{{Host}}' || !window.chrome?.webview) return;
            const hook = Symbol.for('search.extensionStore');
            if (window[hook]) return;
            window[hook] = true;
            const bridge = window.chrome.webview;
            const post = bridge.postMessage.bind(bridge);
            const listing = () => /^\/detail\/(?:[^/]+\/)?[a-p]{32}\/*$/.test(location.pathname);
            const action = document.createElement('button');
            action.type = 'button';
            action.textContent = 'Add to Search';
            action.style.cssText = 'background:#0b57d0;color:white;border:0;border-radius:20px;padding:10px 24px;' +
                'font:500 14px system-ui;cursor:pointer;margin-block:8px;align-self:start';
            action.addEventListener('click', event => {
                if (!event.isTrusted || !listing()) return;
                event.stopPropagation();
                post({ channel: {{JsonSerializer.Serialize(channel)}}, kind: 'storeAdd', value: '' });
            });

            function place() {
                if (action.isConnected) return;
                const heading = Array.from(document.querySelectorAll('h1')).find(node => node.getClientRects().length);
                heading?.after(action);
            }
            const observer = new MutationObserver(place);
            let path;
            function update() {
                if (path === location.pathname) return;
                path = location.pathname;
                observer.disconnect();
                action.remove();
                // Search results and the Store's search box need no install UI.
                if (!listing()) return;
                observer.observe(document, { childList: true, subtree: true });
                place();
            }
            // Same-document category and listing changes also fire this event.
            navigation.addEventListener('currententrychange', update);
            update();
        })();
        """;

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

internal sealed partial class TabPage
{
    private bool OffersStoreInstall => !IsPeek && !popup && !Tab.Private && !owner.Transient && !ProxyWindows.Active;

    internal bool StillOnStoreListing(string id, ulong navigation) =>
        OffersStoreInstall && !disposed && visible && currentNavigationId == navigation &&
        ExtensionStore.ListingId(Source, Source) == id;
}

internal sealed partial class App
{
    internal HashSet<(string Profile, string Id)> StoreInstalls { get; } = [];
}

internal sealed partial class BrowserWindow
{
    internal void OpenExtensionStore()
    {
        if (!ExtensionButtonsVisible || ProxyWindows.Active) return;
        CloseSpacesSpread();
        OpenTab(ExtensionStore.Home);
    }

    internal async Task InstallStoreExtension(TabPage page, string id, ulong navigation)
    {
        bool StillHere() => !closed && !ProxyWindows.Active && ExtensionButtonsVisible && ActivePage == page &&
            page.StillOnStoreListing(id, navigation);

        if (!IsActive || !StillHere() || page.Core is not { } core) return;
        var key = (page.RuntimeProfile, id);
        if (!app.StoreInstalls.Add(key)) return;

        var library = app.Library(page.Profile);
        var directory = Path.Combine(app.DataPath, "Extensions");
        string? install = null;
        try
        {
            var profile = core.Profile;
            var installed = await profile.GetBrowserExtensionsAsync();
            if (!StillHere()) return;
            if (installed.Any(extension => extension.Id == id))
            {
                Status("This extension is already installed in the current profile.");
                return;
            }

            Status("Downloading extension…");
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(60));
            var package = await ExtensionStore.Fetch(id, app.Runtime.BrowserVersionString, timeout.Token);
            if (!StillHere()) return;
            install = await Task.Run(() => package.Unpack(directory), timeout.Token);
            var (name, access) = ExtensionStore.Manifest(install);
            if (!IsActive || !StillHere() || MessageBox.Show(this, $"Add {name}?\n\n{access}", "Search",
                MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes || !StillHere()) return;

            var extension = await profile.AddBrowserExtensionAsync(install);
            if (!string.Equals(extension.Id, id, StringComparison.Ordinal))
            {
                await extension.RemoveAsync();
                throw new InvalidDataException("WebView2 loaded the extension under a different ID.");
            }
            library.ExtensionFolders[id] = install;
            app.RegisterExtension(library, extension, install);
            install = null;
            if (StillHere()) Status(extension.Name + " installed.");
        }
        catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException or HttpRequestException or
            JsonException or InvalidOperationException or OperationCanceledException or COMException)
        {
            if (StillHere()) Status(error is OperationCanceledException ? "The extension download timed out." : error.Message);
        }
        finally
        {
            if (install is not null) ChromeExtensionPackage.RemoveInstall(directory, install);
            app.StoreInstalls.Remove(key);
        }
    }
}
