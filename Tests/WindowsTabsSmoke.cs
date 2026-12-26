using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseTabPlacement(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var space = window.SpaceRows.Single(row => row.Tabs.Contains(window.Active!));
        var active = window.Active!;
        var source = window.GetPage(active);
        app.Prefs.GroupControlLinks = true;
        await source.Execute("""
            (() => {
                const link = document.createElement('a');
                link.href = '/grouped-link';
                link.style.cssText = 'position:fixed;inset:0;z-index:9999;background:white';
                link.textContent = 'Grouped page';
                document.body.appendChild(link);
            })()
            """);
        foreach (var action in new[] { "mousePressed", "mouseReleased" })
            await source.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                $$"""{"type":"{{action}}","x":20,"y":20,"button":"left","modifiers":2,"clickCount":1}""").WaitAsync(token);
        for (var n = 0; n < 60 && active.GroupId == null; n++) await Task.Delay(50, token);
        var opened = space.Tabs.Single(tab => tab.Url == origin + "/grouped-link");
        Check(window.Active == active && active.GroupId != null && opened.GroupId == active.GroupId,
            "Ctrl-click creates a group and keeps the originating page selected.");
        window.Select(opened);
        await WaitFor(window.GetPage(opened), "/grouped-link", token);
        app.Prefs.NewTabAfterCurrent = true;
        Check(window.RunShortcut(Key.T, ModifierKeys.Control), "New tab shortcut is available.");
        await Idle(window, token);
        var first = window.Active!;
        Check(first.GroupId == null && first.Url == Address.Blank, "A new tab stays outside the group.");
        var field = VisualChildren(window).OfType<TextBox>().Single(box =>
            box.IsVisible && AutomationProperties.GetName(box) == "Search or enter an address");
        field.Text = "draft words";
        window.RunShortcut(Key.T, ModifierKeys.Control);
        await Idle(window, token);
        var next = window.Active!;
        Check(next != first && first.Draft == "draft words", "Ctrl+T preserves the original tab's draft.");
        window.RunShortcut(Key.T, ModifierKeys.Control);
        await Idle(window, token);
        Check(window.Active == next, "Ctrl+T reuses an empty tab.");
        window.Select(first);
        await Idle(window, token);
        Check(VisualChildren(window).OfType<TextBox>().Any(box => box.IsVisible && box.Text == "draft words"),
            "The original draft is visible when reselected.");
        window.RunShortcut(Key.Escape, ModifierKeys.None);
        var slow = window.OpenTab(origin + "/loading");
        var page = window.GetPage(slow);
        await page.StartAsync().WaitAsync(token);
        while (!page.Loading) await Task.Delay(20, token);
        Check(!window.RunShortcut(Key.Escape, ModifierKeys.None) && page.Loading, "Escape leaves a page loading by default.");
        app.Prefs.EscapeStopsLoading = true;
        Check(window.RunShortcut(Key.Escape, ModifierKeys.None), "Escape requests a stop when enabled.");
        for (var n = 0; n < 80 && page.Loading; n++) await Task.Delay(25, token);
        Check(!page.Loading, "The delayed WebView2 navigation stopped.");
        var layout = app.Prefs.Layout;
        app.Prefs.Layout = TabLayout.AcrossTop;
        app.Prefs.ShowBack = true;
        foreach (var compact in new[] { false, true })
        {
            app.Prefs.CompactTabStrip = app.Prefs.NavigationOnLeft = compact;
            window.RefreshPreferences();
            await Idle(window, token);
            var back = VisualChildren(window).OfType<Button>()
                .Single(button => button.IsVisible && AutomationProperties.GetName(button) == "Back (Ctrl+[)");
            var navigation = (StackPanel)back.Parent;
            var strip = (DockPanel)navigation.Parent;
            Check(DockPanel.GetDock(navigation) == (compact ? Dock.Left : Dock.Right), "Navigation follows toolbar placement.");
            Check(strip.Margin.Top + strip.Margin.Bottom == (compact ? 2 : 11), "The short tab bar removes nine pixels of padding.");
        }
        app.Prefs.Layout = TabLayout.Sidebar;
        var group = space.Groups.Single(item => item.Id == active.GroupId);
        var sidebar = app.Prefs.Sidebar;
        foreach (var (enabled, icons, color, collapsed) in new[]
            { (true, false, 2, false), (false, false, 2, false), (true, true, 2, false),
                (true, false, 0, false), (true, false, 2, true) })
        {
            group.FolderColour = color;
            group.Collapsed = collapsed;
            app.Prefs.ShowGroupColourBelowTabs = enabled;
            app.Prefs.Sidebar = icons ? SidebarState.Icons : SidebarState.Full;
            window.RefreshPreferences();
            await Idle(window, token);
            var inset = VisualChildren(window).OfType<Border>().SingleOrDefault(item =>
                AutomationProperties.GetAutomationId(item) == "GroupInset-" + group.Id);
            Check((inset?.ActualHeight ?? 0) == (enabled && !icons && color > 0 && !collapsed ? 4 : 0),
                "Only expanded, colored groups in the full sidebar reserve the four-pixel group inset.");
        }
        group.Collapsed = false;
        app.Prefs.Sidebar = sidebar;
        app.Prefs.Layout = layout;
        window.RefreshPreferences();
    }
}
