using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSharedSignIns(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest, "Only disposable profiles can run shared sign-in checks.");
        var saved = (app.Prefs.UsesSpaces, app.Prefs.PrivateTabsInSeparateWindow);
        app.Prefs.PrivateTabsInSeparateWindow = false;
        app.Prefs.UsesSpaces = true;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var first = new Workspace { Profile = profile, Name = "Personal" };
        var apart = new Workspace { Profile = profile, Name = "Studio", SeparateSignIns = true };
        var other = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { SpaceId = first.Id, Spaces = [first, apart, other] }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        const string site = "example.com";
        const string host = "login.example.com";
        const string url = "https://" + host + "/app";
        const string otherSite = "example.org";
        try
        {
            await Idle(window, token);
            var home = window.GetPage(window.OpenTab(origin + "/first-store"));
            await WaitFor(home, "/first-store", token);
            await home.Execute("localStorage.setItem('test-isolated', 'first')");
            var main = (await window.BrowserProfile())!;
            var a = main.CookieManager;
            void Set(CoreWebView2CookieManager manager, string name, string value, string domain)
            {
                var item = manager.CreateCookie(name, value, domain, "/");
                item.IsSecure = item.IsHttpOnly = true;
                item.SameSite = CoreWebView2CookieSameSiteKind.Strict;
                manager.AddOrUpdateCookie(item);
            }
            Set(a, "example", "first", host);
            Set(a, "unrelated", "separate", otherSite);
            window.ChangeSpace(apart);
            var studio = window.GetPage(window.OpenTab(origin + "/second-store"));
            await WaitFor(studio, "/second-store", token);
            var secondary = (await window.BrowserProfile())!;
            Check(studio.Core!.Profile.ProfileName == secondary.ProfileName &&
                home.Core!.Profile.ProfileName == main.ProfileName &&
                await studio.Execute("localStorage.getItem('test-isolated') === null") == "true",
                "The displayed tabs use independent WebView2 storage within a single logical profile.");
            var b = secondary.CookieManager;
            Check(main.ProfileName != secondary.ProfileName && window.CurrentProfile == profile &&
                (await b.GetCookiesAsync(url)).Count == 0, "A separate space starts signed out in the same logical profile.");
            var rows = await window.SignInSitesAsync();
            Check(rows.Single(row => row.Site == site) is { CookieCount: 1, Shared: false } row &&
                row.Places.SequenceEqual(["Personal"]), "The picker groups cookie metadata by registrable site and space.");
            Check(!await window.SetSharedSignInAsync("example", true) &&
                !await window.SetSharedSignInAsync("not-present.example", true), "Cannot share a suffix or a missing site.");
            Check(await window.SetSharedSignInAsync(site, true), "The selected site can follow this profile's spaces.");
            var copy = (await b.GetCookiesAsync(url)).Single();
            Check(copy.Value == "first" && copy.IsSecure && copy.IsHttpOnly && copy.IsSession &&
                copy.SameSite == CoreWebView2CookieSameSiteKind.Strict &&
                (await b.GetCookiesAsync("https://" + otherSite)).Count == 0 &&
                (await b.GetCookiesAsync("https://sub." + host)).Count == 0,
                "Only the selected site's cookie follows, with its original attributes and host-only scope.");
            var hidden = window.GetPage(window.OpenTab(origin + "/sign-in-private", isPrivate: true));
            await WaitFor(hidden, "/sign-in-private", token);
            Check(hidden.Core!.Profile.IsInPrivateModeEnabled &&
                (await hidden.Core.CookieManager.GetCookiesAsync(url)).Count == 0 &&
                (await window.SignInSitesAsync()).Count == 0 && !await window.SetSharedSignInAsync(site, false),
                "A private tab neither participates in sharing nor changes site choices.");
            window.Select(studio.Tab);
            window.ChangeSpace(other);
            Check((await (await window.BrowserProfile())!.CookieManager.GetCookiesAsync(url)).Count == 0 &&
                (await window.SignInSitesAsync()).Count == 0, "Sharing never crosses logical profiles.");
            window.ChangeSpace(apart);
            Set(b, "example", "renewed", host);
            await window.PrepareSharedSignInsAsync(profile, secondary.ProfileName);
            Check((await a.GetCookiesAsync(url)).Single().Value == "renewed", "A later change follows in either direction.");
            a.DeleteAllCookies();
            Check((await a.GetCookiesAsync(url)).Count == 0, "Sign-out removed the chosen sign-in at its origin.");
            await window.PrepareSharedSignInsAsync(profile, profile);
            Check((await b.GetCookiesAsync(url)).Count == 0, "Sign-out removes the other space's copy.");
            Set(a, "example", "another", host);
            await window.PrepareSharedSignInsAsync(profile, profile);
            Check(await window.SetSharedSignInAsync(site, false), "Stop sharing.");
            b.DeleteAllCookies();
            await window.PrepareSharedSignInsAsync(profile, secondary.ProfileName);
            Check((await a.GetCookiesAsync(url)).Single().Value == "another", "Unshared stores retain independent sign-ins.");
        }
        finally
        {
            (app.Prefs.UsesSpaces, app.Prefs.PrivateTabsInSeparateWindow) = saved;
            if (!window.IsClosed) window.CloseRequested();
        }
    }
}
