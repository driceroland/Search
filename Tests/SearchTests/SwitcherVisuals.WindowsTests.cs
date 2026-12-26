using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSwitcherVisuals(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Switcher visuals use a disposable profile and a loopback origin.");
        const ModifierKeys ctrl = ModifierKeys.Control;
        const ModifierKeys backwards = ctrl | ModifierKeys.Shift;
        var prefs = app.Prefs;
        var saved = (prefs.SwitcherKeys, prefs.SwitcherBehindFirst, prefs.SwitcherLeavesOutPins, prefs.InstantMotion,
            prefs.PinPreviews, prefs.UsesSpaces, prefs.LastLittleFrame, prefs.PrivateTabsInSeparateWindow);
        prefs.SwitcherKeys = prefs.InstantMotion = prefs.UsesSpaces = true;
        prefs.SwitcherBehindFirst = prefs.SwitcherLeavesOutPins = prefs.PinPreviews = prefs.PrivateTabsInSeparateWindow = false;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var row = Enumerable.Range(0, 12).Select(n => new Tab { Name = "Switcher fixture " + n }).ToArray();
        var pair = row[1..3];
        pair[0].Url = origin + "/switcher-left";
        pair[1].Url = origin + "/switcher-right";
        row[3].Pinned = true;
        var privateTab = new Tab { Private = true, Name = "Private switcher fixture" };
        var space = new Workspace { Profile = profile, Tabs = [.. row, privateTab], ActiveId = row[0].Id,
            Splits = [[pair[0].Id, pair[1].Id]] };
        var host = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] }, show: false);
        var moons = new List<BrowserWindow>();
        try
        {
            ShowFixture(host);
            host.Select(row[3], focus: false);
            host.Select(pair[1], focus: false);
            await Task.WhenAll(WaitFor(host.GetPage(pair[0]), "/switcher-left", token),
                WaitFor(host.GetPage(pair[1]), "/switcher-right", token));
            await Idle(host, token);
            host.Select(row[0], focus: false);
            await Idle(host, token);
            var oldFocus = Keyboard.FocusedElement;
            Check(host.RunShortcut(Key.Tab, ctrl) && host.PickedCard == pair[0] && !host.SwitcherShown,
                "A quick gesture picks the last split card before showing the overlay.");
            await Revealed(host);
            var grid = Part<Border>(host, "TabSwitcherGrid");
            var regular = Parts<Border>(grid, "TabSwitcherCard");
            Check(grid.CornerRadius.TopLeft == 12 && regular.Length == 10 && regular[0].ActualWidth <= 176 &&
                Near(regular[5].TranslatePoint(default, grid).Y - regular[0].TranslatePoint(default, grid).Y,
                    regular[0].ActualHeight + 8) && Near(regular[1].TranslatePoint(default, grid).X -
                    regular[0].TranslatePoint(default, grid).X, regular[0].ActualWidth + 8),
                "The release grid has ten cards, five across, with 8-DIP gutters and a 12-DIP panel radius.");
            var picked = Selected(grid);
            var pictures = Parts<Border>((DependencyObject)picked.Content, "TabSwitcherPicture");
            Check(pictures.Length == 2 && pictures.All(picture => picture.ClipToBounds && picture.Child is Image) &&
                Near(pictures[0].ActualWidth, pictures[1].ActualWidth) &&
                AutomationProperties.GetName(picked).Contains(pair[1].Label),
                "The split has two clipped previews and a combined caption even when hover previews are disabled.");
            Check(ReferenceEquals(Keyboard.FocusedElement, oldFocus) && !picked.Focusable &&
                Parts<Button>(grid, "TabSwitcherClose").Single().Width == 16 &&
                VisualChildren(Part<WrapPanel>(grid, "TabSwitcherKeys")).OfType<TextBlock>()
                    .Any(label => label.Text == "Ctrl+W"),
                "The visible switcher keeps input focus and shows its selected close button and key legend.");
            host.RunShortcut(Key.M, ctrl);
            Check(pair.All(tab => tab.Muted) && VisualChildren(grid).OfType<TextBlock>().Any(label =>
                label.IsVisible && AutomationProperties.GetName(label) == "Muted"), "Ctrl+M acts on both split pages and redraws their mark.");
            var splitPages = pair.Select(host.GetPage).ToArray();
            var documents = splitPages.Select(page => page.SleepDocument).ToArray();
            host.RunShortcut(Key.R, ctrl);
            while (splitPages.Select((page, index) => page.SleepDocument == documents[index]).Any(unchanged => unchanged))
                await Task.Delay(20, token);
            Check(host.PickedCard == pair[0] && host.SwitcherShown, "Ctrl+R reloads both split pages and keeps the selected card.");
            grid = Part<Border>(host, "TabSwitcherGrid");
            host.RunShortcut(Key.Down, ctrl);
            Check(host.PickedCard != pair[0] && !Part<Border>(grid, "TabSwitcherSelection").RenderTransform.HasAnimatedProperties,
                "Arrow movement is immediate when reduce motion is enabled.");
            if (SystemParameters.ClientAreaAnimation)
            {
                prefs.InstantMotion = false;
                host.RunShortcut(Key.Up, ctrl);
                Check(Part<Border>(grid, "TabSwitcherSelection").RenderTransform.HasAnimatedProperties,
                    "With motion enabled the selection glides to its previous row.");
                prefs.InstantMotion = true;
            }
            host.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(host.Active == row[0] && !host.SwitcherShown, "Escape dismisses without taking a card.");

            var behind = host.OpenTab(origin + "/switcher-behind", foreground: false);
            prefs.SwitcherBehindFirst = true;
            host.RunShortcut(Key.Tab, ctrl);
            Check(host.PickedCard == behind, "The background-first setting takes the newly opened link.");
            host.RunShortcut(Key.Escape, ModifierKeys.None);
            prefs.SwitcherBehindFirst = false;
            prefs.SwitcherLeavesOutPins = true;
            prefs.SwitcherKeys = false;
            host.RunShortcut(Key.Tab, ctrl);
            await Revealed(host);
            grid = Part<Border>(host, "TabSwitcherGrid");
            Check(!VisualChildren(grid).OfType<Button>().Any(button => AutomationProperties.GetName(button).Contains(row[3].Label)) &&
                Parts<WrapPanel>(grid, "TabSwitcherKeys").Length == 0, "The pin and action-key settings remove their cards and legend.");
            host.RunShortcut(Key.M, ctrl);
            Check(!host.SwitcherShown && pair.All(tab => tab.Muted), "With action keys off Ctrl+M leaves the selected split alone.");
            await Idle(host, token);
            host.RunShortcut(Key.Tab, ctrl);
            await Revealed(host);
            var close = Part<Button>(host, "TabSwitcherClose");
            var closeProvider = (IInvokeProvider)new ButtonAutomationPeer(close).GetPattern(PatternInterface.Invoke);
            closeProvider.Invoke();
            await Idle(host, token);
            Check(pair.All(tab => !host.CurrentTabs.Contains(tab)) && host.SwitcherShown,
                "The close button works with action keys off and leaves the remaining cards on screen.");
            host.RunShortcut(Key.Escape, ModifierKeys.None);

            prefs.SwitcherKeys = true;
            for (var n = 0; n < 4; n++)
            {
                var tab = new Tab { Name = "Switcher small window " + n, Url = n == 0 ? origin + "/switcher-moon" : Address.Blank };
                var smallSpace = new Workspace { Profile = profile, Tabs = [tab], ActiveId = tab.Id };
                var moon = app.CreateLittle(new WindowSession { SpaceId = smallSpace.Id, Spaces = [smallSpace] }, space.Id);
                moons.Add(moon);
                ShowFixture(moon);
                moon.MarkSwitcherActivation();
            }
            var moonPage = moons[0].GetPage(moons[0].Active!);
            await WaitFor(moonPage, "/switcher-moon", token);
            await moonPage.Execute("document.body.style.minHeight = (18 * innerHeight) + 'px';");
            host.Width = host.MinWidth;
            host.Height = host.MinHeight;
            await Idle(host, token);
            host.RunShortcut(Key.Tab, backwards);
            Check(host.PickedCard == moons[0].Active, "Reverse walking begins at the far end of the moon ring.");
            await Revealed(host);
            var surface = Part<Grid>(host, "TabSwitcher");
            var small = Part<Border>(surface, "TabSwitcherMoons");
            grid = Part<Border>(surface, "TabSwitcherGrid");
            var smallCards = Parts<Border>(small, "TabSwitcherMoonCard");
            Check(small.CornerRadius.TopLeft == 10 && smallCards.Length == 4 &&
                smallCards.GroupBy(card => card.Parent).All(column => column.Count() == 2) &&
                Near(small.TranslatePoint(default, surface).X - grid.TranslatePoint(default, surface).X - grid.ActualWidth, 14) &&
                Inside(surface, small) && Inside(surface, grid),
                "Four small windows have even columns and their own panel, and both panels fit the narrow host.");
            Check(VisualChildren(grid).OfType<TextBlock>().Any(label => label.IsVisible && label.Text == "Open in Search"),
                "The Open in Search hint is visible on a moon.");
            var previewReady = false;
            for (var attempt = 0; attempt < 100 && !previewReady; attempt++)
            {
                await Task.Delay(20, token);
                await Idle(host, token);
                small = Part<Border>(host, "TabSwitcherMoons");
                smallCards = Parts<Border>(small, "TabSwitcherMoonCard");
                previewReady = smallCards[^1].Width > smallCards[0].Width &&
                    Parts<Border>(smallCards[^1], "TabSwitcherPicture").Any(picture => picture.Child is Image);
            }
            Check(previewReady, "A long page gets a larger moon and a live composition thumbnail.");
            host.RunShortcut(Key.Down, ctrl);
            Check(host.PickedCard == moons[0].Active, "Down stops at the last moon in its own column.");
            host.RunShortcut(Key.Up, ctrl);
            Check(host.PickedCard == moons[1].Active, "Up stays in the same moon column.");
            surface.RaiseEvent(new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, MouseButton.Left)
                { RoutedEvent = UIElement.MouseLeftButtonDownEvent, Source = surface });
            Check(!host.SwitcherShown && host.Active == row[0], "Clicking outside both panels dismisses without taking a card.");

            moons[0].RunShortcut(Key.Tab, ctrl);
            Check(moons[0].PickedCard == moons[3].Active, "The same ring starts with the small windows when invoked there.");
            moons[0].RunShortcut(Key.Escape, ModifierKeys.None);
            var kept = moons[0].Active!;
            host.RunShortcut(Key.Tab, backwards);
            host.RunShortcut(Key.O, ctrl);
            await Idle(host, token);
            Check(!host.SwitcherShown && moons[0].IsClosed && host.Active == kept && host.GetPage(kept) == moonPage,
                "Ctrl+O moves the selected small window's live page into Search and ends the gesture.");
            host.Select(privateTab, focus: false);
            var otherPrivate = host.OpenTab(origin + "/switcher-private", isPrivate: true);
            host.RunShortcut(Key.Tab, ctrl);
            await Revealed(host);
            surface = Part<Grid>(host, "TabSwitcher");
            Check(host.Active == otherPrivate && host.PickedCard == privateTab &&
                Parts<Border>(surface, "TabSwitcherMoonCard").Length == 0 &&
                Parts<Border>(surface, "TabSwitcherCard").Length == 2 &&
                Parts<Border>(surface, "TabSwitcherPicture").All(picture => picture.Child is not Image),
                "A private gesture shows only private cards from its space and never captures their pages.");
        }
        finally
        {
            foreach (var moon in moons.Where(moon => !moon.IsClosed)) moon.CloseRequested();
            host.CloseRequested();
            (prefs.SwitcherKeys, prefs.SwitcherBehindFirst, prefs.SwitcherLeavesOutPins, prefs.InstantMotion,
                prefs.PinPreviews, prefs.UsesSpaces, prefs.LastLittleFrame, prefs.PrivateTabsInSeparateWindow) = saved;
            window.Activate();
        }

        async Task Revealed(BrowserWindow owner)
        {
            while (!owner.SwitcherShown) await Task.Delay(20, token);
            await Idle(owner, token);
        }

        static void ShowFixture(BrowserWindow fixture)
        {
            fixture.ShowActivated = false;
            fixture.ShowInTaskbar = false;
            fixture.WindowStartupLocation = WindowStartupLocation.Manual;
            fixture.Left = fixture.Top = -30000;
            fixture.Show();
        }

        static bool Near(double a, double b) => Math.Abs(a - b) < 1;

        static bool Inside(FrameworkElement parent, FrameworkElement child) =>
            new Rect(default, parent.RenderSize).Contains(new Rect(child.TranslatePoint(default, parent), child.RenderSize));

        static Button Selected(DependencyObject root) => VisualChildren(root).OfType<Button>()
            .Single(button => AutomationProperties.GetItemStatus(button) == "Selected");

        static T Part<T>(DependencyObject root, string id) where T : FrameworkElement => Parts<T>(root, id).Single();

        static T[] Parts<T>(DependencyObject root, string id) where T : FrameworkElement => VisualChildren(root).OfType<T>()
            .Where(item => item.IsVisible && AutomationProperties.GetAutomationId(item) == id).ToArray();
    }
}
