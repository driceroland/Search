using System.Text.Json;
using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseTidyTitles(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Tidy Titles smoke uses a test profile and a loopback fixture.");
        const string raw = "Screen sharing pill: add a shortcut to hide it by fixture-author · Pull Request #1592";
        const string tidy = "Screen sharing pill: add a";
        const string path = "/tidy-titles-fixture";
        var prefs = app.Prefs;
        var before = (prefs.TidiesTitles, prefs.HomeTiles, prefs.Layout, prefs.Sidebar, prefs.NarrowsToIcons,
            prefs.HideSidebarUntilHover, prefs.ShowAddressOnActiveTab, prefs.PrivateTabsInSeparateWindow);
        prefs.TidiesTitles = prefs.HomeTiles = true;
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.NarrowsToIcons = prefs.HideSidebarUntilHover = prefs.ShowAddressOnActiveTab = prefs.PrivateTabsInSeparateWindow = false;
        var space = new Workspace { Profile = "TidyTitles-" + Guid.NewGuid().ToString("N") };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        try
        {
            var tab = window.OpenTab(origin + path);
            var page = window.GetPage(tab);
            await WaitFor(page, path, token);
            await page.Execute("document.title = " + JsonSerializer.Serialize(raw));
            await Until(() => tab.Title == raw);
            Check(tab.Label == raw, "The WPF tab shows the original title during the settling delay.");
            // The raw title already starts with the expected words. Wait for the
            // background dispatcher pass to repaint the row as well as the caption.
            await Until(() => tab.Label == tidy && window.Title == tidy + " — Search" &&
                VisualChildren(window).OfType<TextBlock>().Any(label => label.Text == tidy));
            window.UpdateLayout();
            Check(VisualChildren(window).OfType<TextBlock>().Any(label => label.Text == tidy),
                "The visible tab row updates to the locally shortened title.");

            var offer = History.TabOffers("fixture-author 1592", space.Tabs, null).Single();
            Check(offer == tab && offer.Label == tidy, "Open-tab search matches omitted words and displays the tidy label.");
            var tabButton = VisualChildren(window).OfType<Button>()
                .First(button => AutomationProperties.GetName(button) == tidy && button.ContextMenu is not null);
            var addTile = BrowserWindow.PrepareTabMenu(tabButton)!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Add to New Tabs"));
            addTile.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            Check(window.Library.Tiles().Single().Title == TileName.Clean(raw),
                "The tab context menu saves the page's full title to the test profile.");
            Check(TidyTitles.MarkdownLink(tab) == $"[{raw}]({origin + path})",
                "The Markdown text for the clipboard uses the original title.");

            var privateTab = window.OpenTab(origin + path, isPrivate: true);
            var privatePage = window.GetPage(privateTab);
            await WaitFor(privatePage, path, token);
            await privatePage.Execute("document.title = " + JsonSerializer.Serialize(raw));
            await Until(() => privateTab.Title == raw);
            await Task.Delay(TimeSpan.FromMilliseconds(1150), token);
            Check(privateTab.Tidy is null && privateTab.Label == raw,
                "An InPrivate tab keeps its title even when an identical public title is in the cache.");

            prefs.TidiesTitles = false;
            app.RefreshTidyTitles();
            await Until(() => tab.Tidy is null && tab.Label == raw);
        }
        finally
        {
            window.CloseRequested();
            (prefs.TidiesTitles, prefs.HomeTiles, prefs.Layout, prefs.Sidebar, prefs.NarrowsToIcons,
                prefs.HideSidebarUntilHover, prefs.ShowAddressOnActiveTab, prefs.PrivateTabsInSeparateWindow) = before;
            app.RefreshTidyTitles();
        }

        async Task Until(Func<bool> done)
        {
            var end = DateTime.UtcNow.AddSeconds(5);
            while (!done() && DateTime.UtcNow < end) await Task.Delay(20, token);
            Check(done(), "The expected tidied title did not arrive in the desktop fixture.");
        }
    }
}
