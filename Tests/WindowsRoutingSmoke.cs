using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSpaceRoutes(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        app.Prefs.UsesSpaces = true;
        app.Prefs.SendsLinksToSpaces = true;
        var home = window.SpaceRows.First(space => space.Tabs.Contains(window.Active!));
        var target = window.SpaceRows.First(space => space.Profile != home.Profile);
        var other = window.SpaceRows.First(space => space != home && space != target);
        app.Prefs.SpaceForOtherLinks = other.Id;
        window.OpenSettings();
        await Idle(window, token);
        var settings = VisualChildren(window).OfType<WpfSettings>().Single();
        var search = VisualChildren(settings).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Find a setting");
        foreach (var phrase in new[] { "air traffic control", "open in space", "routing", "default space", "everything else" })
        {
            search.Text = phrase;
            await WaitForSettingsSearch(window, settings, search.Text, token);
            await Idle(window, token);
            Check(VisualChildren(settings).OfType<CheckBox>().Any(box => AutomationProperties.GetName(box) == "Send links to a space"),
                "Search settings finds the routing switch with " + phrase);
        }
        search.Clear();
        var original = window.OpenTab(origin + "/route-source");
        var page = window.GetPage(original);
        await WaitFor(page, "/route-source", token);
        Check(!app.RouteLink(new Uri(origin), original), "An outside fallback never captures a new link from a page.");
        SpaceRoutes.Set(app.Prefs, new Uri(origin).Host, target.Id);
        Check(!app.RouteLink(new Uri(origin), new Tab { Private = true }), "Private links do not leave their space.");
        window.Navigate(origin + "/route-typed");
        await WaitFor(page, "/route-typed", token);
        Check(window.Active == original, "Typing an address stays in its current space.");
        foreach (var mode in new[] { "ctrl", "blank", "middle" })
        {
            var path = "/routed-" + mode;
            window.ChangeSpace(home);
            window.Select(original);
            await Idle(window, token);
            await page.Execute($$"""
                (() => {
                  const link = document.createElement('a');
                  link.href = '{{path}}';
                  link.target = '{{mode}}' === 'blank' ? '_blank' : '_self';
                  link.style.cssText = 'position:fixed;inset:0;z-index:9999;background:white';
                  link.textContent = 'Cross-space link';
                  document.body.replaceChildren(link);
                })()
                """);
            var button = mode == "middle" ? "middle" : "left";
            foreach (var action in new[] { "mousePressed", "mouseReleased" })
                await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                    $$"""{"type":"{{action}}","x":22,"y":22,"button":"{{button}}","modifiers":{{(mode == "ctrl" ? 2 : 0)}},"clickCount":1}""")
                    .WaitAsync(token);
            for (var n = 0; n < 60 && window.Active?.Url != origin + path; n++) await Task.Delay(35, token);
            Check(window.Active == target.Active && target.Active?.Url == origin + path,
                "The " + mode + " link opens in the destination profile.");
            await WaitFor(window.GetPage(target.Active!), path, token);
            Check(window.GetPage(target.Active!).Core!.Profile.ProfileName == target.Profile,
                "The destination profile supplies the WebView2 storage.");
        }
        app.Prefs.SpaceRoutes.Clear();
        // The fallback applies to a regular window, after the optional chooser and Little.
        var little = app.Prefs.OpenLinksInLittle;
        app.Prefs.OpenLinksInLittle = false;
        try { app.OpenExternal(origin + "/outside"); }
        finally { app.Prefs.OpenLinksInLittle = little; }
        Check(window.Active == other.Active && window.Active?.Url == origin + "/outside", "Unmatched external links honor the fallback.");
        await WaitFor(window.GetPage(other.Active!), "/outside", token);
        app.Prefs.SpaceForOtherLinks = null;
        app.Prefs.SendsLinksToSpaces = false;
    }
}
