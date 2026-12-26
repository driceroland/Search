using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseDusk(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.Look, prefs.DarkenPages, prefs.DuskSites);
        var host = new Uri(origin).Host;
        var prior = app.DuskSeen.Remove(host, out var seen);
        var window = app.OpenWindow(new WindowSession { Width = 1050, Height = 680 }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            prefs.Look = Look.Dark;
            prefs.DuskSites = [];
            prefs.DarkenPages = true;
            var page = window.GetPage(window.OpenTab(origin + "/dusk-dark"));
            await WaitFor(page, "/dusk-dark", token);
            const string white = "getComputedStyle(document.body).color === 'rgb(255, 255, 255)'";
            const string black = "getComputedStyle(document.body).color === 'rgb(0, 0, 0)'";
            async Task Expect(bool on, string test, string reason)
            {
                var until = DateTime.UtcNow.AddSeconds(5);
                while (page.DuskShown != on || await page.Execute(test) != "true")
                {
                    Check(DateTime.UtcNow < until, reason + $" Mode {page.DuskMode}, shown {page.DuskShown}.");
                    await Task.Delay(35, token);
                }
            }
            void Switch(bool pause = false) => Check(window.RunShortcut(Key.D, ModifierKeys.Control |
                ModifierKeys.Shift | (pause ? ModifierKeys.Alt : ModifierKeys.None)), "Dusk shortcuts dispatch.");
            var limit = DateTime.UtcNow.AddSeconds(5);
            while (!app.DuskSeen.ContainsKey(host))
            {
                Check(DateTime.UtcNow < limit, "Dusk measured the initial page.");
                await Task.Delay(40, token);
            }
            Check(app.DuskSeen[host] && !page.DuskShown && await page.Execute(
                "getComputedStyle(document.documentElement).backgroundColor === 'rgb(18, 18, 18)' && " +
                "!document.adoptedStyleSheets.some(s => [...s.cssRules].some(r => /office-dusk|hue-rotate/.test(r.cssText)))") == "true",
                "Dark content receives no Dusk style sheets.");
            window.ExecuteCommand("site");
            await Idle(window, token);
            var toggle = VisualChildren(window).OfType<CheckBox>().Single(box =>
                AutomationProperties.GetName(box) == "Darken This Site");
            Check(toggle.IsChecked == false && VisualChildren(window).OfType<TextBlock>().Any(label => label.Text == "Ctrl+Shift+D"),
                "Site controls show the current decision and shortcut.");
            toggle.IsChecked = true;
            toggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            await Expect(true, "typeof window.__officeDusk === 'undefined' && typeof window.searchDuskState === 'undefined'",
                "A forced dark site keeps the native bridge outside the page's world.");
            Check(prefs.DuskSites.GetValueOrDefault(host), "The forced choice belongs to the site.");
            Switch();
            await Expect(false, white, "Taking back the choice on an already dark site lets go.");
            Check(!prefs.DuskSites.ContainsKey(host), "An override matching the measurement is forgotten.");

            page.Navigate(new Uri(origin + "/dusk-light"));
            await WaitFor(page, "/dusk-light", token);
            await Expect(true, white + " && getComputedStyle(document.documentElement).filter === 'none' && " +
                "getComputedStyle(document.querySelector('img')).filter === 'none'", "The colour engine preserves pictures on a transparent page.");
            await page.Execute("const f=document.createElement('iframe'); f.src='/dusk-light'; document.body.appendChild(f);");
            const string frame = "frames[0]?.getComputedStyle(frames[0].document.body).color";
            await Expect(true, frame + " === 'rgb(255, 255, 255)'", "A later light frame follows the top page.");
            Switch(pause: true);
            await Expect(false, black + " && " + frame + " === 'rgb(0, 0, 0)'", "Pause restores the page and its frames.");
            Check(app.DuskPaused && prefs.DarkenPages && prefs.DuskSites.Count == 0, "Pausing is temporary.");
            Switch(pause: true);
            await Expect(true, white, "Resuming reapplies the colours.");
            Switch();
            await Expect(false, black, "The site can stay light.");
            Check(prefs.DuskSites.TryGetValue(host, out var enabled) && !enabled, "A light override is remembered.");

            page = window.GetPage(window.OpenTab(origin + "/dusk-light", isPrivate: true));
            await WaitFor(page, "/dusk-light", token);
            await Expect(true, white, "A private document makes its own measurement.");
            Switch();
            await Expect(false, black, "The private choice applies to this page.");
            page.Navigate(new Uri(origin + "/dusk-light?second"));
            await WaitFor(page, "/dusk-light?second", token);
            await Expect(true, white, "The next private document has no saved choice.");
            Check(prefs.DuskSites.Count == 1 && !prefs.DuskSites[host], "Private choices never change stored sites.");
        }
        finally
        {
            if (app.DuskPaused) app.PauseDusk();
            window.CloseRequested();
            (prefs.Look, prefs.DarkenPages, prefs.DuskSites) = before;
            if (prior) app.DuskSeen[host] = seen;
            else app.DuskSeen.Remove(host);
        }
    }
}
