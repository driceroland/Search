using System.Text.Json;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseHistoryCache(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Cache clearing uses disposable profiles and a loopback origin.");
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
        app.Library(profile).ImportHistory([visit]);
        try
        {
            var regular = await Seed(window, first, "shared");
            var separate = await Seed(window, apart, "separate");
            var unrelated = await Seed(elsewhere, other, "unrelated");
            var privateTab = window.OpenTab(origin + "/cache-test-private", isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await WaitFor(privatePage, "/cache-test-private", token);
            await SeedStorage(privatePage, "private");
            window.Select(separate.Tab);
            window.ShowClearHistory();
            await Idle(window, token);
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
            Check(window.Library.History.SequenceEqual([visit]), "Clearing caches leaves profile history in place.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            if (!elsewhere.IsClosed) elsewhere.CloseRequested();
            app.ClearHistory(profile);
            app.ClearHistory(otherProfile);
            (app.Prefs.UsesSpaces, app.Prefs.SaveHistory, app.Prefs.InstantMotion, app.Prefs.PrivateTabsInSeparateWindow) = saved;
        }

        async Task<TabPage> Seed(BrowserWindow owner, Workspace space, string name)
        {
            owner.ChangeSpace(space);
            var path = "/cache-test-" + name;
            var page = owner.GetPage(owner.OpenTab(origin + path));
            await WaitFor(page, path, token);
            await SeedStorage(page, name);
            return page;
        }

        async Task SeedStorage(TabPage page, string value)
        {
            var quoted = JsonSerializer.Serialize(value);
            await Evaluate(page, $$"""
                (async () => {
                    document.cookie = 'cacheFixture=' + {{quoted}} + '; path=/';
                    localStorage.setItem('cacheFixture', {{quoted}});
                    const cache = await caches.open('search-cache-fixture');
                    await cache.put('/cache-fixture-value', new Response({{quoted}}));
                    return true;
                })()
                """);
            await CheckStorage(page, value, hasCache: true);
        }

        async Task CheckStorage(TabPage page, string value, bool hasCache)
        {
            var state = await Evaluate(page, """
                (async () => ({
                    cookie: document.cookie.split('; ').find(item => item.startsWith('cacheFixture=')) ?? '',
                    storage: localStorage.getItem('cacheFixture'),
                    cached: (await caches.keys()).includes('search-cache-fixture')
                }))()
                """);
            Check(state.GetProperty("cookie").GetString() == "cacheFixture=" + value &&
                state.GetProperty("storage").GetString() == value && state.GetProperty("cached").GetBoolean() == hasCache,
                $"CacheStorage and sign-in state have the expected scope for {value}.");
        }

        async Task<JsonElement> Evaluate(TabPage page, string expression)
        {
            var raw = await page.Core!.CallDevToolsProtocolMethodAsync("Runtime.evaluate",
                JsonSerializer.Serialize(new { expression, awaitPromise = true, returnByValue = true })).WaitAsync(token);
            using var reply = JsonDocument.Parse(raw);
            Check(!reply.RootElement.TryGetProperty("exceptionDetails", out _), "Cache fixture JS completed: " + raw);
            return reply.RootElement.GetProperty("result").GetProperty("value").Clone();
        }
    }
}
