using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseDeveloperMode(App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback)
            throw new InvalidOperationException("Developer Mode tests require a loopback test profile.");

        var saved = (app.Prefs.DeveloperLocal, app.Prefs.DeveloperSites, app.Prefs.EnableDeveloperTools);
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        using var secondListener = new TcpListener(IPAddress.IPv6Loopback, 0);
        using var serverStop = CancellationTokenSource.CreateLinkedTokenSource(token);
        listener.Start();
        secondListener.Start();
        var server = Task.WhenAll(ServeDeveloperFixture(listener, serverStop.Token),
            ServeDeveloperFixture(secondListener, serverStop.Token));
        var local = new Uri($"http://127.0.0.1:{((IPEndPoint)listener.LocalEndpoint).Port}/devmode");
        var secondLocal = new Uri($"http://[::1]:{((IPEndPoint)secondListener.LocalEndpoint).Port}/devmode-other");
        var cacheWasOff = app.DeveloperMode.SkipsCache(local);
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 730 });
        try
        {
            app.Prefs.DeveloperLocal = false;
            app.Prefs.DeveloperSites = null;
            app.Prefs.EnableDeveloperTools = false;
            app.DeveloperMode.SetSkipsCache(false, local);
            var tab = window.OpenTab(local.AbsoluteUri);
            var page = window.GetPage(tab);
            await WaitFor(page, "/devmode", token);
            await Idle(window, token);
            Check(Bar(page) is null, "The local Developer Mode preference can turn off the bar.");
            var viewport = await page.Execute("window.devViewport = [innerWidth, innerHeight]");

            app.Prefs.DeveloperLocal = true;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(Bar(page) is not null && await page.Execute("[innerWidth, innerHeight]") == viewport &&
                await page.Execute("Boolean(window.devViewport)") == "true",
                "Showing the developer bar leaves the document and its viewport in place.");
            Check(!Tool(page, "Developer tools").IsEnabled && page.Core is
                { Settings.AreDevToolsEnabled: false, Settings.AreHostObjectsAllowed: false, Settings.AreBrowserAcceleratorKeysEnabled: false },
                "The bar honors the inspector preference and preserves the page's host protections.");

            await page.Execute("history.replaceState(null, '', '/devmode?work=1#view')");
            await WaitFor(page, "/devmode?work=1#view", token);
            Check(AutomationProperties.GetHelpText(Tool(page, "Copy full address")) == local + "?work=1#view",
                "The address control shows the whole committed URL after a same-document navigation.");

            var asset = await page.Execute("window.devFixtureAsset");
            await Reload(page, page.Reload);
            Check(await page.Execute("window.devFixtureAsset") == asset, "A normal reload reuses the fresh subresource.");
            await Reload(page, () => Click(Tool(page, "Reload ignoring cache")));
            var fresh = await page.Execute("window.devFixtureAsset");
            Check(fresh != asset && !app.DeveloperMode.SkipsCache(local), "One hard reload bypasses the cache.");
            Click(Tool(page, "Keep cache off for this site"));
            await Reload(page, page.Reload);
            var bypassed = await page.Execute("window.devFixtureAsset");
            Check(bypassed != fresh && app.DeveloperMode.SkipsCache(local), "The site's normal reload now bypasses the cache.");
            Click(Tool(page, "Cache off for this site's reloads"));
            await Reload(page, page.Reload);
            Check(await page.Execute("window.devFixtureAsset") == bypassed, "Turning off the cache choice restores normal reloads.");

            Click(Tool(page, "Turn off Developer Mode"));
            Check(Bar(page) is null && app.Prefs.DeveloperSites?.GetValueOrDefault("127.0.0.1") == false,
                "The close button remembers an opt-out for this host.");
            Check(window.Shortcuts.Any(shortcut => shortcut.Id == "view.developerMode" && shortcut.Key == Key.I &&
                shortcut.Modifiers == (ModifierKeys.Control | ModifierKeys.Alt | ModifierKeys.Shift)),
                "The Developer Mode command has a platform shortcut.");
            window.ExecuteCommand("view.developerMode");
            Check(Bar(page) is not null && app.Prefs.DeveloperSites is null,
                "The command restores the default choice for the current host.");

            window.ExecuteCommand("site");
            await Idle(window, token);
            var choice = VisualChildren(window).OfType<CheckBox>().Single(box => AutomationProperties.GetName(box) == "Developer Mode");
            Check(choice.IsChecked == true, "The site card reflects the current mode.");
            choice.IsChecked = false;
            Click(choice);
            Check(Bar(page) is null, "The site card can change the current site's Developer Mode.");

            page.Navigate(secondLocal);
            await WaitFor(page, "/devmode-other", token);
            Check(Bar(page) is not null, "A different loopback host does not inherit the previous site's opt-out.");
            page.Navigate(local);
            await WaitFor(page, "/devmode", token);
            Check(Bar(page) is null, "Returning to the opted-out host keeps its choice.");
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            (app.Prefs.DeveloperLocal, app.Prefs.DeveloperSites, app.Prefs.EnableDeveloperTools) = saved;
            app.DeveloperMode.SetSkipsCache(cacheWasOff, local);
            app.RefreshDeveloperModeBars();
            await serverStop.CancelAsync();
            try { await server; }
            catch (OperationCanceledException) when (serverStop.IsCancellationRequested) { }
        }

        static Border? Bar(TabPage page) => VisualChildren(page.View).OfType<Border>()
            .SingleOrDefault(border => border.Name == "DeveloperModeBar" && border.Visibility == Visibility.Visible);
        static Button Tool(TabPage page, string name) => VisualChildren(Bar(page)!).OfType<Button>()
            .Single(button => AutomationProperties.GetName(button) == name);
        static void Click(ButtonBase button) => button.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));

        async Task Reload(TabPage page, Action reload)
        {
            var core = page.Core!;
            var navigated = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            void Completed(object? sender, CoreWebView2NavigationCompletedEventArgs args) => navigated.TrySetResult(args.IsSuccess);
            core.NavigationCompleted += Completed;
            try
            {
                reload();
                Check(await navigated.Task.WaitAsync(token), "WebView2 should complete the reload.");
                await WaitFor(page, "/devmode?work=1#view", token);
            }
            finally { core.NavigationCompleted -= Completed; }
        }
    }

    private static async Task ServeDeveloperFixture(TcpListener listener, CancellationToken token)
    {
        var version = 0;
        var clients = new List<Task>();
        try
        {
            while (!token.IsCancellationRequested)
            {
                var client = await listener.AcceptTcpClientAsync(token).ConfigureAwait(false);
                clients.RemoveAll(task => task.IsCompletedSuccessfully);
                clients.Add(ServeClient(client));
            }
        }
        finally { await Task.WhenAll(clients).ConfigureAwait(false); }

        async Task ServeClient(TcpClient client)
        {
            using var connection = client;
            try
            {
                using var stream = connection.GetStream();
                using var request = new StreamReader(stream, Encoding.ASCII, leaveOpen: true);
                var line = await request.ReadLineAsync(token).ConfigureAwait(false);
                if (line?.StartsWith("GET ", StringComparison.Ordinal) != true) return;
                while (await request.ReadLineAsync(token).ConfigureAwait(false) is { Length: > 0 }) { }
                var asset = line.StartsWith("GET /devmode.js ", StringComparison.Ordinal);
                var body = Encoding.UTF8.GetBytes(asset ? $"window.devFixtureAsset = {Interlocked.Increment(ref version)};" : """
                    <!doctype html><meta charset="utf-8"><title>Developer Mode fixture</title>
                    <link rel="icon" href="data:,"><script src="/devmode.js"></script>
                    <main>Developer Mode fixture</main>
                    """);
                var type = asset ? "application/javascript" : "text/html";
                var cache = asset ? "max-age=3600" : "no-store";
                var headers = $"HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: {type}\r\n" +
                    $"Cache-Control: {cache}\r\nContent-Length: {body.Length}\r\n\r\n";
                await stream.WriteAsync(Encoding.ASCII.GetBytes(headers), token).ConfigureAwait(false);
                await stream.WriteAsync(body, token).ConfigureAwait(false);
            }
            catch (IOException) { }
        }
    }
}
