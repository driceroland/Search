using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseAtRest(App app, string origin, CancellationToken token)
    {
        var insecure = new Uri("http://news.an-unusually-long-subdomain.bbc.co.uk:8080/story");
        var warning = AtRest.Said(insecure, always: false);
        var view = new AtRestLabel("AddressFixture") { FontSize = 13 };
        view.SetText("", warning);
        var narrow = view.Fitted(173);
        var wide = view.Fitted(500);
        Check(wide.Lead == "news.an-unusually-long-subdomain." && narrow.Lead != wide.Lead &&
            narrow.Name == "bbc.co.uk" && narrow.Tail == ":8080" && !wide.Lock,
            "The resting warning gives up the subdomain before the registrable domain or port.");
        view.SetText("", warning, compact: true);
        Check(view.Fitted(500).Lock && view.Fitted(500).Lead.Length == 0 &&
            AutomationProperties.GetName(view) == "Not secure — news.an-unusually-long-subdomain.bbc.co.uk:8080",
            "A compact warning uses an open lock and keeps the complete warning and authority accessible.");

        Check(app.IsTest && new Uri(origin).IsLoopback, "The resting address fixture uses a local test page.");
        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.Narrowed, prefs.HideSidebarUntilHover, prefs.AlwaysShowAddress,
            prefs.AddressAbovePage, prefs.ShowAddressOnActiveTab, prefs.ShowFullAddress, prefs.ShowsTabMemory, prefs.PaneToolbars);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.Narrowed = prefs.HideSidebarUntilHover = prefs.ShowsTabMemory = prefs.PaneToolbars = false;
        prefs.AlwaysShowAddress = prefs.AddressAbovePage = prefs.ShowAddressOnActiveTab = true;
        prefs.ShowFullAddress = false;
        var window = app.OpenWindow(new WindowSession { Width = 1100, Height = 750 });
        try
        {
            const string path = "/at-rest-fixture";
            var tab = window.OpenTab(origin + path);
            await WaitFor(window.GetPage(tab), path, token);
            await Idle(window, token);
            var site = AtRest.Of(new Uri(origin))!.Text;
            var tabAddress = Control("TabRestAddress");
            var title = Ancestor<TextBlock>(tabAddress);
            var row = Ancestor<DockPanel>(title);
            Check(AutomationProperties.GetName(tabAddress) == site &&
                AutomationProperties.GetName(Control("AddressLineLabel")) == new Uri(origin).Host,
                "The selected tab keeps the port while the site-only field shows just the host.");
            row.RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice, 0) { RoutedEvent = Mouse.MouseEnterEvent });
            Check(title.Text == tab.Label, "The pointer reveals the tab title in the same row.");
            row.RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice, 0) { RoutedEvent = Mouse.MouseLeaveEvent });
            window.UpdateLayout();
            Check(ReferenceEquals(tabAddress, Control("TabRestAddress")), "The address returns after hover.");

            window.FocusAddress(false);
            await Idle(window, token);
            Check(CurrentTabAddress() == null, "The tab reports its title while its address is edited.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            prefs.ShowAddressOnActiveTab = false;
            prefs.ShowFullAddress = true;
            window.RefreshPreferences();
            await Idle(window, token);
            Check(CurrentTabAddress() == null && AutomationProperties.GetName(Control("AddressLineLabel")) == origin + path,
                "Turning off the tab setting restores the title while the resting field follows its own full-address setting.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.Layout, prefs.Sidebar, prefs.Narrowed, prefs.HideSidebarUntilHover, prefs.AlwaysShowAddress,
                prefs.AddressAbovePage, prefs.ShowAddressOnActiveTab, prefs.ShowFullAddress, prefs.ShowsTabMemory, prefs.PaneToolbars) = saved;
        }

        AtRestLabel Control(string id) => VisualChildren(window).OfType<AtRestLabel>()
            .Single(child => child.IsVisible && AutomationProperties.GetAutomationId(child) == id);
        AtRestLabel? CurrentTabAddress() => VisualChildren(window).OfType<AtRestLabel>()
            .FirstOrDefault(child => child.IsVisible && AutomationProperties.GetAutomationId(child) == "TabRestAddress");

        static T Ancestor<T>(DependencyObject child) where T : DependencyObject
        {
            for (var parent = VisualTreeHelper.GetParent(child); parent != null; parent = VisualTreeHelper.GetParent(parent))
                if (parent is T match) return match;
            throw new InvalidOperationException($"The resting label has no {typeof(T).Name} ancestor.");
        }
    }
}
