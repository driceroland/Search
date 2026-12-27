using System.Windows.Automation;
using ScreenPoint = System.Drawing.Point;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseTabDrag(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover, prefs.MirrorsTabs);
        prefs.Layout = TabLayout.AcrossTop;
        prefs.Sidebar = SidebarState.Full;
        prefs.HideSidebarUntilHover = prefs.MirrorsTabs = false;
        var moving = new Tab { Private = true, Url = origin + "/drag-state" };
        var left = new Tab { Name = "Left of drop" };
        var right = new Tab { Name = "Right of drop" };
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var space = new Workspace { Profile = profile, SeparateSignIns = true, Tabs = [left, moving, right], ActiveId = moving.Id };
        var source = app.OpenWindow(new WindowSession { Spaces = [space] }, show: false);
        var otherStore = app.OpenWindow(new WindowSession { Spaces = [new Workspace { Profile = profile }] }, show: false);
        var otherPrivacy = app.OpenWindow(new WindowSession
        {
            PrivateWindow = true, Spaces = [new Workspace { Id = space.Id, Profile = profile, SeparateSignIns = true }]
        }, show: false);
        BrowserWindow? torn = null;
        try
        {
            source.WindowStartupLocation = WindowStartupLocation.Manual;
            source.Left = source.Top = -30000;
            source.ShowInTaskbar = source.ShowActivated = false;
            source.Show();
            var page = source.GetPage(moving);
            await WaitFor(page, "/drag-state", token);
            var controller = page.Core!;
            await page.Execute("window.dragValue = 71; history.pushState({}, '', '#drag-history')");
            var drop = new ScreenPoint(100, 100);
            Check(!source.MoveDraggedTab(moving, otherStore, drop) && !source.MoveDraggedTab(moving, otherPrivacy, drop) &&
                source.HasLivePage(moving) && space.Tabs.Contains(moving),
                "Dropping across sign-in stores or window privacy modes leaves the tab in place.");

            torn = source.MoveToWindow(moving, drop, show: false) ?? throw new InvalidOperationException("Tab tear-off was refused.");
            torn.ShowInTaskbar = torn.ShowActivated = false;
            torn.Show();
            await Idle(torn, token);
            var dropPoint = torn.PointFromScreen(new Point(drop.X, drop.Y));
            Check(new Rect(torn.RenderSize).Contains(dropPoint), "The torn window opens over the drop point.");
            Check(torn.Active == moving && !space.Tabs.Contains(moving) && !source.HasLivePage(moving) &&
                torn.CurrentProfile == profile && torn.TwinSpace.SharesStore(space) && controller.Profile.IsInPrivateModeEnabled &&
                torn.Capture().Spaces.All(saved => saved.Tabs.All(tab => tab.Id != moving.Id)),
                "Tearing out a private tab preserves its profile and excludes it from saved sessions.");

            var row = VisualChildren(source).OfType<Button>().Single(button =>
                button.IsVisible && AutomationProperties.GetName(button) == right.Label);
            var beforeRow = row.PointToScreen(new Point(row.ActualWidth / 4, row.ActualHeight / 2));
            Check(torn.MoveDraggedTab(moving, source, new ScreenPoint((int)beforeRow.X, (int)beforeRow.Y)) &&
                space.Tabs.SequenceEqual([left, moving, right]) && source.Active == moving &&
                torn.Active is { Url: Address.Blank } && !torn.HasLivePage(moving),
                "A tab dropped back on the strip inserts beside the target and leaves a blank in its old window.");
            torn.CloseRequested();
            Check(source.GetPage(moving) == page && page.Core == controller && controller.CanGoBack &&
                await page.Execute("window.dragValue") == "71",
                "Closing the old window after a move leaves the same controller, history and script state running.");

            torn = source.MoveToWindow(moving, drop, show: false) ?? throw new InvalidOperationException("Second tear-off was refused.");
            source.CloseRequested();
            Check(torn.Active == moving && page.Core == controller && await page.Execute("window.dragValue") == "71",
                "Closing the original window cannot dispose a controller that has moved out.");
        }
        finally
        {
            if (torn is { IsClosed: false }) torn.CloseRequested();
            otherPrivacy.CloseRequested();
            otherStore.CloseRequested();
            if (!source.IsClosed) source.CloseRequested();
            (prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover, prefs.MirrorsTabs) = before;
        }
    }
}
