using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseDownloadsVisuals(App app, CancellationToken token)
    {
        Check(app.IsTest, "Downloads visuals use an isolated test profile.");
        CheckDownloadsPlacement();
        await ExerciseScreenshotWatcher(app, token);
        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.SidebarWidth, prefs.AlwaysShowAddress,
            prefs.AddressAbovePage, prefs.HideSidebarUntilHover, prefs.ButtonsAtTop,
            prefs.AlwaysShowDownloads, prefs.DownloadsOpening, prefs.SidePanelWidth, prefs.InstantMotion, prefs.Look,
            prefs.DownloadIcons, prefs.PreviewMarkdown);
        prefs.Layout = TabLayout.AcrossTop;
        prefs.Sidebar = SidebarState.Full;
        prefs.SidebarOnRight = false;
        prefs.HideSidebarUntilHover = false;
        prefs.AlwaysShowDownloads = false;
        prefs.DownloadsOpening = DownloadsOpening.Floating;
        prefs.SidePanelWidth = 367;
        prefs.InstantMotion = true;
        prefs.Look = Look.Dark;

        var tab = new Tab { Name = "Downloads visual test" };
        var space = new Workspace { Profile = "Profile-" + Guid.NewGuid().ToString("N"), Tabs = [tab], ActiveId = tab.Id };
        // A real desktop click or pointer over a row can dismiss or change the
        // card while the fixture is resizing it. Route our own input offscreen.
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space], Width = 1040, Height = 720 }, show: false);
        window.ShowInTaskbar = window.ShowActivated = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        var area = (Grid)window.Content;
        var field = new TextBox
        {
            Text = "Page focus", Width = 90, HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        };
        Panel.SetZIndex(field, 105);
        area.Children.Add(field);
        var history = window.Library.Downloads;

        Button Door() => VisualChildren(window).OfType<Button>().Single(button =>
            AutomationProperties.GetName(button) == "Downloads (Ctrl+Shift+J)");
        DownloadsPanel List() => VisualChildren(window).OfType<DownloadsPanel>().Single();
        Rect Bounds(FrameworkElement element) => new(element.TranslatePoint(default, area), element.RenderSize);
        async Task LayoutDownloads()
        {
            await Idle(window, token);
            window.UpdateLayout();
        }

        try
        {
            await LayoutDownloads();
            Check(!Door().IsVisible, "An empty idle Downloads button stays hidden.");
            window.Activate();
            Check(field.Focus(), "The page focus fixture received keyboard focus before opening Downloads.");
            var focus = Keyboard.FocusedElement;
            window.ShowDownloads();
            await LayoutDownloads();
            var list = List();
            var card = (CardEdge)list.Parent;
            var empty = Bounds(card);
            var anchor = Bounds(Door());
            Check(Door().IsVisible && Math.Abs(empty.Width - prefs.SidePanelWidth) <= 1 &&
                Math.Abs(empty.Top - anchor.Bottom - DownloadsPlacement.Gap) <= 1 &&
                empty.Height >= 120 && empty.Height < area.ActualHeight / 2,
                "The empty floating card uses panel width and sits below the formerly hidden button.");
            Check(card.CornerRadius.TopLeft == Design.CardRadius && card.RenderTransform == Transform.Identity &&
                card.Opacity == 1 && Keyboard.FocusedElement == focus &&
                VisualChildren(list).OfType<Button>().All(button => !button.Focusable),
                "The instant floating card uses the page's rounded edge and keeps keyboard focus.");
            if (!SystemParameters.HighContrast)
                Check(card.Background is SolidColorBrush { Color.R: 0x19 }, "The floating card inherits the dark palette.");

            var missing = Path.Combine(app.DataPath, "windows-downloads-visual-fixture");
            void Keep(int index) => history.Add(index == 0 ? Screenshots.Record(missing) :
                new Download($"Fixture {index} with a long filename.txt", "http://127.0.0.1/downloads-visual-fixture",
                    missing, "Completed", DateTimeOffset.UtcNow));
            for (var index = 0; index < 3; index++) Keep(index);
            app.Fetches.Refresh(window.CurrentProfile);
            await LayoutDownloads();
            CheckActionPill(VisualChildren(list).OfType<Button>().Single(button =>
                AutomationProperties.GetName(button) == "Clear finished downloads"));
            var grown = Bounds(card);
            Check(grown.Height > empty.Height && Math.Abs(grown.Top - empty.Top) <= 1 &&
                VisualChildren(list).OfType<TextBlock>().Any(label => label.Text == "Completed") &&
                VisualChildren(list).OfType<TextBlock>().Any(label => label.Text.Contains("File missing", StringComparison.Ordinal)),
                "Completed files grow the card in place and show missing files in their own group.");
            Check(VisualChildren(list).OfType<TextBlock>().Any(label => label.Text.Contains("· Screenshot", StringComparison.Ordinal)),
                "The Downloads list identifies a screenshot after its file is moved.");

            for (var index = 3; index < 18; index++) Keep(index);
            app.Fetches.Refresh(window.CurrentProfile);
            await LayoutDownloads();
            var scroll = VisualChildren(list).OfType<ScrollViewer>().Single();
            Check(Bounds(card).Height <= area.ActualHeight / 2 + 1 && scroll.ScrollableHeight > 0,
                "A longer list scrolls within half the browser's content height.");
            if (!SystemParameters.HighContrast)
            {
                Check(scroll.OpacityMask is LinearGradientBrush top && top.GradientStops[0].Color.A == 255 &&
                    top.GradientStops[^1].Color.A < 255, "The list fades at the bottom while more rows are below.");
                scroll.ScrollToEnd();
                await LayoutDownloads();
                Check(scroll.OpacityMask is LinearGradientBrush bottom && bottom.GradientStops[0].Color.A < 255 &&
                    bottom.GradientStops[^1].Color.A == 255, "The list fades at its head after scrolling to the last row.");
            }
            var tall = Bounds(card).Height;
            window.Height -= 100;
            await LayoutDownloads();
            Check(Bounds(card).Height < tall && Bounds(card).Height <= area.ActualHeight / 2 + 1,
                "The card follows the browser's new height while open.");

            Check(window.HasFloatingDownloads && card.IsAncestorOf(list) && window.IsAncestorOf(card),
                $"Resizing keeps the floating card attached before a click. Active window: {window.IsActive}.");
            PressDownloadVisual(list, MouseButton.Right);
            Check(window.HasFloatingDownloads, "Right-click inside the card keeps it open.");
            PressDownloadVisual(Door(), MouseButton.Left);
            Check(window.HasFloatingDownloads, "The outside-click handler leaves the anchor to its own toggle.");
            Invoke(window, "Downloads (Ctrl+Shift+J)");
            await LayoutDownloads();
            Check(!window.HasFloatingDownloads, "Clicking the anchor again toggles the card closed.");

            window.ShowDownloads();
            await LayoutDownloads();
            var outside = PressDownloadVisual(field, MouseButton.Right);
            Check(!window.HasFloatingDownloads && !outside.Handled, "A right-click outside dismisses the card and reaches its target.");
            window.ShowDownloads();
            await LayoutDownloads();
            Invoke(window, "Clear finished downloads");
            await LayoutDownloads();
            Check(history.Count == 0 && Bounds((CardEdge)List().Parent).Height < grown.Height,
                "Clearing the list shrinks the still-open card.");
            Check(window.RunShortcut(Key.Escape, ModifierKeys.None) && !window.HasFloatingDownloads,
                "Escape dismisses the card without leaving the selected tab.");

            prefs.DownloadsOpening = DownloadsOpening.SidePanel;
            window.ShowDownloads();
            await LayoutDownloads();
            var panel = List();
            Check(window.Active == tab && Math.Abs(panel.ActualWidth - prefs.SidePanelWidth) <= 1 &&
                VisualChildren(panel).OfType<TextBox>().Any(search => AutomationProperties.GetName(search) == "Search downloads"),
                "The side panel uses the saved width alongside the current tab and retains search.");
            Invoke(window, "Close downloads");
            await LayoutDownloads();

            prefs.Layout = TabLayout.Sidebar;
            prefs.SidebarWidth = 280;
            prefs.ButtonsAtTop = false;
            prefs.AlwaysShowDownloads = true;
            prefs.DownloadsOpening = DownloadsOpening.Floating;
            window.RefreshPreferences();
            await LayoutDownloads();
            var sidebarDoor = Door();
            Check(VisualChildren(window).OfType<Panel>().Any(footer =>
                AutomationProperties.GetAutomationId(footer) == "SidebarFooter" && footer.IsAncestorOf(sidebarDoor)),
                "The Downloads control is in the sidebar footer.");
            window.ShowDownloads();
            Check(window.HasFloatingDownloads, "The floating Downloads fixture is open before changing modes.");
            prefs.DownloadsOpening = DownloadsOpening.Tab;
            Invoke(window, "Downloads (Ctrl+Shift+J)");
            await LayoutDownloads();
            var downloadsTab = window.Active!;
            Check(downloadsTab.Url == Address.Downloads && !window.HasFloatingDownloads && List().IsVisible,
                "The sidebar button opens the Downloads tab after a switch from Floating.");
            Invoke(window, "Downloads (Ctrl+Shift+J)");
            await LayoutDownloads();
            Check(window.Active == downloadsTab, "Pressing the sidebar button again keeps the existing Downloads tab open.");

            var markdown = Path.Combine(app.DataPath, "downloaded-document.md");
            await File.WriteAllTextAsync(markdown, "# Downloaded document", token);
            history.Add(new Download("downloaded-document.md", "", markdown, "Completed", DateTimeOffset.UtcNow));
            app.Fetches.Refresh(window.CurrentProfile);
            Button RemoveButton() => VisualChildren(List()).OfType<Button>().Single(button =>
                AutomationProperties.GetName(button) == "Remove");
            prefs.DownloadIcons = false;
            app.PreferencesChanged();
            await LayoutDownloads();
            Check(RemoveButton().Content is TextBlock { Text: "Remove" }, "Text actions use a label when download icons are off.");
            prefs.DownloadIcons = true;
            app.PreferencesChanged();
            await LayoutDownloads();
            Check(RemoveButton().Content is TextBlock mark && mark.FontFamily == Design.Symbols,
                "The open Downloads tab updates to glyphs and retains the Remove automation name.");
            prefs.PreviewMarkdown = false;
            Check(!window.OpenDownloadedMarkdown(markdown) && window.Active == downloadsTab,
                "Opening a downloaded Markdown file defers to the system when preview is off.");
            prefs.PreviewMarkdown = true;
            var row = VisualChildren(List()).OfType<DockPanel>().Single(item =>
                AutomationProperties.GetName(item) == "downloaded-document.md");
            var open = row.ContextMenu.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Open file"));
            open.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Poll(() => window.CurrentMarkdown, token, "The downloaded Markdown file did not open in Search.");
            window.Select(tab);
            history.Clear();

            prefs.AddressAbovePage = prefs.AlwaysShowAddress = true;
            prefs.ButtonsAtTop = true;
            prefs.AlwaysShowDownloads = true;
            prefs.DownloadsOpening = DownloadsOpening.Floating;
            prefs.InstantMotion = false;
            prefs.Look = Look.Light;
            window.RefreshPreferences();
            await LayoutDownloads();
            window.ShowDownloads();
            card = (CardEdge)List().Parent;
            if (SystemParameters.ClientAreaAnimation)
                Check(card.HasAnimatedProperties && card.RenderTransform is ScaleTransform,
                    "The floating card scales and fades in when animations are enabled.");
            await LayoutDownloads();
            var hanging = Bounds(card);
            anchor = Bounds(Door());
            Check(Math.Abs(hanging.Left - anchor.Right - DownloadsPlacement.Gap) <= 1 &&
                Math.Abs(hanging.Top - anchor.Top) <= 1 && card.RenderTransformOrigin == new Point(0, 0),
                $"A button high in the column opens from the card's top corner. Button {anchor}, card {hanging}, origin {card.RenderTransformOrigin}.");
            if (!SystemParameters.HighContrast)
                Check(card.Background is SolidColorBrush { Color.R: 0xff }, "The floating card inherits the light palette.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(!window.HasFloatingDownloads && (card.Parent == null || !card.IsHitTestVisible),
                "A card fading out has already stopped receiving clicks.");
            window.ShowDownloads();
            await LayoutDownloads();
            Check(!ReferenceEquals(List().Parent, card), "A new card replaces the one still fading out.");
            window.Hide();
            await LayoutDownloads();
            Check(!window.HasFloatingDownloads && !VisualChildren(window).OfType<DownloadsPanel>().Any(),
                "Hiding the owner removes its floating card immediately.");
        }
        finally
        {
            (prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.SidebarWidth, prefs.AlwaysShowAddress,
                prefs.AddressAbovePage, prefs.HideSidebarUntilHover, prefs.ButtonsAtTop,
                prefs.AlwaysShowDownloads, prefs.DownloadsOpening, prefs.SidePanelWidth, prefs.InstantMotion, prefs.Look,
                prefs.DownloadIcons, prefs.PreviewMarkdown) = saved;
            area.Children.Remove(field);
            history.Clear();
            window.CloseRequested();
        }
    }

    private static void CheckDownloadsPlacement()
    {
        var room = new Rect(8, 8, 704, 504);
        var button = new Rect(515, 20, 26, 26);
        var below = DownloadsPlacement.Card(Dock.Bottom, button, room, 367, 520, 200, false);
        Check(below == new Rect(174, 64, 367, 200) && DownloadsPlacement.Corner(Dock.Bottom, false) == new Point(1, 0),
            "A top-strip card right-aligns with its button and grows from the top right.");
        var above = DownloadsPlacement.Card(Dock.Top, new Rect(515, 440, 26, 26), room, 367, 520, 200, false);
        Check(above == new Rect(174, 222, 367, 200) && DownloadsPlacement.Corner(Dock.Top, false) == new Point(1, 1),
            "An upward card grows from the bottom right.");
        var left = DownloadsPlacement.Card(Dock.Left, new Rect(240, 460, 26, 26), room, 367, 520, 450, false);
        Check(left == new Rect(8, 226, 214, 260) && DownloadsPlacement.Corner(Dock.Left, false) == new Point(1, 1),
            "A low right-sidebar button bottom-aligns its card and shrinks width to stay clear of the anchor.");
        var right = DownloadsPlacement.Card(Dock.Right, new Rect(30, 50, 26, 26), room, 367, 520, 200, true);
        Check(right == new Rect(74, 50, 367, 200) && DownloadsPlacement.Corner(Dock.Right, true) == new Point(0, 0),
            "A high left-sidebar button top-aligns its card and opens from the top left.");
        var squeezed = DownloadsPlacement.Card(Dock.Bottom, new Rect(515, 460, 26, 26), room, 367, 520, 200, false);
        Check(squeezed.Top == 504 && squeezed.Bottom == room.Bottom,
            "A narrow opening keeps the card inside visible room and away from its button.");
    }

    private static MouseButtonEventArgs PressDownloadVisual(UIElement element, MouseButton button)
    {
        var args = new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, button)
        {
            RoutedEvent = Mouse.PreviewMouseDownEvent
        };
        element.RaiseEvent(args);
        return args;
    }
}
