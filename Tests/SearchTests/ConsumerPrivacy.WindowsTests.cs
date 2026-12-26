using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseConsumerPrivacy(App app, CancellationToken token)
    {
        if (!app.IsTest) throw new InvalidOperationException("Privacy tests require the test profile.");
        CheckPrivacyNavigationPolicy();

        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(60));
        token = limit.Token;
        var retryReady = false;
        var tlsAttempts = 0;
        var aliases = Environment.GetEnvironmentVariable("SEARCH_PRIVACY_LOOPBACK_ALIASES") == "1";
        var serving = ServePrivacyRequests(listener, () => Volatile.Read(ref retryReady),
            aliases ? () => Interlocked.Increment(ref tlsAttempts) : null, token);
        var origin = $"http://127.0.0.1:{((IPEndPoint)listener.LocalEndpoint).Port}";
        var prefs = app.Prefs;
        var saved = (prefs.GlobalPrivacyControl, prefs.StripTracking, prefs.TriesHTTPSFirst, prefs.PrivateTabsInSeparateWindow,
            prefs.AskToSaveDownloads, prefs.DownloadFolder);
        var downloads = Directory.CreateDirectory(Path.Combine(app.DataPath, "privacy-downloads")).FullName;
        prefs.DownloadFolder = downloads;
        prefs.AskToSaveDownloads = false;
        prefs.GlobalPrivacyControl = prefs.StripTracking = prefs.TriesHTTPSFirst = true;
        prefs.PrivateTabsInSeparateWindow = false;
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 730, Spaces = [space], SpaceId = space.Id }, show: false);
        window.ShowActivated = false;
        window.Show();
        const string query = "?fbclid=before&amp;keep=1&amp;utm_source=campaign";
        const string cleaned = "?keep=1&utm_source=campaign";
        const string decorated = "?fbclid=before&keep=1&utm_source=campaign";
        try
        {
            var tab = window.OpenTab(origin + "/privacy-start" + decorated + "#section");
            var page = window.GetPage(tab);
            try { await WaitFor(page, "/privacy-start" + cleaned + "#section", token); }
            catch (OperationCanceledException error)
            {
                throw new InvalidOperationException($"Privacy fixture timed out opening {page.Core?.Source} (loading: {page.Loading}).", error);
            }
            Check(await page.Execute("privacyRequest.target === " + JsonSerializer.Serialize("/privacy-start" + cleaned)) == "true",
                "The first browser-issued request strips click IDs, retains campaign fields, and keeps loopback on HTTP.");
            await Signal(page, enabled: true);
            await FrameSignal(enabled: true);
            await WorkerSignals(page, "on", enabled: true);
            await DownloadSignal(page, "on", enabled: true);

            await page.Execute($$"""
                document.body.innerHTML = '<a href="/privacy-link{{query}}#section" style="position:fixed;inset:0">Follow link</a>';
                """);
            await CheckCleanLinkMenu(page);
            await ClickPrivacyLink(page);
            await WaitFor(page, "/privacy-link" + cleaned + "#section", token);
            Check(await page.Execute("privacyRequest.target === " + JsonSerializer.Serialize("/privacy-link" + cleaned)) == "true" &&
                await page.Execute("new URL(document.referrer).pathname") == "\"/privacy-start\"",
                "A clicked link arrives at the cleaned URL with its native referrer.");
            page.Back();
            await WaitFor(page, "/privacy-start" + cleaned + "#section", token);

            await page.Execute($$"""
                const form = document.createElement('form');
                form.action = '/privacy-post{{decorated}}';
                form.method = 'post';
                const field = document.createElement('input');
                field.name = 'message';
                field.value = 'hello';
                form.append(field);
                document.body.append(form);
                form.submit();
                """);
            await WaitFor(page, "/privacy-post" + decorated, token);
            Check(await page.Execute("privacyRequest.method === 'POST' && privacyRequest.body === 'message=hello'") == "true",
                "A page's POST keeps its method, body, and address.");

            page.Navigate(new Uri(origin + "/privacy-redirect"));
            await WaitFor(page, "/privacy-redirected" + cleaned, token);
            Check(await page.Execute("privacyRequest.target === " + JsonSerializer.Serialize("/privacy-redirected" + cleaned)) == "true",
                "An HTTP redirect reaches its destination without the ad-click identifier.");

            prefs.GlobalPrivacyControl = prefs.StripTracking = prefs.TriesHTTPSFirst = false;
            window.RefreshPreferences();
            await page.UpdateDocumentScript().WaitAsync(token);
            page.Navigate(new Uri(origin + "/privacy-off" + decorated));
            await WaitFor(page, "/privacy-off" + decorated, token);
            await Signal(page, enabled: false);
            await FrameSignal(enabled: false);
            await WorkerSignals(page, "off", enabled: false);
            await DownloadSignal(page, "off", enabled: false);

            var retryPath = origin + "/privacy-download-retry";
            page.Navigate(new Uri(retryPath));
            var failed = await Poll(() => app.Fetches.Listed(window.CurrentProfile).FirstOrDefault(item =>
                item.Record.Url == retryPath && item.CanRetry), token, "The truncated download did not become retryable.");
            prefs.GlobalPrivacyControl = true;
            Volatile.Write(ref retryReady, true);
            await app.Fetches.Retry(window, failed, Path.Combine(downloads, "retry.txt")).WaitAsync(token);
            await CheckDownload(retryPath, enabled: true);
            prefs.GlobalPrivacyControl = false;

            window.ShowWebPanel(tab);
            var panelCore = await WaitPanel("/privacy-off" + decorated);
            Check(await panelCore.ExecuteScriptAsync("privacyRequest.gpc === '' && privacyOnLoad === false") == "true",
                "A website panel obeys the disabled GPC preference.");
            prefs.GlobalPrivacyControl = prefs.StripTracking = true;
            window.RefreshPreferences();
            await Idle(window, token);
            await panelCore.ExecuteScriptAsync("location.href = '/privacy-panel" + decorated + "'");
            panelCore = await WaitPanel("/privacy-panel" + cleaned);
            Check(await panelCore.ExecuteScriptAsync("privacyRequest.gpc === '1' && privacyOnLoad === true") == "true",
                "An open website panel takes the updated privacy preferences on its next navigation.");
            prefs.GlobalPrivacyControl = prefs.StripTracking = false;

            var privateTab = window.OpenTab(origin + "/privacy-private" + decorated, isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await WaitFor(privatePage, "/privacy-private" + cleaned, token);
            await Signal(privatePage, enabled: true);
            await WorkerSignals(privatePage, "private", enabled: true);

            if (aliases)
            {
                // The focused runner maps search-privacy.invalid to this listener and blocks other names.
                var port = ((IPEndPoint)listener.LocalEndpoint).Port;
                var http = $"http://search-privacy.invalid:{port}";
                window.Select(tab, focus: false);
                var core = page.Core!;
                var completed = new List<string>();
                core.NavigationCompleted += (_, args) => completed.Add($"{core.Source} {args.WebErrorStatus}");
                prefs.TriesHTTPSFirst = true;
                page.Navigate(new Uri(http + "/privacy-fallback" + decorated));
                await WaitForHTTP("/privacy-fallback" + decorated);
                Check(core.Source == http + "/privacy-fallback" + decorated && Volatile.Read(ref tlsAttempts) > 0,
                    "HTTPS-first tries TLS before opening the original HTTP URL on the same port.");
                var prior = Volatile.Read(ref tlsAttempts);
                await page.Execute("location.href = '/privacy-script-upgrade'");
                await WaitForHTTP("/privacy-script-upgrade");
                Check(Volatile.Read(ref tlsAttempts) > prior, "HTTPS-first covers a script-triggered top-level HTTP navigation.");
                var explicitHTTPS = $"https://search-privacy.invalid:{port}/privacy-explicit-https";
                page.Navigate(new Uri(explicitHTTPS));
                await WaitFor(page, "/privacy-explicit-https", token);
                Check(core.Source == explicitHTTPS && await page.Execute("typeof privacyRequest") == "\"undefined\"",
                    "An explicitly requested HTTPS URL keeps its error instead of retrying over HTTP.");
                prior = Volatile.Read(ref tlsAttempts);
                prefs.TriesHTTPSFirst = false;
                page.Navigate(new Uri(http + "/privacy-no-upgrade"));
                await WaitFor(page, "/privacy-no-upgrade", token);
                Check(core.Source == http + "/privacy-no-upgrade" && prior == Volatile.Read(ref tlsAttempts),
                    "Disabling HTTPS-first leaves subsequent explicit HTTP addresses as asked.");

                async Task WaitForHTTP(string path)
                {
                    using var attempt = CancellationTokenSource.CreateLinkedTokenSource(token);
                    attempt.CancelAfter(TimeSpan.FromSeconds(8));
                    try
                    {
                        await WaitForDocumentCheck(page, "location.protocol === 'http:' && " +
                            "window.privacyRequest?.target === " + JsonSerializer.Serialize(path),
                            "The HTTP-only host did not load.", attempt.Token);
                    }
                    catch (InvalidOperationException error)
                    {
                        throw new InvalidOperationException($"Expected HTTP fallback for {path} after {tlsAttempts} TLS attempts. " +
                            string.Join(", ", completed), error);
                    }
                }
            }

            async Task WorkerSignals(TabPage checkedPage, string phase, bool enabled)
            {
                var header = enabled ? "1" : "";
                await checkedPage.Execute($$"""
                    window.privacyWorkers = {};
                    (async () => {
                        const worker = new SharedWorker('/privacy-shared-worker?{{phase}}');
                        worker.port.onmessage = event => {
                            privacyWorkers.shared = event.data;
                            worker.port.close();
                        };
                        worker.port.postMessage('/privacy-resource?shared-{{phase}}');
                    })().catch(error => privacyWorkers.sharedError = String(error));
                    (async () => {
                        const registration = await navigator.serviceWorker.register('/privacy-service-worker?{{phase}}',
                            { scope: '/privacy-worker-scope/{{phase}}/' });
                        const worker = registration.installing || registration.waiting || registration.active;
                        if (worker.state !== 'activated') await new Promise(resolve => worker.addEventListener('statechange',
                            () => { if (worker.state === 'activated') resolve(); }));
                        const channel = new MessageChannel();
                        channel.port1.onmessage = event => {
                            privacyWorkers.service = event.data;
                            channel.port1.close();
                            registration.unregister();
                        };
                        worker.postMessage('/privacy-resource?service-{{phase}}', [channel.port2]);
                    })().catch(error => privacyWorkers.serviceError = String(error));
                    """);
                try
                {
                    await WaitForDocumentCheck(checkedPage, $$"""
                        privacyWorkers.shared?.script === '{{header}}' && privacyWorkers.shared?.fetch === '{{header}}' &&
                        privacyWorkers.service?.script === '{{header}}' && privacyWorkers.service?.fetch === '{{header}}'
                        """, $"Shared and service worker scripts and fetches send the expected GPC header ({phase}).", token);
                }
                catch (InvalidOperationException failure)
                {
                    throw new InvalidOperationException(failure.Message + " " + await checkedPage.Execute("privacyWorkers"), failure);
                }
            }

            async Task DownloadSignal(TabPage checkedPage, string phase, bool enabled)
            {
                var target = origin + "/privacy-download-" + phase;
                checkedPage.Navigate(new Uri(target));
                await CheckDownload(target, enabled);
            }

            async Task ClickPrivacyLink(TabPage checkedPage, string button = "left")
            {
                foreach (var type in new[] { "mousePressed", "mouseReleased" })
                    await checkedPage.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                        JsonSerializer.Serialize(new { type, x = 20, y = 20, button, clickCount = 1 })).WaitAsync(token);
            }

            async Task CheckCleanLinkMenu(TabPage checkedPage)
            {
                var menu = new TaskCompletionSource<string[]>(TaskCreationOptions.RunContinuationsAsynchronously);
                var core = checkedPage.Core!;
                EventHandler<CoreWebView2ContextMenuRequestedEventArgs> requested = (_, args) =>
                {
                    args.Handled = true;
                    menu.TrySetResult(args.MenuItems.Select(item => item.Label).ToArray());
                };
                core.ContextMenuRequested += requested;
                try
                {
                    await ClickPrivacyLink(checkedPage, "right");
                    var entries = await menu.Task.WaitAsync(token);
                    Check(entries.Contains("Copy Clean Link"), "A page link offers Copy Clean Link in WebView2's own menu.");
                }
                finally { core.ContextMenuRequested -= requested; }
            }

            async Task CheckDownload(string target, bool enabled)
            {
                var item = await Poll(() => window.Library.Downloads.FirstOrDefault(item => item.Url == target), token,
                    $"The privacy download did not complete ({target}).");
                Check(await File.ReadAllTextAsync(item.Path, token) == (enabled ? "gpc=1" : "gpc="),
                    $"The download request sends the expected GPC header ({target}).");
            }

            async Task FrameSignal(bool enabled)
            {
                var header = enabled ? "1" : "";
                var onLoad = enabled ? "true" : "false";
                await page.Execute($$"""
                    const frame = document.createElement('iframe');
                    frame.id = 'privacy-frame';
                    frame.src = '/privacy-frame{{decorated}}';
                    document.body.append(frame);
                    """);
                try
                {
                    await WaitForDocumentCheck(page, $$"""
                        (() => {
                            const frame = document.getElementById('privacy-frame')?.contentWindow;
                            return frame?.privacyRequest?.target === '/privacy-frame{{decorated}}' &&
                                frame.privacyRequest.gpc === '{{header}}' && frame.privacyOnLoad === {{onLoad}};
                        })()
                        """, $"A subframe keeps its address and matches the GPC preference ({enabled}).", token);
                }
                catch (InvalidOperationException failure)
                {
                    var details = await page.Execute("""
                        (() => {
                            const frame = document.getElementById('privacy-frame')?.contentWindow;
                            return [frame?.location.href, frame?.privacyRequest, frame?.privacyOnLoad];
                        })()
                        """);
                    throw new InvalidOperationException(failure.Message + " " + details, failure);
                }
            }

            async Task Signal(TabPage checkedPage, bool enabled)
            {
                var header = enabled ? "1" : "";
                var onLoad = enabled ? "true" : "false";
                Check(await checkedPage.Execute($"privacyOnLoad === {onLoad} && privacyRequest.gpc === '{header}'") == "true",
                    "The first inline script and the main document request agree on GPC.");
                await checkedPage.Execute("""
                    window.privacyFetch = null;
                    fetch('/privacy-resource').then(response => response.text()).then(value => window.privacyFetch = value);
                    """);
                await WaitForDocumentCheck(checkedPage, $"window.privacyFetch === '{header}'",
                    "A same-origin fetch sends the expected GPC header.", token);
            }

            async Task<CoreWebView2> WaitPanel(string target)
            {
                while (true)
                {
                    var panel = VisualChildren(window).OfType<WebView2CompositionControl>()
                        .FirstOrDefault(view => System.Windows.Automation.AutomationProperties.GetName(view) == "Side panel website");
                    if (panel?.CoreWebView2 is { } core && core.Source == origin + target &&
                        await core.ExecuteScriptAsync("typeof privacyRequest === 'object'").WaitAsync(token) == "true") return core;
                    await Task.Delay(35, token);
                }
            }
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            app.Fetches.ForgetFolder(space.Id);
            (prefs.GlobalPrivacyControl, prefs.StripTracking, prefs.TriesHTTPSFirst, prefs.PrivateTabsInSeparateWindow,
                prefs.AskToSaveDownloads, prefs.DownloadFolder) = saved;
            await limit.CancelAsync();
            try { await serving; }
            catch (OperationCanceledException) { }
        }
    }

    private static void CheckPrivacyNavigationPolicy()
    {
        var prefs = new Preferences();
        Check(prefs.GlobalPrivacyControl && prefs.StripTracking && prefs.TriesHTTPSFirst, "All three privacy preferences default on.");
        var decorated = new Uri("http://search.invalid:8123/landing?%66bclid=1&UTM_Source=campaign&gclid=2&keep=a%2Bb#section");
        var clean = new Uri("http://search.invalid:8123/landing?UTM_Source=campaign&keep=a%2Bb#section");
        var secure = new Uri("https://search.invalid:8123/landing?UTM_Source=campaign&keep=a%2Bb#section");
        var policy = new PrivacyNavigation();
        Check(policy.Prepare(decorated, prefs).AbsoluteUri == secure.AbsoluteUri,
            "HTTPS-first preserves the port, fragment and the spelling of surviving query fields.");
        policy.Starting(secure, 1, redirected: false, newDocument: true);
        Check(policy.Complete(2, secure, 0, NavigationFailure.Refused) == null &&
            policy.Complete(1, secure, 0, NavigationFailure.Refused)?.AbsoluteUri == clean.AbsoluteUri &&
            policy.Complete(1, secure, 0, NavigationFailure.Refused) == null,
            "A refused upgrade retries its own cleaned HTTP address once.");
        policy.Prepare(decorated, prefs);
        policy.Starting(secure, 3, redirected: false, newDocument: true);
        policy.CertificateError(secure);
        Check(policy.Complete(3, secure, 0, NavigationFailure.Refused) == null, "A certificate failure precludes fallback.");
        policy.Prepare(secure, prefs);
        policy.Starting(secure, 4, redirected: false, newDocument: true);
        Check(policy.Complete(4, secure, 0, NavigationFailure.TLSProtocol) == null,
            "Explicit HTTPS stays HTTPS after a TLS protocol failure.");
        policy.Prepare(secure, prefs, guessed: true);
        policy.Starting(secure, 6, redirected: false, newDocument: true);
        Check(policy.Complete(6, secure, 0, NavigationFailure.TLSProtocol)?.AbsoluteUri == clean.AbsoluteUri,
            "A guessed address can retry after a confirmed TLS protocol failure.");
        policy.Prepare(decorated, prefs);
        policy.Starting(secure, 5, redirected: false, newDocument: true);
        var other = new Uri(secure, "/redirected");
        policy.Starting(other, 5, redirected: true, newDocument: true);
        Check(policy.Complete(5, other, 0, NavigationFailure.Refused) == null, "An HTTPS server redirect discards the original fallback.");
        Check(policy.Prepare(CaptivePortal.LoginPage, prefs) == CaptivePortal.LoginPage &&
            policy.Prepare(new Uri("http://dev.localhost:8123/"), prefs).Scheme == "http",
            "Captive-portal and local addresses use the requested scheme.");
        prefs.TriesHTTPSFirst = prefs.StripTracking = false;
        Check(policy.Prepare(decorated, prefs) == decorated &&
            policy.Prepare(decorated, prefs, privateBrowsing: true).AbsoluteUri == clean.AbsoluteUri,
            "The toggles preserve the requested URL with both off, while private browsing still strips click IDs.");
    }

    private static async Task ServePrivacyRequests(TcpListener listener, Func<bool> retryReady, Action? observeTls, CancellationToken token)
    {
        var requests = new List<Task>();
        try
        {
            while (!token.IsCancellationRequested)
            {
                var client = await listener.AcceptTcpClientAsync(token).ConfigureAwait(false);
                requests.RemoveAll(task => task.IsCompletedSuccessfully);
                requests.Add(ServePrivacyRequest(client, retryReady, observeTls, token));
            }
        }
        finally { await Task.WhenAll(requests).ConfigureAwait(false); }
    }

    private static async Task ServePrivacyRequest(TcpClient client, Func<bool> retryReady, Action? observeTls, CancellationToken token)
    {
        using (client)
        {
            try
            {
                using var stream = client.GetStream();
                if (observeTls != null)
                {
                    var first = new byte[1];
                    if (await client.Client.ReceiveAsync(first, SocketFlags.Peek, token).ConfigureAwait(false) == 0) return;
                    if (first[0] == 0x16)
                    {
                        observeTls();
                        var tlsHeader = new byte[5];
                        await stream.ReadExactlyAsync(tlsHeader, token).ConfigureAwait(false);
                        var recordLength = (tlsHeader[3] << 8) | tlsHeader[4];
                        await stream.ReadExactlyAsync(new byte[recordLength], token).ConfigureAwait(false);
                        await stream.WriteAsync("HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"u8.ToArray(), token)
                            .ConfigureAwait(false);
                        return;
                    }
                }
                using var reader = new StreamReader(stream, Encoding.ASCII, leaveOpen: true);
                if (await reader.ReadLineAsync(token).ConfigureAwait(false) is not { } request) return;
                var fields = request.Split(' ', 3);
                if (fields.Length != 3) return;
                var signals = new List<string>();
                var length = 0;
                while (await reader.ReadLineAsync(token).ConfigureAwait(false) is { Length: > 0 } header)
                {
                    if (header.StartsWith("Sec-GPC:", StringComparison.OrdinalIgnoreCase)) signals.Add(header[8..].Trim());
                    if (header.StartsWith("Content-Length:", StringComparison.OrdinalIgnoreCase))
                        int.TryParse(header["Content-Length:".Length..], out length);
                }
                var body = new char[length];
                if (length > 0) await reader.ReadBlockAsync(body, token).ConfigureAwait(false);
                var gpc = string.Join(",", signals);
                var target = fields[1];
                var info = JsonSerializer.Serialize(new { target, method = fields[0], body = new string(body), gpc });
                var route = target.Split('?', 2)[0];
                if (route == "/privacy-redirect")
                {
                    var redirect = "HTTP/1.1 302 Found\r\n" +
                        "Location: /privacy-redirected?fbclid=before&keep=1&utm_source=campaign\r\n" +
                        "Content-Length: 0\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n";
                    await stream.WriteAsync(Encoding.ASCII.GetBytes(redirect), token)
                        .ConfigureAwait(false);
                    return;
                }
                var type = "text/plain";
                var attachment = "";
                string content;
                switch (route)
                {
                    case "/privacy-resource":
                        content = gpc;
                        break;
                    case "/privacy-shared-worker":
                    case "/privacy-service-worker":
                        type = "text/javascript";
                        content = $$"""
                            async function report(url, port) {
                                const response = await fetch(url);
                                port.postMessage({script: '{{gpc}}', fetch: await response.text(),
                                    navigator: navigator.globalPrivacyControl ?? null});
                            }
                            self.onconnect = event => {
                                const port = event.ports[0];
                                port.onmessage = message => report(message.data, port);
                            };
                            self.onmessage = event => event.waitUntil(report(event.data, event.ports[0]));
                            """;
                        break;
                    case "/privacy-download-on":
                    case "/privacy-download-off":
                    case "/privacy-download-retry":
                        attachment = $"Content-Disposition: attachment; filename={route[1..]}.txt\r\n";
                        content = "gpc=" + gpc;
                        break;
                    default:
                        type = "text/html";
                        content = "<!doctype html><meta charset=utf-8><title>Privacy fixture</title><script>" +
                            $"window.privacyRequest = {info}; window.privacyOnLoad = navigator.globalPrivacyControl === true;" +
                            "</script><body>Privacy fixture</body>";
                        break;
                }
                var bytes = Encoding.UTF8.GetBytes(content);
                var advertisedLength = route == "/privacy-download-retry" && !retryReady() ? bytes.Length + 65536 : bytes.Length;
                var headers = Encoding.ASCII.GetBytes($"HTTP/1.1 200 OK\r\nContent-Type: {type}\r\n" +
                    $"{attachment}Content-Length: {advertisedLength}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n");
                await stream.WriteAsync(headers, token).ConfigureAwait(false);
                await stream.WriteAsync(bytes, token).ConfigureAwait(false);
            }
            catch (Exception error) when (error is IOException or SocketException) { }
        }
    }
}
