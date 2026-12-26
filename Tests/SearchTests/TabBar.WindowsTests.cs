using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseTabBar(App app, CancellationToken token)
    {
        var p = app.Prefs;
        var saved = (p.Layout, p.Sidebar, p.SidebarWidth, p.ArcSidebar, p.CompactTabStrip, p.RoomyTabs,
            p.RoomySquares, p.HighContrastTabs, p.DimSleepingTabs, p.DimWaitingPins, p.PinColours,
            p.HideSidebarUntilHover, p.Narrowed, p.AlwaysShowAddress, p.HideNewTabButton, p.ListPins,
            p.SiteIcons, p.SidebarOnRight, p.PinSize, p.ShowSidebarButton, p.ShowAddressOnActiveTab, p.InstantMotion);
        p.Layout = TabLayout.AcrossTop;
        p.Sidebar = SidebarState.Full;
        p.SidebarWidth = 281;
        p.ArcSidebar = p.CompactTabStrip = p.HideSidebarUntilHover = p.Narrowed = p.SidebarOnRight = false;
        p.HideNewTabButton = p.AlwaysShowAddress = p.SiteIcons = p.ShowAddressOnActiveTab = false;
        p.PinColours = p.DimWaitingPins = p.HighContrastTabs = false;
        p.RoomySquares = p.RoomyTabs = p.ShowSidebarButton = p.ListPins = p.DimSleepingTabs = true;
        p.InstantMotion = true;
        p.PinSize = PinSize.Compact;
        var pins = Enumerable.Range(1, 9).Select(i =>
        {
            var pin = new Tab { Name = $"Tile {i}", Url = $"http://127.0.0.1/pin{i}", Waiting = true };
            pin.SetPin(true);
            return pin;
        }).ToArray();
        var pages = Enumerable.Range(1, 2).Select(i =>
            new Tab { Name = $"Waiting page {i}", Url = $"http://127.0.0.1/tab{i}", Waiting = true }).ToArray();
        var blank = new Tab { Name = "Blank page" };
        var current = new Tab { Name = "Current" };
        var space = new Workspace
        {
            Name = "Strip", Profile = "Strip-" + Guid.NewGuid().ToString("N"),
            Tabs = [.. pins, .. pages, blank, current], ActiveId = current.Id
        };
        var win = app.OpenWindow(new WindowSession { Width = 1218, Height = 774, Spaces = [space], SpaceId = space.Id });
        Button Find(Tab tab) => VisualChildren(win).OfType<Button>().First(b =>
            b.IsVisible && AutomationProperties.GetName(b) == tab.Label);
        Rect Bounds(FrameworkElement element) =>
            new(element.TranslatePoint(new Point(), win), new Size(element.ActualWidth, element.ActualHeight));
        TextBlock Text(Tab tab) => VisualChildren(Find(tab)).OfType<TextBlock>().First(t => t.Text == tab.Label);
        Border Letter(Tab tab) => VisualChildren(Find(tab)).OfType<Border>().First(b => b.Child is TextBlock);
        Border LivePill() => VisualChildren(win).OfType<Border>()
            .Single(b => AutomationProperties.GetAutomationId(b) == "StripActivePill");
        ScrollViewer Strip() => VisualChildren(win).OfType<ScrollViewer>()
            .Single(b => AutomationProperties.GetName(b) == "Tab list");
        Button Plus() => VisualChildren(Strip()).OfType<Button>()
            .Single(b => AutomationProperties.GetName(b) == "New tab (Ctrl+T)");
        async Task Layout(bool rebuild = true)
        {
            if (rebuild) win.RefreshPreferences();
            await Idle(win, token);
            win.UpdateLayout();
            await Idle(win, token);
        }
        try
        {
            await Layout();
            var wide = Bounds(Find(pages[0]));
            var pin = Bounds(Find(pins[0]));
            Check(pin.Width == 30 && pin.Height == 28 && Math.Abs(pin.Top - 12) < 1 &&
                Math.Abs(Bounds(Find(pins[1])).Left - pin.Right - 2) < 1,
                "Top pins are 30 by 28, two points apart in the 52-point band.");
            Check(VisualChildren(win).OfType<Border>().Single(b => AutomationProperties.GetAutomationId(b) ==
                "StripPinLine").ActualHeight == 20, "The pin separator is vertical in the horizontal strip.");
            Check(wide.Width is > 104 and <= 187 && Math.Abs(wide.Top - 12) < 1 && wide.Height == 28 &&
                Math.Abs(Bounds(Find(pages[1])).Width - wide.Width) <= 1 && Text(pages[0]).FontSize == 12.5 &&
                Text(pages[0]).IsVisible && Letter(pages[0]).Width == 15 && Letter(pages[0]).Opacity == .45 &&
                Text(pages[0]).Opacity == .45 && Text(blank).Opacity == 1,
                $"Roomy columns preserve strip type and dim waiting pages only. Got bounds {wide}, size {Text(pages[0]).FontSize}, visibility {Text(pages[0]).IsVisible}, mark {Letter(pages[0]).Width} at {Letter(pages[0]).Opacity}, title {Text(pages[0]).Opacity}, blank {Text(blank).Opacity}.");

            Check(Bounds(LivePill()) == Bounds(Find(current)) && !LivePill().IsHitTestVisible &&
                Strip().ScrollableWidth < .5 && Math.Abs(Bounds(Plus()).Left - Bounds(Find(current)).Right - 4) <= 1,
                "The active pill sits behind the selected tab, and the short run puts New Tab immediately after it.");
            p.InstantMotion = false;
            win.Select(blank, focus: false);
            await Layout(false);
            if (SystemParameters.ClientAreaAnimation)
                Check(((TranslateTransform)LivePill().RenderTransform).HasAnimatedProperties,
                    "The live background moves between tabs in the same space.");
            p.InstantMotion = true;
            win.Select(current, focus: false);
            await Layout(false);
            Check(Bounds(LivePill()) == Bounds(Find(current)), "Reduced motion places the active background immediately.");

            win.Width = 750;
            await Layout(false);
            Check(Bounds(Find(pages[0])).Width is >= 36 and < 104 && !Text(pages[0]).IsVisible &&
                Letter(pages[0]).IsVisible && Bounds(Find(pins[0])).Width == 30,
                "Window resizing compacts loose tabs down to their marks without shrinking the pinned run.");
            win.Width = 1218;
            p.CompactTabStrip = true;
            p.DimSleepingTabs = false;
            p.DimWaitingPins = p.HighContrastTabs = true;
            await Layout();
            Check(Math.Abs(Bounds(Find(current)).Top - 4) < 1 && Text(pages[0]).IsVisible &&
                Text(pages[0]).Opacity == 1 && Letter(pages[0]).Opacity == 1 &&
                Letter(pins[0]).Opacity == .45 && Find(pins[0]).Opacity == 1,
                "Expanding restores titles. The compact strip centers pills at 18 and waiting pins dim only their marks.");

            p.Layout = TabLayout.Sidebar;
            p.DimSleepingTabs = true;
            await Layout();
            var tiles = pins.Select(tab => Bounds(Find(tab))).ToArray();
            Check(tiles.Select((tile, index) => Math.Abs(tile.Top - (52 + 48 * (index / 3))) < 1 &&
                Math.Abs(tile.Left - (10 + 265d / 3 * (index % 3))) <= 1 &&
                Math.Abs(tile.Width - 253d / 3) <= 1 && tile.Height == 44).All(fits => fits),
                "The reference 281-point sidebar balances nine roomy tiles into a three by three grid.");
            Check(Letter(pages[0]).Width == 17 && Text(pages[0]).FontSize == 14 && Text(blank).Opacity == 1 &&
                Math.Abs(Bounds(Text(pages[0])).Left - 45) < 1 && Math.Abs(Letter(pins[0]).Width - 44d * 16 / 34) < .01,
                "Roomy rows use a 17-point letter and an eight-point gap. Square marks scale with their height.");
            if (!SystemParameters.HighContrast)
                Check(Text(pages[0]).Foreground == Find(pages[0]).FindResource("Ink") &&
                    ((TextBlock)Letter(pins[0]).Child).Foreground == Find(pins[0]).FindResource("Ink"),
                    "High contrast uses the text ink for both resting labels and pin letters.");
            p.PinColours = true;
            p.HighContrastTabs = p.DimSleepingTabs = false;
            await Layout();
            Check(Letter(pins[0]).Opacity == 1 && Letter(pages[0]).Opacity == 1 && Text(pages[0]).Opacity == 1,
                "The color option keeps waiting pins undimmed, independently of sleeping page labels.");
            if (!SystemParameters.HighContrast)
                Check(Text(pages[0]).Foreground == Find(pages[0]).FindResource("RowText"),
                    "Disabling high contrast restores quiet resting ink.");

            p.Layout = TabLayout.AcrossTop;
            win.Width = 750;
            var crowded = Enumerable.Range(1, 24).Select(i => new Tab { Name = $"Extra tab {i}" }).ToArray();
            space.Tabs.AddRange(crowded);
            win.Select(crowded[^1], focus: false);
            await Layout(false);
            var strip = Strip();
            var plus = Bounds(Plus());
            Check(strip.ScrollableWidth > 72 && strip.HorizontalOffset > 0 &&
                Bounds(Find(crowded[^1])).Right <= plus.Left + 1,
                $"Overflow reveals a newly selected tab and keeps New Tab outside its viewport. Offset {strip.HorizontalOffset}, last tab {Bounds(Find(crowded[^1]))}, plus {plus}.");
            strip.ScrollToLeftEnd();
            await Layout(false);
            Check(strip.HorizontalOffset < .5 && Bounds(Plus()) == plus,
                "Scrolling to the other end leaves the New Tab button in place.");
            win.RefreshPreferences();
            await Layout(false);
            Check(Strip().HorizontalOffset < .5, "A chrome refresh preserves a manually scrolled position.");

            win.Width = 1120;
            space.Tabs.RemoveAll(crowded.Contains);
            win.Select(current, focus: false);
            await Layout(false);
            var closing = Find(pages[0]);
            var neighbour = Find(pages[1]);
            var before = neighbour.ActualWidth;
            var cross = VisualChildren(closing).OfType<Button>()
                .Single(b => AutomationProperties.GetName(b) == "Close " + pages[0].Label);
            Check(cross.ActualWidth == 30 && cross.Opacity == 1 &&
                cross.IsHitTestVisible == (closing.IsMouseOver || cross.IsKeyboardFocused) &&
                VisualChildren(cross).OfType<Border>().Any(disc => disc.Width == 15 && disc.Height == 15),
                $"A titled tab reserves a larger close hit target and arms it on hover or focus. Width {cross.ActualWidth}, tab width {closing.ActualWidth}.");
            cross.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Layout(false);
            Check(Find(pages[1]).ActualWidth == before, "Closing from the strip holds the other widths for another click.");
            await Task.Delay(600, token);
            await Layout(false);
            Check(Find(pages[1]).ActualWidth > before, "The remaining tabs regain unused width after closing stops.");
        }
        finally
        {
            win.Close();
            (p.Layout, p.Sidebar, p.SidebarWidth, p.ArcSidebar, p.CompactTabStrip, p.RoomyTabs,
                p.RoomySquares, p.HighContrastTabs, p.DimSleepingTabs, p.DimWaitingPins, p.PinColours,
                p.HideSidebarUntilHover, p.Narrowed, p.AlwaysShowAddress, p.HideNewTabButton, p.ListPins,
                p.SiteIcons, p.SidebarOnRight, p.PinSize, p.ShowSidebarButton, p.ShowAddressOnActiveTab, p.InstantMotion) = saved;
        }
    }
}
