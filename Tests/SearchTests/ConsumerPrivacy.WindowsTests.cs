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
        limit.CancelAfter(TimeSpan.FromSeconds(45));
        token = limit.Token;
        var serving = ServePrivacyRequests(listener, token);
        var origin = $"http://127.0.0.1:{((IPEndPoint)listener.LocalEndpoint).Port}";
        var prefs = app.Prefs;
        var saved = (prefs.GlobalPrivacyControl, prefs.StripTracking, prefs.TriesHTTPSFirst, prefs.PrivateTabsInSeparateWindow);
        prefs.GlobalPrivacyControl = prefs.StripTracking = prefs.TriesHTTPSFirst = true;
        prefs.PrivateTabsInSeparateWindow = false;
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 730 });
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

            await page.Execute($$"""
                document.body.innerHTML = '<a href="/privacy-link{{query}}#section" style="position:fixed;inset:0">Follow link</a>';
                """);
            foreach (var type in new[] { "mousePressed", "mouseReleased" })
                await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    JsonSerializer.Serialize(new { type, x = 20, y = 20, button = "left", clickCount = 1 })).WaitAsync(token);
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

            prefs.GlobalPrivacyControl = prefs.StripTracking = prefs.TriesHTTPSFirst = false;
            window.RefreshPreferences();
            await page.UpdateDocumentScript().WaitAsync(token);
            page.Navigate(new Uri(origin + "/privacy-off" + decorated));
            await WaitFor(page, "/privacy-off" + decorated, token);
            await Signal(page, enabled: false);
            await FrameSignal(enabled: false);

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
            (prefs.GlobalPrivacyControl, prefs.StripTracking, prefs.TriesHTTPSFirst, prefs.PrivateTabsInSeparateWindow) = saved;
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
        policy.Starting(secure, 1, redirected: false, userInitiated: true, newDocument: true);
        Check(policy.Complete(2, secure, 0, NavigationFailure.Refused) == null &&
            policy.Complete(1, secure, 0, NavigationFailure.Refused)?.AbsoluteUri == clean.AbsoluteUri &&
            policy.Complete(1, secure, 0, NavigationFailure.Refused) == null,
            "A refused upgrade retries its own cleaned HTTP address once.");
        policy.Prepare(decorated, prefs);
        policy.Starting(secure, 3, redirected: false, userInitiated: true, newDocument: true);
        policy.CertificateError(secure);
        Check(policy.Complete(3, secure, 0, NavigationFailure.Refused) == null, "A certificate failure precludes fallback.");
        policy.Prepare(secure, prefs);
        policy.Starting(secure, 4, redirected: false, userInitiated: true, newDocument: true);
        Check(policy.Complete(4, secure, 0, NavigationFailure.Refused) == null, "Explicit HTTPS stays HTTPS after a refusal.");
        policy.Prepare(decorated, prefs);
        policy.Starting(secure, 5, redirected: false, userInitiated: true, newDocument: true);
        var other = new Uri(secure, "/redirected");
        policy.Starting(other, 5, redirected: true, userInitiated: true, newDocument: true);
        Check(policy.Complete(5, other, 0, NavigationFailure.Refused) == null, "An HTTPS server redirect discards the original fallback.");
        Check(policy.Prepare(CaptivePortal.LoginPage, prefs) == CaptivePortal.LoginPage &&
            policy.Prepare(new Uri("http://dev.localhost:8123/"), prefs).Scheme == "http",
            "Captive-portal and local addresses use the requested scheme.");
        prefs.TriesHTTPSFirst = prefs.StripTracking = false;
        Check(policy.Prepare(decorated, prefs) == decorated &&
            policy.Prepare(decorated, prefs, privateBrowsing: true).AbsoluteUri == clean.AbsoluteUri,
            "The toggles preserve the requested URL with both off, while private browsing still strips click IDs.");
    }

    private static async Task ServePrivacyRequests(TcpListener listener, CancellationToken token)
    {
        var requests = new List<Task>();
        try
        {
            while (!token.IsCancellationRequested)
            {
                var client = await listener.AcceptTcpClientAsync(token).ConfigureAwait(false);
                requests.RemoveAll(task => task.IsCompletedSuccessfully);
                requests.Add(ServePrivacyRequest(client, token));
            }
        }
        finally { await Task.WhenAll(requests).ConfigureAwait(false); }
    }

    private static async Task ServePrivacyRequest(TcpClient client, CancellationToken token)
    {
        using (client)
        {
            try
            {
                using var stream = client.GetStream();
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
                var resource = target == "/privacy-resource";
                var bytes = Encoding.UTF8.GetBytes(resource ? gpc :
                    "<!doctype html><meta charset=utf-8><title>Privacy fixture</title><script>" +
                    $"window.privacyRequest = {info}; window.privacyOnLoad = navigator.globalPrivacyControl === true;" +
                    "</script><body>Privacy fixture</body>");
                var type = resource ? "text/plain" : "text/html";
                var headers = Encoding.ASCII.GetBytes($"HTTP/1.1 200 OK\r\nContent-Type: {type}\r\n" +
                    $"Content-Length: {bytes.Length}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n");
                await stream.WriteAsync(headers, token).ConfigureAwait(false);
                await stream.WriteAsync(bytes, token).ConfigureAwait(false);
            }
            catch (IOException) { }
        }
    }
}
