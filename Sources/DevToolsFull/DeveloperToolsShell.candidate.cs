// Generated from Sources/DevToolsFull/DeveloperToolsShell.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperDrawerTool
{
    console,
    search,
    networkConditions,
    requestBlocking,
    coverage,
    cssOverview,
    issues,
    developerResources,
    quickSource,
}

internal static class DeveloperDrawerToolRawValues
{
    public static string RawValue(DeveloperDrawerTool value) => value switch
    {
        DeveloperDrawerTool.console => "Console",
        DeveloperDrawerTool.search => "Search",
        DeveloperDrawerTool.networkConditions => "Network conditions",
        DeveloperDrawerTool.requestBlocking => "Network request blocking",
        DeveloperDrawerTool.coverage => "Coverage",
        DeveloperDrawerTool.cssOverview => "CSS overview",
        DeveloperDrawerTool.issues => "Issues",
        DeveloperDrawerTool.developerResources => "Developer resources",
        DeveloperDrawerTool.quickSource => "Quick source",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperPanelLayout(List<DeveloperPanel> order)
{
    public List<DeveloperPanel> shown
    {
        get
        {
            return order.filter((__swiftArg1_0) => ((!closed.contains)(__swiftArg1_0) && (!inDrawer.contains)(__swiftArg1_0)));
        }
    }
}

internal static class DeveloperDrawerLayout
{
    public static readonly double minimum = 60;

    public static readonly double panelMinimum = 60;

    public static double height(double proposed, double @in)
    {
        return Math.Min(Math.Max(minimum, proposed), Math.Max(minimum, (@in - panelMinimum)));
    }
}

internal static class DeveloperToolsZoom
{
    public static readonly List<double> levels = new List<double> { 0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3 };

    public static double zoomed(double scale, long by)
    {
        if (!((by != 0)))
        {
            return 1;
        }
        var nearest = (levels.indices.min((__swiftArg3_0, __swiftArg3_1) => (Math.Abs((levels[__swiftArg3_0] - scale)) < Math.Abs((levels[__swiftArg3_1] - scale)))) ?? 5);
        var index = Math.Min(Math.Max(0, (nearest + (((by > 0) ? 1 : (-1))))), (levels.count - 1));
        return levels[index];
    }
}

internal record struct DeveloperCommandMenuState(string query, long selection = 0);

internal sealed class DeveloperToolsShell : ObservableObject
{
    private static readonly string drawerOpenKey = "developerTools.drawer.open";

    private static readonly string drawerTabsKey = "developerTools.drawer.tabs";

    private static readonly string drawerSelectionKey = "developerTools.drawer.selection";

    private static readonly string drawerHeightKey = "developerTools.drawer.height";

    private static readonly string scaleKey = "developerTools.zoom";

    private static readonly string orderKey = "developerTools.panels.order";

    private static readonly string closedKey = "developerTools.panels.closed";

    private static readonly string inDrawerKey = "developerTools.panels.inDrawer";

    private static readonly string numberKeysKey = "developerTools.numberKeysSwitchPanels";

    public double drawerHeight = () => { var saved = DevDefaults.store.@double(forKey: DeveloperToolsShell.drawerHeightKey); return ((saved > 0) ? checked((double)(saved)) : 180); }();

    public double scale = () => { var saved = DevDefaults.store.@double(forKey: DeveloperToolsShell.scaleKey); return ((saved > 0) ? checked((double)(saved)) : 1); }();

    public bool sourcesNavigatorHidden = false;

    public bool sourcesDebuggerHidden = false;

    public DeveloperCommandMenuState? commandMenu;

    public bool settingsShown = false;

    public void showSettings(DeveloperSettingsSection section)
    {
        settingsSection = section;
        settingsShown = true;
    }

    public void toggleDrawer()
    {
        drawerOpen.toggle();
    }

    public void showDrawer(DeveloperDrawerItem item)
    {
        if ((!drawerTabs.contains)(item))
        {
            drawerTabs.append(item);
        }
        drawerSelection = item;
        drawerOpen = true;
    }

    public void closePanel(DeveloperPanel panel)
    {
        if (!(panel.closeable))
        {
            return;
        }
        panels.closed.insert(panel);
    }

    public void zoom(long by)
    {
        scale = DeveloperToolsZoom.zoomed(scale, by: by);
    }

    public void showCommandMenu(string prefix)
    {
        commandMenu = new DeveloperCommandMenuState(query: prefix);
    }
}
