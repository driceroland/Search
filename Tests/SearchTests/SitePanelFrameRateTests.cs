using System.Windows.Automation;
using Microsoft.Web.WebView2.Wpf;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseSitePanelFrameRate(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Site panel refresh tests require an isolated profile and a loopback fixture.");

        var window = app.OpenWindow(new WindowSession { Width = 1080, Height = 720 });
        try
        {
            const string path = "/side-panel-page-refresh";
            var address = origin + path;
            var tab = window.OpenTab(address);
            await WaitFor(window.GetPage(tab), path, token);
            window.ShowWebPanel(tab);

            using var load = CancellationTokenSource.CreateLinkedTokenSource(token);
            load.CancelAfter(TimeSpan.FromSeconds(10));
            while (Panel()?.CoreWebView2 is not { } core || core.Source != address ||
                   await core.ExecuteScriptAsync("document.readyState").WaitAsync(load.Token) != "\"complete\"")
                await Task.Delay(30, load.Token);

            var panel = Panel()!;
            var web = panel.CoreWebView2!;
            CheckFramePolicy(window, panel);
            await CheckPageRefresh(window, web, token);
            Check(ReferenceEquals(Panel(), panel) && window.Active == tab, "Refresh status keeps the same website panel and foreground tab.");
            Check(window.CloseWebPanel() && Panel() == null, "Closing the website panel removes its WebView2 control.");
        }
        finally
        {
            window.CloseRequested();
        }

        WebView2CompositionControl? Panel() => VisualChildren(window).OfType<DockPanel>()
            .Where(view => view.IsVisible && AutomationProperties.GetAutomationId(view) == "WebsiteSidePanel")
            .SelectMany(view => VisualChildren(view).OfType<WebView2CompositionControl>()).SingleOrDefault();
    }
}
