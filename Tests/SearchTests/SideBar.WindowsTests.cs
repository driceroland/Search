using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSidebarVisuals(App app, CancellationToken token)
    {
        Check(app.IsTest, "Sidebar visuals use a test profile.");
        var prefs = app.Prefs;
        var before = (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.SidebarOnRight, prefs.HideSidebarUntilHover,
            prefs.ShowSidebarButton, prefs.ShowBack, prefs.ShowForward, prefs.ShowReload, prefs.AlwaysShowAddress, prefs.ArcSidebar,
            prefs.RoomyTabs, prefs.ListPins, prefs.PinFolders, prefs.PinSize, prefs.Look, prefs.UsesSpaces, prefs.SpaceButtons,
            prefs.SpacePlus, prefs.PageCard, prefs.HomeTheme, prefs.HomeColor, prefs.HomeImage, prefs.HomeTiles, prefs.NewTabFieldHigh);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.SidebarWidth = 232;
        prefs.SidebarOnRight = prefs.HideSidebarUntilHover = prefs.AlwaysShowAddress = prefs.RoomyTabs = prefs.ArcSidebar = false;
        prefs.ShowSidebarButton = prefs.ShowBack = prefs.ShowForward = prefs.ShowReload = true;
        prefs.ListPins = prefs.PinFolders = prefs.UsesSpaces = prefs.SpaceButtons = prefs.HomeTiles = true;
        prefs.SpacePlus = prefs.NewTabFieldHigh = false;
        prefs.PageCard = true;
        prefs.PinSize = PinSize.Compact;
        prefs.Look = Look.Dark;
        prefs.HomeTheme = null;
        prefs.HomeColor = prefs.HomeImage = "";

        var pins = Enumerable.Range(1, 4).Select(index =>
        {
            var tab = new Tab { Name = $"Pin {index}", Url = $"http://127.0.0.1/pin/{index}" };
            tab.SetPin(true);
            return tab;
        }).ToArray();
        var home = new Tab { Name = "Sidebar Home" };
        var folder = new TabGroup { Name = "Reference folder", PinFolder = true, Collapsed = true };
        var space = new Workspace
        {
            Name = "Reference space", Profile = "Profile-" + Guid.NewGuid().ToString("N"),
            Tabs = [.. pins, home], Groups = [folder], ActiveId = home.Id
        };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space], Width = 1040, Height = 730 });
        Button Find(string name)
        {
            var buttons = VisualChildren(window).OfType<Button>().Where(button => button.IsVisible).ToArray();
            return buttons.FirstOrDefault(button => AutomationProperties.GetName(button) == name)
                ?? throw new InvalidOperationException($"Missing sidebar button {name} (visible window: {window.IsVisible}, " +
                    $"loaded window: {window.IsLoaded}). Visible buttons: " +
                    string.Join(", ", buttons.Select(AutomationProperties.GetName)));
        }
        Point Centre(FrameworkElement element) =>
            element.TranslatePoint(new Point(element.ActualWidth / 2, element.ActualHeight / 2), window);
        Rect Bounds(FrameworkElement element) =>
            new(element.TranslatePoint(new Point(), window), new Size(element.ActualWidth, element.ActualHeight));
        async Task Layout()
        {
            await Idle(window, token);
            window.UpdateLayout();
        }

        try
        {
            await Layout();
            var names = new[] { "Close", "Minimize", "Maximize", "Fold or show tabs (Ctrl+S)", "Back (Ctrl+[)",
                "Forward (Ctrl+])", "Reload (Ctrl+R)" };
            var controls = names.Select(name => Centre(Find(name))).ToArray();
            Check(controls.All(point => Math.Abs(point.Y - controls[0].Y) < 1) &&
                controls.Zip(controls.Skip(1)).All(pair => pair.First.X < pair.Second.X),
                "Caption, fold and navigation share one ordered horizontal row.");
            Check(Math.Abs(controls[0].X - 26) < 1 && Math.Abs(controls[0].Y - 26) < 1 &&
                Math.Abs(controls[1].X - 49) < 1 && Math.Abs(controls[2].X - 72) < 1,
                "The three traffic lights match the 52-point Search title band.");
            Check(controls.Skip(3).Select((point, index) => Math.Abs(point.X - (103 + 30 * index)) < 1).All(fits => fits),
                "The fold control and three navigation buttons have four-point gaps after the lights.");
            var lights = (TrafficLights)Find("Close").Parent;
            lights.SetSnapHover(true);
            Check(lights.Colored && lights.Revealed && lights.Children.OfType<TrafficLightButton>().Select(b => b.Kind)
                .SequenceEqual([LightKind.Close, LightKind.Minimize, LightKind.Zoom]), "Snap hover lights the group in Mac order.");
            lights.SetSnapHover(false);

            var tiles = pins.Select(tab => Bounds(Find(tab.Label))).ToArray();
            Check(Math.Abs(tiles[0].Left - 9) < 1 && Math.Abs(tiles[1].Left - tiles[0].Right - 4) < 1 &&
                Math.Abs(tiles[2].Left - tiles[1].Right - 4) < 1 && Math.Abs(tiles[2].Top - tiles[0].Top) < 1 &&
                Math.Abs(tiles[3].Left - tiles[0].Left) < 1 && Math.Abs(tiles[3].Top - tiles[0].Bottom - 4) < 1,
                "The full sidebar shows three tiles across with even gutters and a left-aligned last row.");
            var heading = Find(folder.Name);
            Check(heading.ActualHeight == 28 && VisualChildren(heading).OfType<FrameworkElement>()
                .Any(item => AutomationProperties.GetAutomationId(item) == "SectionDisclosure") &&
                VisualChildren(heading).OfType<TextBlock>().Any(label => label.Text == folder.Name && label.FontWeight == FontWeights.Medium),
                "The folder heading has separate chevron, folder icon and medium label.");
            var row = Find(home.Label);
            Check(row.BorderBrush is SolidColorBrush { Color.A: 0 } &&
                Find("Minimize").BorderBrush is SolidColorBrush { Color.A: 0 },
                "Idle tabs and captions do not inherit an outline from the system button style.");
            Check(row.ActualHeight == 28 && row.Tag is CornerRadius { TopLeft: 9 },
                "The compact page row has the release height of 28 and nine-point corners.");
            Check(Math.Abs(Centre(Find(space.Name)).X - Centre(row).X) < 1, "The space button sits at the center of the sidebar.");

            if (!SystemParameters.HighContrast)
            {
                var field = Find("New tab field");
                var add = Find("Add a site");
                Check(field.Parent is Grid { Background: SolidColorBrush { Color.A: 0 } } pane &&
                    Math.Abs(field.ActualWidth - BrowserWindow.SpaceHomeField(pane.ActualWidth, pane.ActualHeight, false).Width) < 1,
                    "Default Home shows the space background through the pane and scales the centered field.");
                Check(add.ActualHeight == 28 && Math.Abs(Centre(field).X - Centre(add).X) < 1 &&
                    Bounds(add).Top > Bounds(field).Bottom, "The small Add control is centered beneath the Home address pill.");
            }

            if (!SystemParameters.HighContrast)
            {
                static Color Fill(FrameworkElement element, string key) => ((SolidColorBrush)element.FindResource(key)).Color;
                Check(Fill(row, "RowLive") == Color.FromArgb(22, 255, 255, 255) &&
                    Fill(row, "PinRest").A == 11 && Fill(row, "Muted").A == 139 && Fill(row, "Faint").A == 68,
                    "The dark card uses the translucent frame palette for tabs, tiles and quiet labels.");
                prefs.PageCard = false;
                window.RefreshPreferences();
                await Layout();
                Check(Fill(Find(home.Label), "RowLive").A == 19 && Fill(Find(pins[0].Label), "PinRest").A == 10,
                    "An edge-to-edge page uses the release's plain column palette.");
                prefs.PageCard = true;
                var current = window.ActiveProfileSpace;
                current.Color = "#005F42";
                current.Strength = SpaceStrength.Bold;
                window.RefreshPreferences();
                await Layout();
                Check(Fill(Find(home.Label), "RowLive") == Fill(Find(home.Label), "Ground") &&
                    Fill(Find(pins[0].Label), "PinRest").A == 51,
                    "A bold space gives the front row a solid ground and keeps the pins translucent.");
                prefs.ArcSidebar = true;
                prefs.RoomyTabs = true;
                prefs.Look = Look.Light;
                window.RefreshPreferences();
                await Layout();
                Check(Find(home.Label) is { ActualHeight: 36, Tag: CornerRadius { TopLeft: 10 } } &&
                    Fill(Find(home.Label), "RowLive") == Color.FromArgb(235, 255, 255, 255) &&
                    Fill(Find(pins[0].Label), "PinRest").A == 115 &&
                    Find("New tab (Ctrl+T)").ActualHeight == 36,
                    "Roomy Arc controls share their height, stronger light fill and ten-point corners.");
                prefs.ArcSidebar = prefs.RoomyTabs = false;
                prefs.Look = Look.Dark;
            }

            prefs.SidebarOnRight = true;
            window.RefreshPreferences();
            await Layout();
            Check(Centre(Find("Minimize")).X > window.ActualWidth / 2 &&
                Centre(Find("Minimize")).X > Centre(Find("Close")).X,
                "Moving the sidebar to the right preserves traffic light order.");
            prefs.Sidebar = SidebarState.Icons;
            window.RefreshPreferences();
            await Layout();
            await Task.Delay(300, token);
            var minimize = Centre(Find("Minimize"));
            var close = Centre(Find("Close"));
            Check(Math.Abs(minimize.X - close.X) < 1 && Math.Abs(close.Y - 22) < 1 &&
                Math.Abs(minimize.Y - 45) < 1 && Math.Abs(Centre(Find("Maximize")).Y - 68) < 1,
                "The narrow strip stacks the lights vertically with the close button at the top.");
        }
        finally
        {
            window.Close();
            (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.SidebarOnRight, prefs.HideSidebarUntilHover,
                prefs.ShowSidebarButton, prefs.ShowBack, prefs.ShowForward, prefs.ShowReload, prefs.AlwaysShowAddress, prefs.ArcSidebar,
                prefs.RoomyTabs, prefs.ListPins, prefs.PinFolders, prefs.PinSize, prefs.Look, prefs.UsesSpaces, prefs.SpaceButtons,
                prefs.SpacePlus, prefs.PageCard, prefs.HomeTheme, prefs.HomeColor, prefs.HomeImage, prefs.HomeTiles, prefs.NewTabFieldHigh) = before;
        }
    }
}
