using System.Text;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseLoadingLine(App app, string origin, CancellationToken token)
    {
        Check(!new Preferences().ShowLoadingLine, "The page loading line is off by default.");
        var prefs = app.Prefs;
        var before = (prefs.ShowLoadingLine, prefs.Layout, prefs.Sidebar, prefs.PageCard, prefs.Narrowed,
            prefs.HideSidebarUntilHover, prefs.AlwaysShowAddress, prefs.InstantMotion);
        prefs.ShowLoadingLine = prefs.Narrowed = prefs.HideSidebarUntilHover = prefs.AlwaysShowAddress = prefs.InstantMotion = false;
        prefs.PageCard = true;
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        var tab = new Tab { Url = origin + "/loading-line-ready" };
        var other = new Tab();
        var space = new Workspace { Tabs = [tab, other], ActiveId = tab.Id };
        var window = app.OpenWindow(new WindowSession { Spaces = [space], SpaceId = space.Id });
        try
        {
            var page = window.GetPage(tab);
            await WaitFor(page, "/loading-line-ready", token).WaitAsync(TimeSpan.FromSeconds(15), token);
            var core = page.Core!;
            var document = origin + "/loading-line-test";
            var script = origin + "/loading-line-script.js";
            var image = origin + "/loading-line-image.png";
            CoreWebView2Deferral? pendingDocument = null;
            CoreWebView2Deferral? pendingScript = null;
            CoreWebView2Deferral? pendingImage = null;

            void HoldRequests(object? sender, CoreWebView2WebResourceRequestedEventArgs args)
            {
                switch (args.Request.Uri)
                {
                    case string url when url == document:
                        var html = $"<!doctype html><title>Loading line</title><script defer src='{script}'></script><img src='{image}'>";
                        args.Response = app.Runtime.CreateWebResourceResponse(new MemoryStream(Encoding.UTF8.GetBytes(html), writable: false),
                            200, "OK", "Content-Type: text/html; charset=utf-8\r\nCache-Control: no-store");
                        pendingDocument = args.GetDeferral();
                        break;
                    case string url when url == script:
                        args.Response = app.Runtime.CreateWebResourceResponse(null, 200, "OK",
                            "Content-Type: application/javascript\r\nCache-Control: no-store");
                        pendingScript = args.GetDeferral();
                        break;
                    case string url when url == image:
                        pendingImage = args.GetDeferral();
                        break;
                }
            }

            foreach (var url in new[] { document, script, image })
                core.AddWebResourceRequestedFilter(url, CoreWebView2WebResourceContext.All,
                    CoreWebView2WebResourceRequestSourceKinds.Document);
            core.WebResourceRequested += HoldRequests;
            try
            {
                page.Navigate(new Uri(document));
                await AwaitLoadingLine(() => pendingDocument != null, "The main document request starts.");
                Check(page.Loading && window.LoadingLineProbe.Opacity == 0, "An opted-out page load has no line.");

                prefs.ShowLoadingLine = true;
                window.RefreshPreferences();
                await CheckEdge("sidebar", rounded: true);
                window.Select(other, focus: false);
                Check(window.LoadingLineProbe.Opacity == 0, "A background tab's load leaves the current page clear.");
                window.Select(tab, focus: false);
                await CheckEdge("return to the loading tab", rounded: true);

                prefs.Layout = TabLayout.AcrossTop;
                window.RefreshPreferences();
                await CheckEdge("top tabs", rounded: false);
                prefs.Layout = TabLayout.Sidebar;
                prefs.Sidebar = SidebarState.Hidden;
                window.RefreshPreferences();
                await CheckEdge("folded sidebar", rounded: false);

                pendingDocument!.Complete();
                pendingDocument = null;
                await AwaitLoadingLine(() => pendingScript != null && pendingImage != null &&
                    window.LoadingLineProbe.Fraction >= .33, "The line advances when the document begins loading.");
                Check(window.LoadingLineProbe.Opacity == .9, "The line holds its progress while a deferred script delays the DOM.");

                pendingScript!.Complete();
                pendingScript = null;
                if (SystemParameters.ClientAreaAnimation)
                    await AwaitLoadingLine(() => window.LoadingLineProbe is { Fraction: 1, Opacity: > 0 },
                        "The line reaches the far edge before it fades.");
                await AwaitLoadingLine(() => page.DocumentLoad == null && window.LoadingLineProbe.Opacity == 0,
                    "The line fades when the DOM is ready.");
                Check(page.Loading && await page.Execute("document.readyState") == "\"interactive\"",
                    "The line clears while a loopback image is still loading.");
                pendingImage!.Complete();
                pendingImage = null;
                await WaitFor(page, "/loading-line-test", token).WaitAsync(TimeSpan.FromSeconds(8), token);

                core.Reload();
                await AwaitLoadingLine(() => pendingDocument != null && window.LoadingLineProbe is { Fraction: .08, Opacity: .9 },
                    "Reload starts a fresh line on the left.");
                core.Stop();
                pendingDocument!.Complete();
                pendingDocument = null;
                await AwaitLoadingLine(() => !page.Loading && window.LoadingLineProbe.Opacity == 0,
                    "Stopping a provisional load clears its line.");
            }
            finally
            {
                core.WebResourceRequested -= HoldRequests;
                pendingDocument?.Complete();
                pendingScript?.Complete();
                pendingImage?.Complete();
            }
        }
        finally
        {
            window.CloseRequested();
            (prefs.ShowLoadingLine, prefs.Layout, prefs.Sidebar, prefs.PageCard, prefs.Narrowed,
                prefs.HideSidebarUntilHover, prefs.AlwaysShowAddress, prefs.InstantMotion) = before;
        }

        async Task CheckEdge(string layout, bool rounded)
        {
            await Idle(window, token);
            var line = window.LoadingLineProbe;
            Check(line.Fraction == .08 && line.Opacity == .9 && line.Track.Height == 2 && !line.HitTestVisible &&
                line.Track.Width > 100 && line.Track.Top == 0 && (line.Track.Left > 0) == rounded,
                $"The {layout} line is a two-point, click-through overlay at the page's top with the expected corner inset.");
        }

        async Task AwaitLoadingLine(Func<bool> ready, string behavior)
        {
            var limit = DateTime.UtcNow.AddSeconds(8);
            while (!ready() && DateTime.UtcNow < limit) await Task.Delay(20, token);
            Check(ready(), behavior);
        }
    }
}

internal sealed partial class BrowserWindow
{
    internal (Rect Track, double Fraction, double Opacity, bool HitTestVisible) LoadingLineProbe
    {
        get
        {
            var offset = loadingLine.TranslatePoint(new Point(), stageSurface);
            var inset = loadingLine.CornerInset;
            return (new Rect(offset.X + inset, offset.Y, loadingLine.ActualWidth - inset * 2, loadingLine.ActualHeight),
                loadingLine.Fraction, loadingLine.Opacity, loadingLine.IsHitTestVisible);
        }
    }
}
