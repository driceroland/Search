using System.Text.Json;
using System.Windows.Interop;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseFrameRate(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Page refresh tests require an isolated profile and a loopback fixture.");
        Check(FrameRateWindows.Read(0).DisplayRefreshHz is null, "A window without an HWND has no display reading.");

        var window = app.OpenWindow(new WindowSession());
        try
        {
            const string path = "/page-refresh";
            var tab = window.OpenTab(origin + path);
            var page = window.GetPage(tab);
            await WaitFor(page, path, token);
            CheckFramePolicy(window, page.FindView);
            await CheckPageRefresh(window, page.Core!, token);
        }
        finally
        {
            window.CloseRequested();
        }
    }

    private static void CheckFramePolicy(BrowserWindow window, Microsoft.Web.WebView2.Wpf.WebView2CompositionControl view)
    {
        var original = window.Prefs.FastPages;
        try
        {
            window.Prefs.FastPages = FastPages.OnPower;
            FrameRateWindows.Apply(window, new(120, PagePowerSource.Battery, false));
            Check(FrameRateWindows.Divider(view) == 2, "Battery presentation limits capture on a fast screen.");
            FrameRateWindows.Apply(window, new(120, PagePowerSource.PluggedIn, false));
            Check(FrameRateWindows.Divider(view) == 1, "Plugging in presents every available frame.");
        }
        finally
        {
            window.Prefs.FastPages = original;
            FrameRateWindows.RefreshAll();
        }
    }

    private static async Task CheckPageRefresh(BrowserWindow window, CoreWebView2 core, CancellationToken token)
    {
        var handle = new WindowInteropHelper(window).Handle;
        Check(handle != 0, "The page refresh status uses the browser window's HWND.");

        const string start = """
            (() => {
                if (!Function.prototype.toString.call(window.requestAnimationFrame).includes('[native code]') ||
                    !Function.prototype.toString.call(window.cancelAnimationFrame).includes('[native code]')) return false;
                const field = document.createElement('input');
                field.value = 'typing';
                document.body.prepend(field);
                field.focus();
                field.setSelectionRange(2, 4);
                let frames = 0;
                let visibilityChanges = 0;
                let animation;
                function draw() {
                    field.style.borderColor = 'hsl(' + (++frames % 360) + ' 80% 50%)';
                    animation = requestAnimationFrame(draw);
                }
                function visibilityChanged() { ++visibilityChanges; }
                document.addEventListener('visibilitychange', visibilityChanged);
                animation = requestAnimationFrame(draw);
                window.searchFrameRateProbe = {
                    read: () => [frames, document.visibilityState, visibilityChanges,
                        document.activeElement === field, field.selectionStart, field.selectionEnd],
                    stop: () => {
                        cancelAnimationFrame(animation);
                        document.removeEventListener('visibilitychange', visibilityChanged);
                        field.remove();
                        delete window.searchFrameRateProbe;
                    }
                };
                return document.activeElement === field && document.visibilityState === 'visible';
            })()
            """;

        try
        {
            Check(await core.ExecuteScriptAsync(start).WaitAsync(token) == "true",
                "The visible page has native animation APIs and can focus a field.");
            var startFrame = await Frame();
            var status = FrameRateWindows.Read(handle);
            Check(status.DisplayRefreshHz is null or > 1, "The display reading is a real refresh rate or unavailable.");
            Check(FrameRate.Describe(status).Contains("WebView2 and Windows manage page refresh.", StringComparison.Ordinal),
                "The status attributes page cadence to the runtime and Windows.");

            var frame = startFrame;
            using var wait = CancellationTokenSource.CreateLinkedTokenSource(token);
            wait.CancelAfter(TimeSpan.FromSeconds(5));
            while (frame <= startFrame)
            {
                await Task.Delay(30, wait.Token);
                frame = await Frame().WaitAsync(wait.Token);
            }
        }
        finally
        {
            if (!token.IsCancellationRequested)
                await core.ExecuteScriptAsync("window.searchFrameRateProbe?.stop()").WaitAsync(token);
        }

        async Task<int> Frame()
        {
            var json = await core.ExecuteScriptAsync("window.searchFrameRateProbe.read()").WaitAsync(token);
            using var result = JsonDocument.Parse(json);
            var state = result.RootElement;
            Check(state.ValueKind == JsonValueKind.Array && state[1].GetString() == "visible" &&
                state[2].GetInt32() == 0 && state[3].GetBoolean() &&
                state[4].GetInt32() == 2 && state[5].GetInt32() == 4,
                "Reading refresh status preserves the live document, visibility, focus and selection.");
            return state[0].GetInt32();
        }
    }
}
