using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    // DownloadLifecycleTests.swift and Tests/download_retry.py, using real WebView2 operations.
    private static async Task ExerciseDownloadLifecycle(App app, CancellationToken token)
    {
        Check(app.IsTest && Path.GetFullPath(app.Prefs.DownloadFolder).StartsWith(
            Path.TrimEndingDirectorySeparator(app.DataPath) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase),
            "The download fixture requires the disposable test directory.");
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(30));
        token = limit.Token;
        using var server = new TcpListener(IPAddress.Loopback, 0);
        server.Start();
        var origin = $"http://127.0.0.1:{((IPEndPoint)server.LocalEndpoint).Port}";
        var complete = false;
        var successfulRequests = 0;
        var fullRequest = false;

        async Task ServeFixture()
        {
            // WebView2 may preconnect a spare socket before sending the
            // navigation on another one. Never serialize requests on read.
            var requests = new List<Task>();
            try
            {
                while (!token.IsCancellationRequested)
                {
                    var client = await server.AcceptTcpClientAsync(token).ConfigureAwait(false);
                    requests.RemoveAll(task => task.IsCompletedSuccessfully);
                    requests.Add(ServeRequest(client));
                }
            }
            finally { await Task.WhenAll(requests).ConfigureAwait(false); }
        }

        async Task ServeRequest(TcpClient client)
        {
            using (client)
            {
                try
                {
                    await using var stream = client.GetStream();
                    using var reader = new StreamReader(stream, Encoding.ASCII, leaveOpen: true);
                    if (await reader.ReadLineAsync(token).ConfigureAwait(false) is not { } line) return;
                    var route = line.Split(' ')[1];
                    var ranged = false;
                    var sameProfile = false;
                    while (await reader.ReadLineAsync(token).ConfigureAwait(false) is { Length: > 0 } header)
                    {
                        if (header.StartsWith("Range:", StringComparison.OrdinalIgnoreCase)) ranged = true;
                        if (header.StartsWith("Cookie:", StringComparison.OrdinalIgnoreCase) && header.Contains("probe=1")) sameProfile = true;
                    }
                    if (route is not ("/failure.bin" or "/pause.bin" or "/cancel.bin"))
                    {
                        await stream.WriteAsync(Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n" +
                            "Set-Cookie: probe=1; Path=/; HttpOnly; Max-Age=1800\r\nContent-Length: 4\r\nConnection: close\r\n\r\nTest"), token);
                        return;
                    }
                    var restart = route == "/failure.bin" && Volatile.Read(ref complete);
                    if (restart)
                    {
                        fullRequest = !ranged && sameProfile;
                        Interlocked.Increment(ref successfulRequests);
                    }
                    var head = Encoding.ASCII.GetBytes($"HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n" +
                        $"Content-Disposition: attachment; filename={route[1..]}\r\nContent-Length: {SlowDownload.Length}\r\n" +
                        "Connection: close\r\n\r\n");
                    await stream.WriteAsync(head, token).ConfigureAwait(false);
                    // Deliberately break the first response. Only the test's explicit
                    // Retry gets a complete stream, even if Chromium tries to recover.
                    var bytes = route == "/failure.bin" && !restart ? 256 * 1024 : SlowDownload.Length;
                    for (var sent = 0; sent < bytes; sent += 64 * 1024)
                    {
                        await stream.WriteAsync(SlowDownload.AsMemory(sent, 64 * 1024), token).ConfigureAwait(false);
                        await Task.Delay(restart ? 12 : 32, token).ConfigureAwait(false);
                    }
                }
                catch (Exception error) when (error is IOException or SocketException) { }
            }
        }

        var serving = ServeFixture();
        var tab = new Tab { Url = origin + "/page" };
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N"), Tabs = [tab], ActiveId = tab.Id };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        var page = window.GetPage(tab);
        var profile = space.Profile;
        var before = app.Prefs.DownloadsOpening;
        app.Prefs.DownloadsOpening = DownloadsOpening.Tab;
        try
        {
            await WaitFor(page, "/page", token);
            StartDownload(page, origin, "/pause.bin");
            var paused = await Poll(() => app.Fetches.Listed(profile).FirstOrDefault(item =>
                item.Received >= 64 * 1024 && item.IsRunning), token, "The pause fixture did not start.");
            app.Fetches.Pause(paused);
            app.Fetches.Pause(paused);
            await Poll(() => paused.IsPaused ? paused : null, token, "A repeated pause should still stop the original row.");
            var panel = new DownloadsPanel(app, window, profile, () => { });
            panel.Measure(new Size(400, 480));
            panel.Arrange(new Rect(0, 0, 400, 480));
            var meter = VisualChildren(panel).OfType<Border>().Single(border => border.Width == 68 && border.Height == 3);
            Check(meter is CapsuleBorder && meter.Child is CapsuleBorder fill && fill.RenderTransform.Value.IsIdentity &&
                paused.Fraction is > 0 and < 1 && Math.Abs(fill.Width - 68 * paused.Fraction.Value) < .001,
                "A paused download resizes its fill instead of stretching the round ends.");
            var partial = paused.Operation.ResultFilePath;
            Check(partial != paused.Record.Path && File.Exists(partial) && !File.Exists(paused.Record.Path),
                "The browser can cancel its own partial file without touching the chosen destination.");
            await using (var other = new FileStream(paused.Record.Path, FileMode.CreateNew, FileAccess.Write))
                await other.WriteAsync(new byte[] { 11, 12, 13 }, token);
            app.Fetches.Resume(paused);
            Check(paused.State == TransferState.Failed && !paused.CanResume && paused.CanRetry,
                "Resume won't overwrite a different file placed there while paused. Retry can select a new name.");
            app.Fetches.Dismiss(paused);
            app.Fetches.Dismiss(paused);
            await Idle(window, token);
            await Poll(() => !Directory.Exists(Path.GetDirectoryName(partial)) ? paused : null, token,
                "WebView2 didn't remove its own paused partial file.");
            Check(!app.Fetches.Listed(profile).Any() &&
                (await File.ReadAllBytesAsync(paused.Record.Path, token)).SequenceEqual(new byte[] { 11, 12, 13 }),
                "Removing a paused download leaves the replacement file alone.");

            StartDownload(page, origin, "/cancel.bin");
            await Poll(() => app.Fetches.Listed(profile).FirstOrDefault(item => item.Received >= 65536), token,
                "The cancellation fixture did not start.");
            app.Fetches.ForgetFolder(space.Id);
            Check(!app.Fetches.Listed(profile).Any() && window.Library.Downloads.Count == 0,
                "Deleting a space cancels its own unfinished transfers.");

            StartDownload(page, origin, "/failure.bin");
            var failed = await Poll(() => app.Fetches.Listed(profile).FirstOrDefault(item => item.State == TransferState.Failed),
                token, "A broken response should keep a failed row.");
            Check(failed.CanRetry && !string.IsNullOrEmpty(failed.Failure), "A failed GET offers a reason and a fresh retry.");
            app.ClearHistory(profile);
            window.ShowDownloads();
            window.Select(tab, focus: false);
            window.ExecuteCommand("closeTab");
            await Idle(window, token);
            Check(window.Active?.Url == Address.Downloads && !window.HasLivePage(tab) &&
                VisualChildren(window).OfType<Button>().Any(button => AutomationProperties.GetName(button) == "Retry"),
                "Retry remains available after the originating page closes.");

            Volatile.Write(ref complete, true);
            Invoke(window, "Retry");
            await Poll(() => failed.IsRunning ? failed : null, token, "Retry did not restart the failed transfer.");
            await app.Fetches.Retry(window, failed);
            Check(app.Fetches.Listed(profile).Single() == failed && failed.Failure == null,
                "A repeated retry keeps a single row and resets its error.");
            var collision = failed.Record.Path;
            Check(Path.GetFileName(collision) == "failure.bin", "Retry can reclaim the original file name.");
            await using (var other = new FileStream(collision, FileMode.CreateNew, FileAccess.Write))
                await other.WriteAsync(new byte[] { 99 }, token);
            var result = await Poll(() => window.Library.Downloads.FirstOrDefault(), token,
                "The replacement transfer did not complete.");
            Check(Volatile.Read(ref successfulRequests) == 1, "The Retry command only starts one request.");
            Check(fullRequest, "Retry starts at zero and carries the original profile's site marker.");
            Check((await File.ReadAllBytesAsync(result.Path, token)).SequenceEqual(SlowDownload),
                "The retried download saves all bytes.");
            Check(Path.GetFileName(result.Path) == "failure (1).bin" &&
                (await File.ReadAllBytesAsync(collision, token)).SequenceEqual(new byte[] { 99 }),
                "A file arriving while the retry is in progress keeps its name and contents.");
            Check(result.Url == "" && !app.Fetches.Listed(profile).Any(),
                "The successful retry preserves the earlier history deletion and retires its live row.");
        }
        finally
        {
            limit.Cancel();
            app.Prefs.DownloadsOpening = before;
            app.Fetches.ForgetFolder(space.Id);
            window.CloseRequested();
            app.ClearHistory(profile);
            try { await serving; }
            catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        }
    }
}
