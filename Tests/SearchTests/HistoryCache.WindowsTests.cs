using System.Collections.Concurrent;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseHistoryCache(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Cache clearing uses disposable profiles and a loopback origin.");
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(45));
        token = limit.Token;
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        origin = $"http://127.0.0.1:{((IPEndPoint)listener.LocalEndpoint).Port}";
        var requests = new ConcurrentDictionary<string, int>(StringComparer.Ordinal);
        var server = ServeCacheFixture(listener, requests, token);
        var saved = (app.Prefs.UsesSpaces, app.Prefs.SaveHistory, app.Prefs.InstantMotion, app.Prefs.PrivateTabsInSeparateWindow);
        app.Prefs.UsesSpaces = app.Prefs.InstantMotion = true;
        app.Prefs.SaveHistory = app.Prefs.PrivateTabsInSeparateWindow = false;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var otherProfile = "Profile-" + Guid.NewGuid().ToString("N");
        var first = new Workspace { Profile = profile, Name = "Shared browsing data" };
        var apart = new Workspace { Profile = profile, Name = "Separate browsing data", SeparateSignIns = true };
        var other = new Workspace { Profile = otherProfile, Name = "Other profile" };
        var window = app.OpenWindow(new WindowSession { SpaceId = first.Id, Spaces = [first, apart] });
        var elsewhere = app.OpenWindow(new WindowSession { SpaceId = other.Id, Spaces = [other] });
        var visit = new Visit("Visit survives cache clearing", origin + "/earlier-visit", DateTimeOffset.UtcNow);
        var bookmark = new Bookmark("Bookmark survives cache clearing", origin + "/bookmark");
        window.Library.ImportHistory([visit]);
        window.Library.Bookmarks.Add(bookmark);
        try
        {
            var regular = await Seed(window, first, "shared");
            var separate = await Seed(window, apart, "separate");
            var unrelated = await Seed(elsewhere, other, "unrelated");
            var privatePage = await Seed(window, apart, "private", isPrivate: true);
            Check(regular.Core!.Profile.ProfileName == profile &&
                separate.Core!.Profile.ProfileName == apart.SignInStore(profile) &&
                unrelated.Core!.Profile.ProfileName == otherProfile &&
                privatePage.Core!.Profile.IsInPrivateModeEnabled, "Cache fixtures have distinct WebView2 profiles.");
            window.Select(separate.Tab);
            window.ShowClearHistory();
            await Idle(window, token);
            var historyScope = VisualChildren(window).OfType<ComboBox>().Single(box =>
                box.IsVisible && AutomationProperties.GetName(box) == "Clear history scope");
            historyScope.SelectedIndex = 2;
            var preferences = JsonSerializer.Serialize(app.Prefs);
            Invoke(window, "Clear cache");
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            timeout.CancelAfter(TimeSpan.FromSeconds(12));
            await Poll(() => VisualChildren(window).OfType<TextBlock>()
                .FirstOrDefault(text => text.IsVisible && text.Text == "Cache cleared."), timeout.Token,
                "The History Cache action did not finish.");

            await CheckStorage(regular, "shared", hasCache: false);
            await CheckStorage(separate, "separate", hasCache: false);
            await CheckStorage(unrelated, "unrelated", hasCache: true);
            await CheckStorage(privatePage, "private", hasCache: true);
            Check(window.Library.History.SequenceEqual([visit]) && window.Library.Bookmarks.SequenceEqual([bookmark]),
                "Clearing caches leaves profile history and bookmarks in place.");
            Check(JsonSerializer.Serialize(app.Prefs) == preferences, "Clearing caches leaves preferences in place.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            if (!elsewhere.IsClosed) elsewhere.CloseRequested();
            app.ClearHistory(profile);
            app.ClearHistory(otherProfile);
            (app.Prefs.UsesSpaces, app.Prefs.SaveHistory, app.Prefs.InstantMotion, app.Prefs.PrivateTabsInSeparateWindow) = saved;
            limit.Cancel();
            await server;
        }

        async Task<TabPage> Seed(BrowserWindow owner, Workspace space, string name, bool isPrivate = false)
        {
            owner.ChangeSpace(space);
            var path = $"/history-cache/{name}/";
            var page = owner.GetPage(owner.OpenTab(origin + path, isPrivate: isPrivate));
            await WaitFor(page, path, token);
            Check(requests.ContainsKey(path), $"WebView2 reached the loopback cache fixture for {name}.");
            await SeedStorage(page, name);
            await CheckStorage(page, name, hasCache: true);
            return page;
        }

        async Task SeedStorage(TabPage page, string value)
        {
            var quoted = JsonSerializer.Serialize(value);
            await Evaluate(page, $$"""
                (async () => {
                    document.cookie = 'cacheFixture=' + {{quoted}} + '; path=/';
                    localStorage.setItem('cacheFixture', {{quoted}});
                    await indexedValue({{quoted}});
                    const cache = await caches.open('search-cache-fixture');
                    await cache.put(new URL('worker-copy', location.href), new Response({{quoted}}));
                    await navigator.serviceWorker.register('worker.js');
                    await navigator.serviceWorker.ready;
                    if (!navigator.serviceWorker.controller) {
                        await new Promise(resolve => navigator.serviceWorker.addEventListener('controllerchange', resolve, {once: true}));
                    }
                    await (await fetch('http-copy')).text();
                    return true;
                })()
                """);
        }

        async Task CheckStorage(TabPage page, string value, bool hasCache)
        {
            var state = await Evaluate(page, """
                (async () => ({
                    cookie: document.cookie.split('; ').find(item => item.startsWith('cacheFixture=')) ?? '',
                    storage: localStorage.getItem('cacheFixture'),
                    indexed: await indexedValue(),
                    cached: (await caches.keys()).includes('search-cache-fixture'),
                    worker: (await navigator.serviceWorker.getRegistration())?.active?.scriptURL,
                    workerCopy: await (await fetch('worker-copy')).text(),
                    httpCopy: await (await fetch('http-copy')).text()
                }))()
                """);
            Check(state.GetProperty("cookie").GetString() == "cacheFixture=" + value &&
                state.GetProperty("storage").GetString() == value && state.GetProperty("indexed").GetString() == value,
                $"Cache clearing preserves cookies, localStorage and IndexedDB for {value}.");
            var basePath = $"/history-cache/{value}/";
            Check(state.GetProperty("worker").GetString() == origin + basePath + "worker.js",
                $"The original active service worker remains registered for {value}.");
            Check(state.GetProperty("cached").GetBoolean() == hasCache &&
                state.GetProperty("workerCopy").GetString() == (hasCache ? value : "origin copy") &&
                requests.GetValueOrDefault(basePath + "worker-copy") == (hasCache ? 0 : 1),
                $"The service worker uses CacheStorage or fetches from the origin as expected for {value}.");
            var version = hasCache ? 1 : 2;
            Check(state.GetProperty("httpCopy").GetString() == $"HTTP copy {version}" &&
                requests.GetValueOrDefault(basePath + "http-copy") == version,
                $"The real HTTP cache has the expected state for {value}: {state.GetProperty("httpCopy")}.");
        }

        async Task<JsonElement> Evaluate(TabPage page, string expression)
        {
            expression = """
                async function indexedValue(value) {
                    const database = await new Promise((resolve, reject) => {
                        const open = indexedDB.open('search-cache-fixture', 1);
                        open.onupgradeneeded = () => open.result.createObjectStore('fixture');
                        open.onsuccess = () => resolve(open.result);
                        open.onerror = () => reject(open.error);
                    });
                    try {
                        return await new Promise((resolve, reject) => {
                            const transaction = database.transaction('fixture', value === undefined ? 'readonly' : 'readwrite');
                            const store = transaction.objectStore('fixture');
                            const request = value === undefined ? store.get('marker') : store.put(value, 'marker');
                            transaction.oncomplete = () => resolve(request.result ?? null);
                            transaction.onabort = () => reject(transaction.error);
                        });
                    } finally {
                        database.close();
                    }
                }
                """ + "\n" + expression;
            var raw = await page.Core!.CallDevToolsProtocolMethodAsync("Runtime.evaluate",
                JsonSerializer.Serialize(new { expression, awaitPromise = true, returnByValue = true })).WaitAsync(token);
            using var reply = JsonDocument.Parse(raw);
            Check(!reply.RootElement.TryGetProperty("exceptionDetails", out _), "Cache fixture JS completed: " + raw);
            return reply.RootElement.GetProperty("result").GetProperty("value").Clone();
        }
    }

    private static async Task ServeCacheFixture(TcpListener listener, ConcurrentDictionary<string, int> requests, CancellationToken token)
    {
        var clients = new List<Task>();
        try
        {
            while (!token.IsCancellationRequested)
            {
                var client = await listener.AcceptTcpClientAsync(token).ConfigureAwait(false);
                clients.Add(Respond(client));
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        await Task.WhenAll(clients).ConfigureAwait(false);

        async Task Respond(TcpClient client)
        {
            using (client)
            {
                try
                {
                    var stream = client.GetStream();
                    using var reader = new StreamReader(stream, Encoding.ASCII, leaveOpen: true);
                    var line = await reader.ReadLineAsync(token).ConfigureAwait(false);
                    if (line?.Split(' ') is not ["GET", var path, _]) return;
                    while (await reader.ReadLineAsync(token).ConfigureAwait(false) is { Length: > 0 }) { }
                    var count = requests.AddOrUpdate(path, 1, (_, previous) => previous + 1);
                    var (content, type, cache) = path.Split('/').Last() switch
                    {
                        "http-copy" => ($"HTTP copy {count}", "text/plain", "public, max-age=3600"),
                        "worker-copy" => ("origin copy", "text/plain", "no-store"),
                        "worker.js" => ("""
                            self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
                            self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
                            self.addEventListener('fetch', event => {
                                if (new URL(event.request.url).pathname.endsWith('/worker-copy')) {
                                    event.respondWith(caches.match(event.request).then(copy => copy || fetch(event.request)));
                                }
                            });
                            """, "application/javascript", "no-store"),
                        _ => ("<!doctype html><title>History cache fixture</title>", "text/html", "no-store")
                    };
                    var bytes = Encoding.UTF8.GetBytes(content);
                    var header = $"HTTP/1.1 200 OK\r\nCache-Control: {cache}\r\nContent-Type: {type}\r\nContent-Length: {bytes.Length}\r\nConnection: close\r\n\r\n";
                    await stream.WriteAsync(Encoding.ASCII.GetBytes(header), token).ConfigureAwait(false);
                    await stream.WriteAsync(bytes, token).ConfigureAwait(false);
                }
                catch (OperationCanceledException) when (token.IsCancellationRequested) { }
                catch (IOException) { }
            }
        }
    }
}
