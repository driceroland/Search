using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseToolbarColours(App app, string origin, CancellationToken token)
    {
        if (!app.IsTest || !new Uri(origin).IsLoopback) throw new InvalidOperationException("Toolbar tests need local pages.");
        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.Narrowed, prefs.AlwaysShowAddress, prefs.AddressAbovePage,
            prefs.ShowFullAddress, prefs.PageColourAddress, prefs.AddressWidth, prefs.HideSidebarUntilHover,
            prefs.LazyTabs, prefs.PinColours, prefs.SiteIcons, prefs.ShowSidebarButton, prefs.PaneToolbars);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.Narrowed = prefs.HideSidebarUntilHover = prefs.LazyTabs = prefs.PaneToolbars = false;
        prefs.AlwaysShowAddress = prefs.AddressAbovePage = prefs.ShowSidebarButton = true;
        var window = app.OpenWindow(new WindowSession { Width = 1180, Height = 750 });
        Border? Strip() => VisualChildren(window).OfType<Border>().FirstOrDefault(b =>
            AutomationProperties.GetAutomationId(b) == "PageToolbar");
        Button Field() => VisualChildren(window).OfType<Button>().First(b =>
            AutomationProperties.GetName(b) == "Address (Ctrl+L)");
        async Task Refresh()
        {
            window.RefreshPreferences();
            await Idle(window, token);
        }
        try
        {
            var first = window.OpenTab(origin + "/toolbar-start");
            await WaitFor(window.GetPage(first), "/toolbar-start", token);
            foreach (var siteOnly in new[] { true, false })
            {
                prefs.ShowFullAddress = prefs.PageColourAddress = !siteOnly;
                await Refresh();
                var path = siteOnly ? "/site-only" : "/full-address";
                var tab = window.OpenTab(origin + path, foreground: false);
                var page = window.GetPage(tab);
                await WaitFor(page, path, token);
                await page.Execute("""
                    document.documentElement.style.background='white';
                    document.body.style.cssText='background:white;margin:0';
                    document.body.innerHTML='<header style="height:60px;background:black"><div style="width:8%;height:100%;background:white"></div></header>';
                    """);
                Check(page.PageColor == null, "A background page has no provisional white tint.");
                window.Select(tab);
                await Idle(window, token);
                if (!SystemParameters.HighContrast)
                {
                    for (var n = 0; n < 100 && page.PageColor != 0; n++) await Task.Delay(35, token);
                    Check(page.PageColor == 0 && Strip()?.Background is SolidColorBrush { Color: var color } && color == Colors.Black,
                        "The toolbar takes the dark page header when a background page attaches.");
                    var label = VisualChildren(Field()).OfType<Control>()
                        .Single(c => AutomationProperties.GetAutomationId(c) == "AddressLineLabel");
                    Check(label.Foreground is SolidColorBrush { Color: var ink } && ink == Colors.White,
                        "A dark header takes light ink.");
                }
                Check(AutomationProperties.GetHelpText(Field()).Contains(path) == !siteOnly,
                    "Using the page colour independently leaves the full address visible.");
                window.Select(first);
            }

            window.ExecuteCommand("view.toolbar");
            await Idle(window, token);
            Check(!prefs.AlwaysShowAddress && Strip() == null, "Show Toolbar toggles the address line off.");
            window.ExecuteCommand("view.toolbar");
            await Idle(window, token);
            Check(prefs.Toolbar && Strip() != null, "Show Toolbar puts the line above the page.");
            prefs.Layout = TabLayout.AcrossTop;
            foreach (var width in new[] { AddressWidth.Small, AddressWidth.Medium })
            {
                prefs.AddressWidth = width;
                await Refresh();
                Check(Strip() == null && Field().Width == prefs.AddressLineWidth,
                    "The address moves to the tab strip at the chosen width.");
            }
            prefs.Layout = TabLayout.Sidebar;
            await ExerciseIconBackdrop(window, first, token);
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            (prefs.Layout, prefs.Sidebar, prefs.Narrowed, prefs.AlwaysShowAddress, prefs.AddressAbovePage,
                prefs.ShowFullAddress, prefs.PageColourAddress, prefs.AddressWidth, prefs.HideSidebarUntilHover,
                prefs.LazyTabs, prefs.PinColours, prefs.SiteIcons, prefs.ShowSidebarButton, prefs.PaneToolbars) = saved;
        }
    }
}
