using System.Text;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private const string PullRequestFixturePath = "/owner/Repo/pull/42";
    private const string PullRequestFixtureUrl = "https://github.com" + PullRequestFixturePath;
    private const string PullRequestIssueUrl = "https://github.com/owner/Repo/issues/43";

    private static async Task ExercisePullRequestStatus(App app, CancellationToken token)
    {
        if (!app.IsTest) throw new InvalidOperationException("Pull request fixtures require the smoke-test profile.");
        var prefs = app.Prefs;
        var saved = (prefs.ShowsPullRequestStatus, prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.Narrowed,
            prefs.HideSidebarUntilHover, prefs.ShowAddressOnActiveTab, prefs.SplitsSideBySide, prefs.SplitsOnDrop,
            prefs.ShowsTabShortcuts, prefs.Look);
        prefs.ShowsPullRequestStatus = false;
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.SidebarWidth = 400;
        prefs.Narrowed = prefs.HideSidebarUntilHover = prefs.ShowAddressOnActiveTab = false;
        prefs.SplitsSideBySide = prefs.SplitsOnDrop = true;
        prefs.ShowsTabShortcuts = true;
        prefs.Look = Look.Light;

        var tab = new Tab();
        var second = new Tab();
        var space = new Workspace { Tabs = [tab, second], ActiveId = tab.Id };
        var window = app.OpenWindow(new WindowSession { Width = 1180, Height = 707, SpaceId = space.Id, Spaces = [space] }, show: false);
        window.ShowActivated = false;
        window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            var page = window.GetPage(tab);
            await page.StartAsync().WaitAsync(token);
            var core = page.Core ?? throw new InvalidOperationException("The pull request fixture needs WebView2.");
            using var fixtures = new PullRequestFixtures(core);
            await CheckPullRequestHeaders(fixtures, token);
            await CheckPullRequestNavigation(window, page, fixtures, token);
            await CheckPullRequestRows(window, token);
            await CheckPullRequestSplit(window, tab, second, space, token);
            CheckPullRequestTitle();
            await CheckPullRequestGlyphs(core, token);
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            (prefs.ShowsPullRequestStatus, prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.Narrowed,
                prefs.HideSidebarUntilHover, prefs.ShowAddressOnActiveTab, prefs.SplitsSideBySide, prefs.SplitsOnDrop,
                prefs.ShowsTabShortcuts, prefs.Look) = saved;
        }
    }

    private static string PullRequestHeader(string status, string path = PullRequestFixturePath) => $$"""
        <div data-telemetry-action="pull_requests.header.region">
          <a data-telemetry-action="pull_requests.navigation.conversation" href="{{path}}">Conversation</a>
          <div data-component="PageHeader.Description"><span data-component="StateLabel" data-status="{{status}}"></span></div>
        </div>
        """;

    private static async Task CheckPullRequestHeaders(PullRequestFixtures fixtures, CancellationToken token)
    {
        const string files = """
            <div id="pull-state" data-url="/owner/Repo/pull/42/partials/state">
              <span class="State" title="Status: Merged"></span>
            </div>
            """;
        (string Html, PullRequestStatus? Expected)[] cases =
        [
            (PullRequestHeader("pullOpened"), PullRequestStatus.Open),
            (PullRequestHeader("draft"), PullRequestStatus.Draft),
            (PullRequestHeader("pullMerged"), PullRequestStatus.Merged),
            (PullRequestHeader("pullClosed"), PullRequestStatus.Closed),
            (files, PullRequestStatus.Merged),
            (PullRequestHeader("approved"), null),
            (PullRequestHeader("pullMerged", "/other/Repo/pull/42"), null),
            (files.Replace("/42/", "/43/", StringComparison.Ordinal), null),
            ("<form>Sign in</form>", null),
            ("<article><span data-component='StateLabel' data-status='pullMerged'>Merged</span></article>", null),
            (PullRequestHeader("approved") + files, null)
        ];
        var core = fixtures.Core;
        for (var index = 0; index < cases.Length; index++)
        {
            var (html, expected) = cases[index];
            await fixtures.Load(PullRequestFixtureUrl + "?header=" + index, html, token);
            var world = await PullRequestRead.CreateWorld(core) ?? throw new InvalidOperationException("Missing isolated PR world.");
            var value = await PullRequestRead.Evaluate(core, world, "(() => { const path = '/owner/repo/pull/42';\n" +
                PullRequests.ReadHeader + "\n})()").WaitAsync(token);
            Check(value.ValueKind == (expected == null ? JsonValueKind.Null : JsonValueKind.String) &&
                (expected == null || PullRequests.State(value.GetString()) == expected), "Incorrect pull request fixture result: " + html);
        }
    }

    private static async Task CheckPullRequestNavigation(BrowserWindow window, TabPage page, PullRequestFixtures fixtures,
        CancellationToken token)
    {
        var tab = page.Tab;
        void SetPreference(bool on)
        {
            window.Prefs.ShowsPullRequestStatus = on;
            window.RefreshPreferences();
        }

        Task Status(PullRequestStatus state) => UntilPullRequest(() => tab.PullRequestStatus == state, $"Missing {state} PR status.", token);
        Task Push(string path) => page.Execute($"history.pushState(null, '', {JsonSerializer.Serialize(path)})");

        await fixtures.Load(PullRequestFixtureUrl, PullRequestHeader("pullOpened"), token);
        Check(tab.PullRequestStatus == null && page.ActivePullRequestRead == null, "PR status defaults to off.");
        SetPreference(true);
        await Status(PullRequestStatus.Open);

        await Push("/owner/Repo/pull/43/commits");
        await UntilPullRequest(() => tab.Url.EndsWith("/43/commits", StringComparison.Ordinal) && tab.PullRequestStatus == null,
            "The old PR header must clear as soon as the route changes.", token);
        await page.Execute("document.body.innerHTML = " + JsonSerializer.Serialize(PullRequestHeader("draft", "/owner/Repo/pull/43")));
        await Status(PullRequestStatus.Draft);
        await Push("files");
        await UntilPullRequest(() => tab.Url.EndsWith("/43/files", StringComparison.Ordinal) &&
            tab.PullRequestStatus == PullRequestStatus.Draft, "The same PR is recognized on its Files route.", token);

        var same = tab.Url;
        var pending = page.ReadPullRequestStatus();
        tab.Url = PullRequestIssueUrl;
        tab.Url = same;
        await pending.WaitAsync(token);
        Check(tab.PullRequestStatus == null, "A pending read cannot survive an address change and return to the same URL.");

        await fixtures.Load(PullRequestIssueUrl, "<form>Issue</form>", token);
        Check(tab.Url == PullRequestIssueUrl && tab.PullRequestStatus == null, "An issue never shows a PR mark.");
        await fixtures.Load(PullRequestFixtureUrl, PullRequestHeader("pullClosed"), token);
        await Status(PullRequestStatus.Closed);
        await fixtures.Load(PullRequestFixtureUrl, PullRequestHeader("pullMerged"), token);
        await Status(PullRequestStatus.Merged);
        pending = page.ReadPullRequestStatus();
        SetPreference(false);
        await pending.WaitAsync(token);
        Check(tab.PullRequestStatus == null, "Turning the preference off discards a pending answer.");

        await page.Execute("document.body.replaceChildren()");
        SetPreference(true);
        var waiting = page.ActivePullRequestRead ?? throw new InvalidOperationException("Expected a PR read.");
        await UntilPullRequest(waiting.IsWaiting, "A headerless PR should wait for its replacement header.", token);
        Check(await page.Execute("typeof window.__searchCancelPRRead") == "\"undefined\"",
            "The observer should be isolated from the page's scripts.");
        SetPreference(false);
        await UntilPullRequest(async () => !await waiting.IsWaiting(), "Turning off the feature must disconnect the observer.", token);
        await Push("/owner/Repo/pull/44");
        await UntilPullRequest(() => tab.Url.EndsWith("/pull/44", StringComparison.Ordinal),
            "A later in-page navigation should still update the tab address.", token);
        Check(page.ActivePullRequestRead == null, "Navigation while switched off must not start another read.");

        SetPreference(true);
        await fixtures.Load(PullRequestFixtureUrl, PullRequestHeader("pullMerged"), token);
        await Status(PullRequestStatus.Merged);
        await Idle(window, token);
    }

    private static async Task CheckPullRequestRows(BrowserWindow window, CancellationToken token)
    {
        const string label = "Pull request merged";
        foreach (var layout in new[] { TabLayout.AcrossTop, TabLayout.Sidebar })
        {
            window.Prefs.Layout = layout;
            window.RefreshPreferences();
            await Idle(window, token);
            var badge = VisualChildren(window).OfType<Image>().FirstOrDefault(image => image.IsVisible &&
                AutomationProperties.GetName(image) == label);
            Check(badge is { Width: 12, Height: 12 } && Equals(badge.ToolTip, label),
                $"A {layout} tab shows the native Octicon, accessible name and tooltip.");
        }
    }

    private static async Task CheckPullRequestSplit(BrowserWindow window, Tab tab, Tab second, Workspace space, CancellationToken token)
    {
        space.Splits = [[tab.Id, second.Id]];
        window.RefreshPreferences();
        await Idle(window, token);

        Border SplitRow() => VisualChildren(window).OfType<Border>().Single(border =>
            AutomationProperties.GetAutomationId(border) == "SplitRow-" + tab.Id);
        Button Part() => VisualChildren(SplitRow()).OfType<Button>().First(button =>
            button.Content is DockPanel row && row.Children.OfType<PullRequestTitlePanel>().Any());
        static bool Mark(Button button) => VisualChildren(button).OfType<Image>().Any(image => image.IsVisible &&
            AutomationProperties.GetName(image) == "Pull request merged");
        static void Hover(Button button, bool visible) => button.RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice, 0)
        {
            RoutedEvent = visible ? Mouse.MouseEnterEvent : Mouse.MouseLeaveEvent
        });
        void ShowNumbers()
        {
            var held = window.Prefs.UsesSpaces && window.Prefs.SpacesOnControl
                ? ModifierKeys.Control | ModifierKeys.Alt : ModifierKeys.Control;
            window.UpdateHints(held);
            Check(window.NumberHintsShowing > 0 && window.ShortcutNumbers(held).ContainsKey(tab.Id),
                "The split fixture includes the real shortcut number adorner.");
        }

        foreach (var across in new[] { false, true })
        {
            window.Prefs.SplitsSideBySide = across;
            window.RefreshPreferences();
            await Idle(window, token);
            var pair = ((Panel)SplitRow().Child).Children.OfType<Grid>()
                .Select(cell => cell.Children.OfType<Button>().Single()).ToArray();
            Hover(pair[1], true);
            window.UpdateLayout();
            Check(pair[0].Tag.Equals(across ? new CornerRadius(9, 0, 0, 9) : new CornerRadius(9, 9, 0, 0)) &&
                pair[1].Tag.Equals(across ? new CornerRadius(0, 9, 9, 0) : new CornerRadius(0, 0, 9, 9)),
                "Adjacent split highlights meet without rounded notches along the shared side.");
            Hover(pair[1], false);
            Check(pair[0].Tag.Equals(new CornerRadius(9)), "Leaving a split restores the exposed corners.");
        }

        var first = Part();
        SplitRow().Width = 186;
        window.UpdateLayout();
        Check(Mark(first), "A narrow split has room for the badge at rest.");
        Hover(first, true);
        ShowNumbers();
        window.UpdateLayout();
        Check(!Mark(first), "The shortcut number and hovered close target take precedence at the same width.");
        SplitRow().Width = 260;
        window.UpdateLayout();
        Check(Mark(first), "A wider split shows the mark alongside the number and close target.");

        tab.Muted = true;
        tab.Popups.Note(new Uri(PullRequestIssueUrl));
        window.RefreshPreferences();
        await Idle(window, token);
        first = Part();
        SplitRow().Width = 260;
        Hover(first, true);
        ShowNumbers();
        window.UpdateLayout();
        Check(!Mark(first), "The split retains its existing popup and audio controls as room runs out.");
        SplitRow().Width = 400;
        window.UpdateLayout();
        Check(Mark(first), "The split has room for its popup and audio controls plus the mark.");

        tab.Muted = false;
        tab.Popups.Committed();
        window.RefreshPreferences();
        await Idle(window, token);
        first = Part();
        ShowNumbers();
        window.UpdateLayout();
        Check(Mark(first), "Two panes in the one-line sidebar split fit the badge without an explicit row width.");
        var third = window.OpenTab(foreground: false);
        var fourth = window.OpenTab(foreground: false);
        space.Splits = [[tab.Id, second.Id, third.Id, fourth.Id]];
        window.RefreshPreferences();
        await Idle(window, token);
        first = Part();
        ShowNumbers();
        window.UpdateLayout();
        Check(!Mark(first), "Four panes sharing the one-line sidebar give the number room before the badge.");
    }

    private static void CheckPullRequestTitle()
    {
        static bool Badge(int width, bool address = false, string? memory = null, int clearance = 0)
        {
            var label = new TextBlock { Text = memory ?? (address ? "github.com" : "A much longer underlying pull request title"),
                FontSize = 13, TextTrimming = TextTrimming.CharacterEllipsis };
            var line = new PullRequestTitlePanel(label, () => address || memory != null, 8);
            line.Show(PullRequestStatus.Merged, false);
            var row = new DockPanel();
            if (clearance > 0)
            {
                var reserved = new Border { Width = clearance };
                DockPanel.SetDock(reserved, Dock.Right);
                row.Children.Add(reserved);
            }
            row.Children.Add(line);
            var pixels = PullRequestPixels(row, width, 36, 1);
            for (var i = 0; i < pixels.Length; i += 4)
                if (pixels[i + 3] > 127 && pixels[i] - pixels[i + 1] > 63 && pixels[i] - pixels[i + 2] > 38) return true;
            return false;
        }

        Check(Badge(65), "A long title reserves its minimum width first.");
        Check(!Badge(65, address: true) && Badge(110, address: true), "The visible domain takes priority over the badge.");
        Check(!Badge(65, memory: "1,250 MB") && Badge(110, memory: "1,250 MB"), "The memory readout takes priority over the badge.");
        Check(!Badge(75, clearance: 32) && Badge(110, clearance: 32), "The sidebar close target keeps its reserved room.");
    }

    private static async Task CheckPullRequestGlyphs(CoreWebView2 core, CancellationToken token)
    {
        foreach (var state in Enum.GetValues<PullRequestStatus>())
        foreach (var scale in new[] { 1, 2 })
        {
            var pixels = 12 * scale;
            var icon = new Image { Width = 12, Height = 12, Source = PullRequestSign.Image(state, dark: false) };
            var actual = PullRequestPixels(icon, 12, 12, scale);
            // Average a larger Chromium raster to compare pixel coverage across the two native antialiasing implementations.
            const int samples = 8;
            var referenceSize = pixels * samples;
            var svg = $"""<svg xmlns="http://www.w3.org/2000/svg" width="{referenceSize}" height="{referenceSize}" viewBox="0 0 16 16"><path d="{PullRequestSign.Outline(state)}"/></svg>""";
            var source = JsonSerializer.Serialize(svg);
            var world = await PullRequestRead.CreateWorld(core) ?? throw new InvalidOperationException("Missing isolated PR world.");
            var result = await PullRequestRead.Evaluate(core, world, $$"""
                (async () => {
                  const canvas = document.createElement('canvas');
                  const size = {{pixels}}, samples = {{samples}};
                  canvas.width = canvas.height = size * samples;
                  const img = new Image();
                  img.src = 'data:image/svg+xml,' + encodeURIComponent({{source}});
                  await img.decode();
                  const ctx = canvas.getContext('2d');
                  ctx.drawImage(img, 0, 0);
                  const rgba = ctx.getImageData(0, 0, canvas.width, canvas.height).data;
                  return Array.from({ length: size * size }, (_, i) => {
                    const x = i % size * samples, y = Math.floor(i / size) * samples;
                    let coverage = 0;
                    for (let dy = 0; dy < samples; dy++)
                      for (let dx = 0; dx < samples; dx++)
                        coverage += rgba[((y + dy) * canvas.width + x + dx) * 4 + 3];
                    return Math.round(coverage / (samples * samples));
                  });
                })()
                """, awaitPromise: true).WaitAsync(token);
            Check(result.ValueKind == JsonValueKind.Array && result.GetArrayLength() == pixels * pixels &&
                actual.Length == pixels * pixels * 4, "Both renderers must draw at the expected PR glyph size.");
            double common = 0, total = 0;
            for (var index = 0; index < result.GetArrayLength(); index++)
            {
                var expected = result[index].GetInt32();
                var alpha = actual[index * 4 + 3];
                common += Math.Min(alpha, expected);
                total += Math.Max(alpha, expected);
            }
            Check(common / total > .90, $"Octicon {state} coverage at {scale}× was {common / total:P1}.");
        }
    }

    private static byte[] PullRequestPixels(FrameworkElement element, int width, int height, int scale)
    {
        element.Measure(new Size(width, height));
        element.Arrange(new Rect(0, 0, width, height));
        element.UpdateLayout();
        var bitmap = new RenderTargetBitmap(width * scale, height * scale, 96 * scale, 96 * scale, PixelFormats.Pbgra32);
        bitmap.Render(element);
        var stride = bitmap.PixelWidth * 4;
        var pixels = new byte[stride * bitmap.PixelHeight];
        bitmap.CopyPixels(pixels, stride, 0);
        return pixels;
    }

    private static Task UntilPullRequest(Func<bool> condition, string message, CancellationToken token) =>
        UntilPullRequest(() => Task.FromResult(condition()), message, token);

    private static async Task UntilPullRequest(Func<Task<bool>> condition, string message, CancellationToken token)
    {
        var deadline = DateTime.UtcNow.AddSeconds(5);
        do
        {
            if (await condition().WaitAsync(token)) return;
            await Task.Delay(20, token);
        } while (DateTime.UtcNow < deadline);
        throw new InvalidOperationException(message);
    }

    /// <summary>Serve in-memory documents at their production URLs. Every other request is answered locally.</summary>
    private sealed class PullRequestFixtures : IDisposable
    {
        private readonly Dictionary<string, string> bodies = new(StringComparer.Ordinal);
        internal CoreWebView2 Core { get; }

        internal PullRequestFixtures(CoreWebView2 core)
        {
            Core = core;
            core.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All, CoreWebView2WebResourceRequestSourceKinds.All);
            core.WebResourceRequested += Respond;
        }

        internal async Task Load(string address, string body, CancellationToken token)
        {
            bodies[address] = body;
            var completion = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            void Loaded(object? sender, CoreWebView2NavigationCompletedEventArgs args)
            {
                if (Core.Source == address) completion.TrySetResult(args.IsSuccess);
            }
            Core.NavigationCompleted += Loaded;
            try
            {
                Core.Navigate(address);
                Check(await completion.Task.WaitAsync(TimeSpan.FromSeconds(10), token), "The PR fixture should load locally: " + address);
            }
            finally { Core.NavigationCompleted -= Loaded; }
        }

        private void Respond(object? sender, CoreWebView2WebResourceRequestedEventArgs args)
        {
            const string headers = "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n" +
                "Content-Security-Policy: default-src 'none'; img-src data:\r\n";
            if (args.ResourceContext == CoreWebView2WebResourceContext.Document && bodies.TryGetValue(args.Request.Uri, out var body))
            {
                var bytes = Encoding.UTF8.GetBytes("<!doctype html><meta charset=utf-8><title>A long PR title in the left pane</title><body>" + body);
                args.Response = Core.Environment.CreateWebResourceResponse(new MemoryStream(bytes, writable: false), 200, "OK", headers);
            }
            else args.Response = Core.Environment.CreateWebResourceResponse(null, 404, "Not Found", headers);
        }

        public void Dispose()
        {
            Core.WebResourceRequested -= Respond;
            Core.RemoveWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All, CoreWebView2WebResourceRequestSourceKinds.All);
        }
    }
}
