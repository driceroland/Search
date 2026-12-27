using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePinSleepAppearance(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Pin sleep uses the private smoke profile and loopback pages.");
        var prefs = app.Prefs;
        var previous = (prefs.Layout, prefs.Sidebar, prefs.Narrowed, prefs.ListPins, prefs.ListedPinTiles,
            prefs.PinColours, prefs.DimSleepingTabs, prefs.DimWaitingPins, prefs.RingsKeptAwakeTabs,
            prefs.KeepsSitesAwake, prefs.AwakeSites, prefs.SiteNotifications, prefs.InstantMotion, prefs.SiteIcons,
            prefs.FoldToIcons, prefs.FoldStaysPut, prefs.HideSidebarUntilHover, prefs.OpenedIconPills, prefs.FloatingColumn);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.Narrowed = prefs.ListedPinTiles = prefs.PinColours = prefs.DimSleepingTabs = prefs.DimWaitingPins = false;
        prefs.ListPins = prefs.RingsKeptAwakeTabs = prefs.KeepsSitesAwake = prefs.InstantMotion = true;
        prefs.SiteNotifications = prefs.SiteIcons = false;
        prefs.AwakeSites = [];

        var front = new Tab { Name = "Sleep fixture front", Url = origin + "/pin-sleep-front" };
        var square = new Tab { Name = "Square sleep fixture", Url = origin + "/pin-sleep-square", Pinned = true, PinLetter = "S" };
        var row = new Tab { Name = "Row sleep fixture", Url = origin + "/pin-sleep-row", Pinned = true, PinnedAsRow = true };
        var shared = new SpacesExport.Pin("Shared sleep fixture", origin + "/pin-sleep-shared");
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N"), Tabs = [front, square, row], ActiveId = front.Id };
        app.Library(space.Profile).SharedPins.Add(shared);
        prefs.KeepAwake(square, true);
        var window = app.OpenWindow(new WindowSession { Spaces = [space], SpaceId = space.Id });
        try
        {
            Button Tile(string label) => VisualChildren(window).OfType<Button>().First(button => button.IsVisible &&
                AutomationProperties.GetName(button) == label);
            Border Letter(string label) => VisualChildren(Tile(label)).OfType<Border>().First(border =>
                border.Child is TextBlock && border.Width is >= 12 and <= 22 && border.Width == border.Height);
            Border? RowRing() => VisualChildren(Tile(row.Label)).OfType<Border>().SingleOrDefault(border =>
                AutomationProperties.GetAutomationId(border) == "KeptAwakeMark");
            bool SquareRing(string label) => Tile(label).BorderBrush is SolidColorBrush { Color.A: > 0 } brush &&
                brush.Opacity == (SystemParameters.HighContrast ? 1 : .2);
            async Task Refresh()
            {
                window.RefreshPreferences();
                await Idle(window, token);
            }

            await WaitFor(window.GetPage(front), "/pin-sleep-front", token);
            await Idle(window, token);
            Check(Letter(square.Label).Opacity == 1 && Letter(row.Label).Opacity == 1 && Letter(shared.Title).Opacity == 1,
                "Restored pins are full-strength by default.");
            Check(!window.HasLivePage(square) && !window.HasLivePage(row) && !SquareRing(square.Label) && RowRing() == null,
                "The site exemption cannot ring either layout while its pins are waiting for a page.");

            prefs.DimWaitingPins = true;
            await Refresh();
            Check(Letter(square.Label).Opacity == .45 && Letter(shared.Title).Opacity == .45 && Letter(row.Label).Opacity == 1,
                "Waiting squares, including shared pins, dim independently of the sleeping-row preference.");
            prefs.DimSleepingTabs = true;
            await Refresh();
            Check(Letter(row.Label).Opacity == .45 && VisualChildren(Tile(row.Label)).OfType<TextBlock>()
                .Any(title => title.Text == row.Label && title.Opacity == .45), "A waiting row dims its icon and title together.");
            prefs.PinColours = true;
            await Refresh();
            Check(Letter(square.Label).Opacity == 1 && Letter(shared.Title).Opacity == 1 && Letter(row.Label).Opacity == .45,
                "Pinned squares in colour stays full-strength without brightening pinned rows.");
            prefs.ListedPinTiles = true;
            await Refresh();
            Check(Letter(row.Label).Opacity == 1, "A listed pin uses the square colour preference when shown as a tile.");
            prefs.ListedPinTiles = prefs.PinColours = false;

            window.Select(square);
            var squarePage = window.GetPage(square);
            await WaitFor(squarePage, "/pin-sleep-square", token);
            await Idle(window, token);
            Check(!SquareRing(square.Label), "The active square has its regular live treatment.");
            window.Select(row);
            var rowPage = window.GetPage(row);
            await WaitFor(rowPage, "/pin-sleep-row", token);
            await Idle(window, token);
            var tile = Tile(square.Label);
            var edge = (Border)tile.Template.FindName("Edge", tile);
            Check(Letter(square.Label).Opacity == 1 && SquareRing(square.Label) &&
                Math.Abs(edge.BorderThickness.Left - Math.Min(tile.ActualWidth, tile.ActualHeight) * 1.25 / 34) < .001 &&
                edge.CornerRadius.Equals(tile.Tag) && !edge.IsHitTestVisible && RowRing() == null,
                "A loaded background square has a quiet grey ring that follows its own radius and scale.");

            await rowPage.Execute("window.pinnedSleepState = 'same document'; sessionStorage.setItem('pinnedSleepState', 'same session');");
            window.Select(front);
            await Idle(window, token);
            var letterRing = RowRing();
            Check(letterRing != null && letterRing.BorderBrush.Opacity == (SystemParameters.HighContrast ? 1 : .2) &&
                letterRing.BorderThickness.Left == 1.25 && letterRing.Width == Letter(row.Label).Width + 4 &&
                Canvas.GetLeft(letterRing) == -2 && Canvas.GetTop(letterRing) == -2 && !letterRing.IsHitTestVisible,
                "A background row rings its letter two points out without taking up space or intercepting clicks.");
            var core = rowPage.Core!;
            Check(await window.PutToSleep(row, manual: true) == "kept awake for this site" && !core.IsSuspended,
                "The ring corresponds to the host exemption in the real suspension path.");

            prefs.RingsKeptAwakeTabs = false;
            await Refresh();
            Check(!SquareRing(square.Label) && RowRing() == null && !core.IsSuspended,
                "Turning off rings leaves the host exempt and the page running.");
            prefs.RingsKeptAwakeTabs = true;
            prefs.KeepAwake(row, false);
            var reason = await window.PutToSleep(row, manual: true);
            Check(reason == null && core.IsSuspended && !row.Waiting, "The loaded pin really suspended. " + reason);
            prefs.KeepAwake(row, true);
            prefs.DimWaitingPins = false;
            await Refresh();
            Check(core.IsSuspended && Letter(row.Label).Opacity == .45 && RowRing() == null,
                "A suspended pin stays dim and unringed even after its site is exempted again.");

            window.Select(row);
            await Idle(window, token);
            Check(!core.IsSuspended && ReferenceEquals(window.GetPage(row).Core, core) &&
                await rowPage.Execute("window.pinnedSleepState === 'same document' && sessionStorage.getItem('pinnedSleepState') === 'same session'") == "true" &&
                Letter(row.Label).Opacity == 1 && RowRing() == null,
                "Selecting the suspended pin restores its document and session without a ring on the active row.");

            prefs.SiteIcons = true;
            await Refresh();
            await rowPage.Execute("""
                (() => {
                    const canvas = document.createElement('canvas');
                    canvas.width = canvas.height = 32;
                    const paint = canvas.getContext('2d');
                    paint.fillStyle = '#d63648';
                    paint.fillRect(0, 0, 16, 32);
                    paint.fillStyle = '#315bd9';
                    paint.fillRect(16, 0, 16, 32);
                    const link = document.createElement('link');
                    link.rel = 'icon';
                    link.href = canvas.toDataURL();
                    document.head.append(link);
                })()
                """);
            await Poll(() => rowPage.Favicon, token, "The loopback page supplied a decoded favicon.");
            window.Select(front);
            await Idle(window, token);
            if (!SystemParameters.HighContrast)
                await Poll(() => RowRing()?.BorderBrush is ImageBrush { Opacity: .55 } brush ? brush : null, token,
                    "A background row uses the favicon's colour field at 55 percent opacity.");

            var putDown = BrowserWindow.PrepareTabMenu(Tile(square.Label))!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Close tab"));
            putDown.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Idle(window, token);
            Check(square.PutDown && !window.HasLivePage(square) && Letter(square.Label).Opacity == .45 && !SquareRing(square.Label),
                "Putting down a pin dims its mark without treating it as a pin that has never been opened.");

            prefs.SiteIcons = false;
            var sharedTab = window.OpenSharedPin(shared);
            await WaitFor(window.GetPage(sharedTab), "/pin-sleep-shared", token);
            window.Select(front);
            await Idle(window, token);
            Check(Letter(shared.Title).Opacity == 1 && SquareRing(shared.Title),
                "A shared pin also rings once its kept-awake page is open behind another tab.");

            prefs.Sidebar = SidebarState.Icons;
            prefs.FoldToIcons = true;
            prefs.FoldStaysPut = prefs.HideSidebarUntilHover = prefs.OpenedIconPills = prefs.FloatingColumn = false;
            await Refresh();
            window.ShowEdgeColumn(true);
            await Idle(window, token);
            Check(window.IsFloatingColumn && VisualChildren(Tile(shared.Title)).OfType<Border>().Any(border =>
                border.ActualWidth == Metrics.iconTile && border.BorderBrush == Tile(shared.Title).BorderBrush &&
                border.BorderThickness.Left == Metrics.iconTile * 1.25 / 34), "An opened icon square keeps its ring on the icon tile.");
            prefs.OpenedIconPills = true;
            await Refresh();
            window.ShowEdgeColumn(true);
            await Idle(window, token);
            Check(window.IsFloatingColumn && !SquareRing(shared.Title), "An opened icon pill omits the ring around its square.");
            prefs.Layout = TabLayout.AcrossTop;
            await Refresh();
            Check(!SquareRing(shared.Title), "The across-top strip omits the sidebar's kept-awake ring.");
        }
        finally
        {
            (prefs.Layout, prefs.Sidebar, prefs.Narrowed, prefs.ListPins, prefs.ListedPinTiles,
                prefs.PinColours, prefs.DimSleepingTabs, prefs.DimWaitingPins, prefs.RingsKeptAwakeTabs,
                prefs.KeepsSitesAwake, prefs.AwakeSites, prefs.SiteNotifications, prefs.InstantMotion, prefs.SiteIcons,
                prefs.FoldToIcons, prefs.FoldStaysPut, prefs.HideSidebarUntilHover, prefs.OpenedIconPills, prefs.FloatingColumn) = previous;
            window.CloseRequested();
        }
    }
}
