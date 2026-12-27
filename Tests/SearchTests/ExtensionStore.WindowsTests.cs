using System.Text;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseExtensionStore(App app, CancellationToken token)
    {
        const string id = "ddkjiahejlhfcafbddmgiahcphecmpfh";
        const string other = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
        const string origin = "https://chromewebstore.google.com";
        var listing = new Uri(origin + "/detail/store-fixture/" + id);
        var sameListing = new Uri(listing + "?hl=fr");
        Check(ExtensionStore.ListingId(listing, sameListing) == id, "The Store action takes the ID from the current HTTPS listing.");
        foreach (var sender in new[] { origin + "/detail/" + other, ExtensionStore.Home,
                     "https://chromewebstore.google.com.example.org/detail/" + id,
                     "https://chromewebstore.google.com:444/detail/" + id,
                     "https://user@chromewebstore.google.com/detail/" + id,
                     "http://chromewebstore.google.com/detail/" + id })
            Check(ExtensionStore.ListingId(listing, new Uri(sender)) == null, "The Store action rejects a different listing or origin.");
        Check(ExtensionStore.ListingId(new Uri(ExtensionStore.Home), listing) == null,
            "A Store category page cannot request an install.");

        var savedCategory = app.Prefs.SettingsPage;
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            window.ShowSettingsCategory("Extensions");
            await Idle(window, token);
            Invoke(window, "Add extension…");
            await Poll(() => window.Active is { Url: ExtensionStore.Home } tab ? tab : null, token,
                "The Add extension button did not open the Chrome Web Store.");

            var page = window.GetPage(window.Active!);
            await page.StartAsync().WaitAsync(token);
            var core = page.Core ?? throw new InvalidOperationException("WebView2 failed to initialize the Store fixture.");
            core.AddWebResourceRequestedFilter(listing.AbsoluteUri, CoreWebView2WebResourceContext.Document,
                CoreWebView2WebResourceRequestSourceKinds.Document);
            core.WebResourceRequested += (_, args) =>
            {
                if (args.Request.Uri != listing.AbsoluteUri) return;
                var html = new MemoryStream(Encoding.UTF8.GetBytes("<!doctype html><h1>Store fixture</h1>"));
                args.Response = app.Runtime.CreateWebResourceResponse(html, 200, "OK", "Content-Type: text/html; charset=utf-8");
            };
            page.Navigate(listing);
            await WaitFor(page, listing.AbsolutePath, token);
            Check(await page.Execute("document.querySelector('h1 + button')?.textContent") == "\"Add to Search\"",
                "Search places its install action next to the Store listing title.");
            await page.Execute("history.pushState(null, '', '/category/extensions'); document.body.append(document.createElement('span'));");
            Check(await page.Execute("document.querySelector('h1 + button') === null") == "true",
                "The action disappears when the Store navigates to a category within the same document.");
        }
        finally
        {
            app.Prefs.SettingsPage = savedCategory;
            window.CloseRequested();
        }
    }
}
