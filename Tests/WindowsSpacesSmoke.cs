using System.Reflection;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Documents;
using System.Windows.Shapes;
using System.Windows.Threading;
using Path = System.IO.Path;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSpaces(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        await ExerciseSharedPinReuse(app, origin, token);
        await ExerciseSpaceButtonDrag(app, token);
        await ExerciseSpaceButtons(app, token);
        var path = Path.Combine(app.DataPath, "Spaces.JSON");
        var html = Path.Combine(app.DataPath, "Spaces.html");
        var shared = new SpacesExport.Pin("Shared calendar", origin + "/calendar");
        var work = new SpacesExport.Space("Studio")
        {
            Gradient = SpaceGradient.Presets["Dusk"] with { Angle = 90, Grain = true },
            Colour = 2, Icon = "briefcase", Folders = [new("top", "Projects", Color: 3)],
            Pins = [new("Studio inbox", origin + "/inbox", true, "top")],
            Tabs = [new("Research tab", origin + "/research")]
        };
        var bundle = new SpacesExport.Bundle([
            new("Personal", [shared], [work, new("Reading")]),
            new("Club", [], [new("Club space") { Tabs = [new("Club tab", origin + "/club")] }])
        ]);
        await File.WriteAllBytesAsync(path, SpacesExport.Json(bundle), token);
        var result = await window.ImportSearchSpacesFrom(path);
        await Idle(window, token);
        Check(result is { Spaces: 3, Pins: 2, Tabs: 2 }, "Import creates the spaces and attaches shared and folder pins.");
        var studio = window.SpaceRows.Single(space => space.Name == "Studio");
        var reading = window.SpaceRows.Single(space => space.Name == "Reading");
        var club = window.SpaceRows.Single(space => space.Name == "Club space");
        Check(window.Active?.Url == Address.Blank && window.Active == studio.Active &&
            studio.Tabs.Where(tab => tab.Url != Address.Blank).All(tab => !window.HasLivePage(tab)),
            "Imported tabs wait for selection.");
        Check(await window.ImportSearchSpacesFrom(path) is { Spaces: 0, Pins: 0, Tabs: 0 }, "A second import is idempotent.");
        window.OpenSettings();
        await Idle(window, token);
        var settings = VisualChildren(window).OfType<WpfSettings>().Single();
        settings.SwitchTo("General");
        await Idle(window, token);
        Check(HasButton("Advanced General settings"), "General includes the Advanced disclosure.");
        if (!HasButton("Import spaces"))
        {
            Invoke(window, "Advanced General settings");
            await Idle(window, token);
        }
        Check(HasButton("Import spaces") && HasButton("Export spaces"), "Spaces files are available through General settings.");
        settings.SwitchTo("Spaces & Pins");
        await Idle(window, token);
        if (!VisualChildren(settings).OfType<FrameworkElement>().Any(element => AutomationProperties.GetAutomationId(element) == "spaces.extras"))
        {
            Invoke(window, "Advanced Spaces & Pins settings");
            await Idle(window, token);
        }
        foreach (var key in new[] { "spaces.buttons", "spaces.dots", "spaces.heading", "pins.sameTab", "spaces.commandNumbers" })
        {
            var toggle = VisualChildren(settings).OfType<CheckBox>().Single(box => AutomationProperties.GetAutomationId(box) == key);
            toggle.IsChecked = true;
            toggle.RaiseEvent(new RoutedEventArgs(CheckBox.ClickEvent));
            await Idle(window, token);
        }
        Check(HasPlus() && HasButton("Reading") && !HasButton("Club space"), "The foot lists the current profile.");
        Check(VisualChildren(window).OfType<Button>().Any(button =>
            AutomationProperties.GetName(button) == "Reading" && button.Content is Ellipse), "Other spaces can use dots.");
        Check(VisualChildren(window).OfType<Button>().Count(button => AutomationProperties.GetName(button) == "Studio") == 2,
            "The space heading and the button both show the current space.");
        Invoke(window, "Change appearance");
        await Idle(window, token);
        Invoke(window, "Lagoon");
        await Idle(window, token);
        Invoke(window, "Vivid");
        await Idle(window, token);
        Check(studio.Gradient is { Name: "Lagoon", Angle: 90, Grain: true } && studio.Strength == SpaceStrength.Vivid,
            "Changing a preset keeps the previous direction and grain.");
        Check(window.RunShortcut(Key.Escape, ModifierKeys.None), "Escape handles a space preview.");
        await Idle(window, token);
        Check(studio.Gradient is { Name: "Dusk", Angle: 90, Grain: true } && studio.Strength == SpaceStrength.Subtle,
            "Escape restores the original gradient and strength.");
        if (!SystemParameters.HighContrast)
        {
            var wash = VisualChildren(window).OfType<Grid>().Select(grid => grid.Background).OfType<LinearGradientBrush>()
                .Single(brush => brush.GradientStops.Count == 24);
            Check(Math.Abs(wash.EndPoint.X - wash.StartPoint.X - window.ActualWidth) < 3,
                "The space gradient spans the entire frame.");
        }
        foreach (var (key, value) in new[] { ("spaces.plus", false), ("spaces.everyProfile", true) })
        {
            var toggle = VisualChildren(settings).OfType<CheckBox>().Single(box => AutomationProperties.GetAutomationId(box) == key);
            toggle.IsChecked = value;
            toggle.RaiseEvent(new RoutedEventArgs(CheckBox.ClickEvent));
            await Idle(window, token);
        }
        Check(!HasPlus() && HasButton("Club space"), "The plus and every-profile options affect the row.");
        Invoke(window, "Shared calendar");
        await Idle(window, token);
        var live = window.Active!;
        var page = window.GetPage(live);
        await WaitFor(page, "/calendar", token);
        await page.Execute("window.searchSpaceToken = 41");
        Check(window.RunShortcut(Key.D3, ModifierKeys.Control) && reading.Active == window.Active, "Ctrl-number switches spaces.");
        await Idle(window, token);
        Invoke(window, "Shared calendar");
        await Idle(window, token);
        Check(live == window.Active && window.GetPage(live) == page && await page.Execute("window.searchSpaceToken") == "41",
            "The same WebView2 instance follows a shared pin within a profile.");
        Check(window.RunShortcut(Key.D4, ModifierKeys.Control) && club.Active == window.Active, "Another profile is reachable by number.");
        await Idle(window, token);
        Check(!HasButton("Shared calendar"), "Shared pins stay in their profile.");
        var clubTab = club.Tabs.Single(tab => tab.Url.EndsWith("/club", StringComparison.Ordinal));
        window.Select(clubTab);
        var isolated = window.GetPage(clubTab);
        await WaitFor(isolated, "/club", token);
        Check(isolated.Profile != page.Profile && await isolated.Execute("document.cookie") == "\"\"",
            "A second imported profile has independent WebView2 storage.");
        Check(await window.ExportSpacesTo(path) == 4 && await window.ExportSpacesTo(html) == 4,
            "The native exporter can write both formats.");
        var saved = SpacesExport.Read(await File.ReadAllBytesAsync(path, token));
        Check(saved.Profiles.Count == 2 && saved.Profiles[0].EverySpace.Single() == shared &&
              saved.Profiles[0].Spaces.SelectMany(space => space.Tabs).All(tab =>
                  !tab.Url.Contains("/private", StringComparison.Ordinal) && tab.Url != shared.Url),
            "Only public page data and one shared pin are exported.");
        Check(Library.ImportBookmarks(await File.ReadAllTextAsync(html, token)).Any(row =>
            row.Folder == "Studio / Projects" && row.Title == "Studio inbox"), "HTML export preserves pin folders.");
        window.ChangeSpace(studio);
        var sibling = app.OpenWindow(new WindowSession { Spaces = [new Workspace { Name = "Other", Profile = studio.Profile }] });
        try
        {
            bool SharedButton() => VisualChildren(sibling).OfType<Button>().Any(button =>
                button.IsVisible && AutomationProperties.GetName(button) == "Shared calendar");
            await Idle(sibling, token);
            Check(SharedButton(), "A second window in the same profile shares the pin.");
            var other = sibling.OpenSharedPin(shared);
            var otherPage = sibling.GetPage(other);
            await WaitFor(otherPage, "/calendar", token);
            window.RemoveSharedPin(shared);
            await Idle(sibling, token);
            Check(!SharedButton() && other.SharedPinUrl is null && !otherPage.IsDisposed,
                "Unpinning in one window preserves the other window's running page.");
        }
        finally { sibling.Close(); }
        await Idle(window, token);
        Check(!HasButton("Shared calendar") && live.SharedPinUrl is null && !page.IsDisposed,
            "Removing a shared pin leaves its running page as an ordinary tab.");

        bool HasPlus() => VisualChildren(window).OfType<Button>().Any(button => button.IsVisible &&
            !button.IsDescendantOf(settings) && AutomationProperties.GetName(button) == "New space");
        bool HasButton(string name) => VisualChildren(window).OfType<Button>().Any(button =>
            button.IsVisible && AutomationProperties.GetName(button) == name);
    }

    private static async Task ExerciseSharedPinReuse(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.UsesSpaces, prefs.PinsSameTab, prefs.SleepTabs, prefs.FloatsOnLeave, prefs.ProfilesInOneWindow);
        prefs.UsesSpaces = true;
        prefs.PinsSameTab = prefs.SleepTabs = prefs.FloatsOnLeave = prefs.ProfilesInOneWindow = false;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var first = new Workspace { Profile = profile, Name = "First shared space" };
        var second = new Workspace { Profile = profile, Name = "Second shared space" };
        var third = new Workspace { Profile = profile, Name = "Third shared space" };
        var separate = new Workspace { Profile = profile, Name = "Separate sign-ins", SeparateSignIns = true };
        var window = app.OpenWindow(new WindowSession { SpaceId = first.Id, Spaces = [first, second, third, separate] }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -29000;
        var pin = new SpacesExport.Pin("Player", origin + "/shared-pin");
        try
        {
            window.Show();
            window.Library.SharedPins.Add(pin);
            var live = window.OpenSharedPin(pin);
            var page = window.GetPage(live);
            await WaitFor(page, "/shared-pin", token);
            await page.Execute("window.searchSharedPin = 'live'; document.cookie = 'sharedPin=profile; path=/'");

            window.ChangeSpace(second);
            var displaced = window.OpenSharedPin(pin);
            var displacedPage = window.GetPage(displaced);
            await WaitFor(displacedPage, "/shared-pin", token);
            await displacedPage.Execute("""
                history.pushState({}, '', '/shared-pin/independent');
                window.searchSharedPin = 'independent';
                const canvas = document.createElement('canvas');
                const video = document.createElement('video');
                document.body.append(canvas, video);
                video.muted = true;
                video.srcObject = canvas.captureStream(10);
                video.play();
                canvas.getContext('2d').fillRect(0, 0, 10, 10);
                """);
            Check(await displacedPage.Execute("document.querySelector('video').paused") == "false",
                "The independent pin is playing silent media before it is displaced.");

            window.ChangeSpace(first);
            Check(window.Active == live && displacedPage.Core?.IsSuspended == false,
                "With reuse off both spaces keep their own open pin page.");
            prefs.PinsSameTab = true;
            window.RefreshPreferences();
            window.ChangeSpace(second);
            Check(window.Active == live && window.GetPage(live) == page && first.Active == displaced,
                "The running pin takes the second space's selected slot and the displaced page takes its place.");
            for (var attempt = 0; attempt < 100 && !displaced.Suspended; attempt++)
                await Task.Delay(20, token);
            Check(displacedPage.Core?.IsSuspended == true && displaced.Waiting && displacedPage.Core.CanGoBack,
                "The displaced WebView sleeps with its history, even with media playing and automatic sleep disabled.");

            window.ChangeSpace(separate);
            var isolated = window.OpenSharedPin(pin);
            var isolatedPage = window.GetPage(isolated);
            await WaitFor(isolatedPage, "/shared-pin", token);
            Check(isolated != live && isolatedPage.RuntimeProfile != page.RuntimeProfile &&
                await isolatedPage.Execute("document.cookie") == "\"\"" && second.Active == live,
                "A space with separate sign-ins opens its own page and leaves the shared page parked.");
            await isolatedPage.Execute("window.searchSharedPin = 'isolated'; document.cookie = 'sharedPin=separate; path=/'");

            window.ChangeSpace(third);
            Check(third.Active?.Url == Address.Blank && window.OpenSharedPin(pin) == live && window.GetPage(live) == page &&
                await page.Execute("[window.searchSharedPin, document.cookie]") == "[\"live\",\"sharedPin=profile\"]",
                "A third shared space retrieves the same parked WebView, script state, and cookie without changing its initial selection.");
            window.ChangeSpace(separate);
            Check(window.Active == isolated &&
                await isolatedPage.Execute("[window.searchSharedPin, document.cookie]") == "[\"isolated\",\"sharedPin=separate\"]",
                "Returning to the isolated space keeps its independent document and cookie.");

            prefs.PinsSameTab = false;
            window.RefreshPreferences();
            window.ChangeSpace(first);
            await WaitFor(displacedPage, "/shared-pin/independent", token);
            Check(window.Active == displaced && window.GetPage(displaced) == displacedPage &&
                await displacedPage.Execute("window.searchSharedPin") == "\"independent\"" && displacedPage.Core?.CanGoBack == true,
                "Turning reuse off wakes the displaced page with its own address, state, and Back history.");
        }
        finally
        {
            window.Close();
            (prefs.UsesSpaces, prefs.PinsSameTab, prefs.SleepTabs, prefs.FloatsOnLeave, prefs.ProfilesInOneWindow) = before;
        }
    }

    private static async Task ExerciseSpaceButtonDrag(App app, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.SidebarOnRight, prefs.Narrowed, prefs.FoldToIcons,
            prefs.UsesSpaces, prefs.SpaceButtons, prefs.SpaceDots, prefs.SpacePlus, prefs.SpaceButtonsEveryProfile,
            prefs.ButtonsAtTop, prefs.HideSidebarUntilHover, prefs.InstantMotion);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.SidebarWidth = 340;
        prefs.UsesSpaces = prefs.SpaceButtons = prefs.SpaceDots = prefs.SpacePlus = prefs.InstantMotion = true;
        prefs.SidebarOnRight = prefs.Narrowed = prefs.FoldToIcons = prefs.SpaceButtonsEveryProfile =
            prefs.ButtonsAtTop = prefs.HideSidebarUntilHover = false;
        var spaces = Enumerable.Range(1, 4).Select(number => new Workspace { Name = "Drag space " + number }).ToArray();
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 720, SpaceId = spaces[0].Id, Spaces = [.. spaces] }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -29000;

        // Supply positions only for routed events raised on this window, then restore WPF's mouse device.
        const BindingFlags privateInstance = BindingFlags.Instance | BindingFlags.NonPublic;
        var mouse = Mouse.PrimaryDevice;
        var inputSource = typeof(MouseDevice).GetField("_inputSource", privateInstance)!;
        var lastPosition = typeof(MouseDevice).GetField("_lastPosition", privateInstance)!;
        try
        {
            window.Show();
            await Layout();
            Check(!window.IsActive, "The space drag runs in an inactive test window.");
            var row = Row();
            var held = (Button)row.Children[1];
            var neighbor = (Button)row.Children[2];
            var start = Center(held);
            Check(held.Content is Ellipse, "The space to drag starts as a dot.");
            Send(held, Mouse.PreviewMouseDownEvent, start);
            Check(!Send(held, Mouse.PreviewMouseMoveEvent, start + new Vector(2, 0)).Handled && Name(row) == null &&
                !Send(held, Mouse.PreviewMouseUpEvent, start + new Vector(2, 0)).Handled, "A small movement stays a normal click.");

            Send(held, Mouse.PreviewMouseDownEvent, start);
            var across = Center(neighbor) + new Vector(1, 0);
            Send(held, Mouse.PreviewMouseMoveEvent, across);
            await Layout();
            var label = Name(row);
            Check(label is { IsHitTestVisible: false } && held.Content is TextBlock && Math.Abs(Offset(held).X - (across.X - start.X)) < .1 &&
                VisualChildren(label).OfType<TextBlock>().Single().TranslatePoint(new Point(), held).Y < 0,
                "A held dot shows its icon and name above the button and follows the pointer immediately.");
            Check(Offset(neighbor).X == -16 && !Offset(neighbor).HasAnimatedProperties && Panel.GetZIndex(held) == 1 &&
                window.SpaceRows.SequenceEqual(spaces), "Crossing a neighbor previews the new order immediately with reduced motion.");
            Send(held, Mouse.PreviewMouseMoveEvent, across - new Vector(2, 0));
            Check(Offset(neighbor).X == 0, "Going back across the neighbor restores its position during the drag.");

            var escape = new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(window)!, Environment.TickCount, Key.Escape)
                { RoutedEvent = Keyboard.PreviewKeyDownEvent, Source = held };
            InputManager.Current.ProcessInput(escape);
            Check(escape.Handled && Name(row) == null && Offset(held).X == 0 && held.Content is Ellipse,
                "Escape removes the label and restores the dot and its position.");
            Send(held, Mouse.PreviewMouseMoveEvent, across);
            Check(Send(held, Mouse.PreviewMouseUpEvent, across).Handled && window.ActiveProfileSpace == spaces[0] &&
                window.SpaceRows.SequenceEqual(spaces), "Release after Escape neither reorders nor activates a space.");

            Send(held, Mouse.PreviewMouseDownEvent, start);
            Send(held, Mouse.PreviewMouseMoveEvent, across);
            Check(Send(held, Mouse.PreviewMouseUpEvent, across + new Vector(0, 44)).Handled && Name(row) == null &&
                Offset(held).X == 0 && Offset(neighbor).X == 0 && window.SpaceRows.SequenceEqual(spaces),
                "A release well off the row restores both buttons and leaves the space order intact.");

            Send(held, Mouse.PreviewMouseDownEvent, start);
            Send(held, Mouse.PreviewMouseMoveEvent, across);
            row.RaiseEvent(new MouseEventArgs(mouse, Environment.TickCount) { RoutedEvent = Mouse.LostMouseCaptureEvent });
            Check(Name(row) == null && Offset(held).X == 0 && Offset(neighbor).X == 0 && window.SpaceRows.SequenceEqual(spaces),
                "Losing capture clears the drag preview without reordering.");

            Send(held, Mouse.PreviewMouseDownEvent, start);
            Send(held, Mouse.PreviewMouseMoveEvent, across);
            Check(Send(held, Mouse.PreviewMouseUpEvent, across).Handled, "Dropping a reordered space consumes the release.");
            await Layout();
            Check(window.SpaceRows.SequenceEqual([spaces[0], spaces[2], spaces[1], spaces[3]]) && window.ActiveProfileSpace == spaces[0] &&
                Row().Children.OfType<Button>().Select(AutomationProperties.GetName)
                    .SequenceEqual([spaces[0].Name, spaces[2].Name, spaces[1].Name, spaces[3].Name]),
                "A valid drop updates the space order and the switcher while keeping the current space.");

            prefs.Sidebar = SidebarState.Icons;
            prefs.SidebarOnRight = true;
            prefs.InstantMotion = false;
            window.RefreshPreferences();
            await Layout();
            row = Row();
            held = (Button)row.Children[2];
            neighbor = (Button)row.Children[1];
            start = Center(held);
            across = Center(neighbor) - new Vector(0, 1);
            Send(held, Mouse.PreviewMouseDownEvent, start);
            Send(held, Mouse.PreviewMouseMoveEvent, across);
            Check(Math.Abs(Offset(held).Y - (across.Y - start.Y)) < .1 && !Offset(held).HasAnimatedProperties &&
                Offset(neighbor).HasAnimatedProperties == SystemParameters.ClientAreaAnimation,
                "A vertical drag moves the held button directly and animates the neighbors when the system allows it.");
            await Layout();
            label = Name(row);
            Check(label != null && VisualChildren(label).OfType<TextBlock>().Single().TranslatePoint(new Point(), row).X < 0,
                "The right icon column shows the held name on the page side of the strip.");
            Send(held, Mouse.PreviewMouseUpEvent, across + new Vector(44, 0));
            Check(Offset(held).HasAnimatedProperties == SystemParameters.ClientAreaAnimation,
                "The released button animates back when the system allows it.");
            await Task.Delay(500, token);
            Check(Offset(held).Y == 0 && Offset(neighbor).Y == 0 && Name(row) == null && window.SpaceRows[2] == spaces[1],
                "The vertical cancellation finishes with the original order and clears its label.");
        }
        finally
        {
            window.Close();
            (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.SidebarOnRight, prefs.Narrowed, prefs.FoldToIcons,
                prefs.UsesSpaces, prefs.SpaceButtons, prefs.SpaceDots, prefs.SpacePlus, prefs.SpaceButtonsEveryProfile,
                prefs.ButtonsAtTop, prefs.HideSidebarUntilHover, prefs.InstantMotion) = before;
        }

        Task Layout() => window.Dispatcher.InvokeAsync(window.UpdateLayout, DispatcherPriority.ApplicationIdle, token).Task;
        StackPanel Row() => VisualChildren(window).OfType<StackPanel>().Single(item => item.IsVisible &&
            AutomationProperties.GetAutomationId(item) == "SpaceButtons");
        Point Center(Button button) => button.TranslatePoint(new Point(button.ActualWidth / 2, button.ActualHeight / 2), window);
        static TranslateTransform Offset(Button button) => (TranslateTransform)button.RenderTransform;
        static Adorner? Name(StackPanel row) => AdornerLayer.GetAdornerLayer(row)?.GetAdorners(row)?.Single();

        MouseEventArgs Send(UIElement target, RoutedEvent route, Point point)
        {
            var source = PresentationSource.FromVisual(window)!;
            var previousSource = inputSource.GetValue(mouse);
            var previousPosition = lastPosition.GetValue(mouse);
            var scopedSource = Activator.CreateInstance(inputSource.FieldType, privateInstance | BindingFlags.Public,
                binder: null, args: [source], culture: null);
            try
            {
                inputSource.SetValue(mouse, scopedSource);
                lastPosition.SetValue(mouse, source.CompositionTarget!.TransformToDevice.Transform(point));
                MouseEventArgs args = route == Mouse.PreviewMouseMoveEvent ? new MouseEventArgs(mouse, Environment.TickCount) :
                    new MouseButtonEventArgs(mouse, Environment.TickCount, MouseButton.Left);
                args.RoutedEvent = route;
                target.RaiseEvent(args);
                return args;
            }
            finally
            {
                lastPosition.SetValue(mouse, previousPosition);
                inputSource.SetValue(mouse, previousSource);
            }
        }
    }

    private static async Task ExerciseSpaceButtons(App app, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.UsesSpaces, prefs.SpaceButtons,
            prefs.SpaceDots, prefs.SpacePlus, prefs.SpaceHeading, prefs.WrapSpaces, prefs.SpaceButtonsEveryProfile,
            prefs.ProfilesInOneWindow, prefs.ButtonsAtTop, prefs.AlwaysShowAddress, prefs.HideSidebarUntilHover,
            prefs.HideProfileButton, prefs.HideBookmarksButton, prefs.AlwaysShowDownloads, prefs.SpacesSpread, prefs.InstantMotion,
            prefs.SettingsPage, prefs.OneWindowProfileOrder);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.SidebarWidth = 420;
        prefs.UsesSpaces = prefs.SpacePlus = prefs.SpacesSpread = prefs.InstantMotion = true;
        prefs.SpaceButtons = prefs.SpaceDots = prefs.SpaceHeading = prefs.WrapSpaces = prefs.SpaceButtonsEveryProfile =
            prefs.ProfilesInOneWindow = prefs.ButtonsAtTop = prefs.AlwaysShowAddress = prefs.HideSidebarUntilHover =
            prefs.HideProfileButton = prefs.HideBookmarksButton = prefs.AlwaysShowDownloads = false;
        var spaces = Enumerable.Range(1, 11).Select(number => new Workspace { Name = "Space " + number }).ToList();
        spaces[1].Color = "#284CA2";
        var window = app.OpenWindow(new WindowSession { Width = 1040, Height = 720, SpaceId = spaces[0].Id, Spaces = spaces });
        try
        {
            window.OpenSettings();
            await Layout();
            var settings = VisualChildren(window).OfType<WpfSettings>().Single();
            settings.SwitchTo("Spaces & Pins");
            await Layout();
            if (Find<FrameworkElement>("spaces.extras") == null)
            {
                Invoke(window, "Advanced Spaces & Pins settings");
                await Layout();
            }
            Check(Find<FrameworkElement>("spaces.extras") != null && Find<CheckBox>("spaces.dots") == null &&
                Find<CheckBox>("spaces.plus") == null, "The advanced Spaces group shows dependent options only with one button per space.");
            var search = VisualChildren(settings).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Find a setting");
            search.Text = "Other spaces as dots";
            for (var attempt = 0; attempt < 20 && Find<CheckBox>("spaces.dots") == null; attempt++)
                await Task.Delay(25, token);
            await Layout();
            Check(Find<CheckBox>("spaces.dots") is { IsEnabled: false } disabled &&
                AutomationProperties.GetHelpText(disabled) == "Only with One button per space on", "Settings search explains why dots are unavailable.");
            settings.SwitchTo("Spaces & Pins");
            await Layout();

            await Toggle("spaces.buttons", true);
            await Toggle("spaces.dots", true);
            await Toggle("spaces.heading", true);
            await Toggle("spaces.wrap", true);
            await Toggle("spaces.plus", false);
            Check(prefs.WrapSpaces && SpaceRow().Children.OfType<Button>().Count() == spaces.Count &&
                Find<Button>("NewSpaceButton") == null && VisibleButtons(window).Count(button =>
                    AutomationProperties.GetName(button) == spaces[0].Name) == 2,
                "The advanced switches update wrapping, the heading and the footer through the Settings UI.");

            var dotted = (Button)SpaceRow().Children[1];
            Check(dotted.Content is Ellipse { Width: 4 } dot && (SystemParameters.HighContrast ||
                dot.Fill is SolidColorBrush { Color.R: 40, Color.G: 76, Color.B: 162 }) && dotted.ActualWidth == 14,
                "An inactive colored space has a four-point dot in a fourteen-point slot.");
            dotted.RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice, 0) { RoutedEvent = Mouse.MouseEnterEvent });
            Check(dotted.Content is TextBlock && dotted.ActualWidth == 14 && Equals(dotted.ToolTip, spaces[1].Name),
                "Hover reveals a dot's named icon without moving its hit area.");
            dotted.RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice, 0) { RoutedEvent = Mouse.MouseLeaveEvent });
            await Toggle("spaces.plus", true);
            await Toggle("spaces.dots", false);
            var footer = Find<FrameworkElement>("SidebarFooter")!;
            var plus = Find<Button>("NewSpaceButton")!;
            Check(Math.Abs(plus.TranslatePoint(new Point(plus.ActualWidth, 0), footer).X - footer.ActualWidth) < 1 &&
                !plus.IsDescendantOf(SpaceRow()), "The plus sits in the far corner of the sidebar foot.");
            var cancelNewSpace = window.Dispatcher.InvokeAsync(() =>
            {
                var dialog = window.OwnedWindows.OfType<Window>().SingleOrDefault(item => item.IsVisible && item.Title == "New space");
                if (dialog == null) return false;
                VisualChildren(dialog).OfType<Button>().Single(button => button.IsCancel)
                    .RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                return true;
            }, DispatcherPriority.ApplicationIdle, token);
            plus.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Check(await cancelNewSpace.Task && window.SpaceRows.Count == 11, "The plus opens the New space prompt and Cancel leaves the spaces as they were.");
            window.CloseSettings();
            await Layout();

            prefs.SidebarWidth = 120;
            await Layout(refresh: true);
            var menuDoor = Find<Button>("SpaceMenuButton")!;
            Check(menuDoor.Focusable && menuDoor.IsTabStop && Find<Panel>("SpaceButtons") == null && Find<Button>("NewSpaceButton") == null,
                "A narrow footer replaces the row and its plus with a focusable menu door.");
            var keyPress = Press(menuDoor, Key.Down);
            await Layout();
            var popup = PresentationSource.CurrentSources.OfType<PresentationSource>()
                .SelectMany(source => VisualChildren(source.RootVisual)).OfType<ContextMenu>()
                .Single(menu => menu.IsOpen && menu.PlacementTarget == menuDoor);
            var items = popup.Items.OfType<MenuItem>().ToArray();
            Check(keyPress.Handled && items.Take(spaces.Count).Select(item => item.Header).SequenceEqual(spaces.Select(space => space.Name)) &&
                items.Any(item => Equals(item.Header, "New space…")), "The keyboard opens a native menu with every space in order and New space.");
            var menuItem = new MenuItemAutomationPeer(items[spaces.Count - 1]);
            ((IInvokeProvider)menuItem.GetPattern(PatternInterface.Invoke)).Invoke();
            await Layout();
            Check(window.ActiveProfileSpace == spaces[^1] && !popup.IsOpen, "Selecting an overflow item closes the menu and switches to that space.");
            window.ExecuteCommand("spaces.next");
            await Layout();
            Check(window.ActiveProfileSpace == spaces[0], "The enabled wrap setting takes Next Space from the final space to the first.");

            prefs.Layout = TabLayout.AcrossTop;
            Check(window.MinWidth == Math.Min(640, SystemParameters.WorkArea.Width) &&
                window.MinHeight == Math.Min(420, SystemParameters.WorkArea.Height), "The regular window follows SceneRoot's minimum.");
            window.Width = window.MinWidth;
            await Layout(refresh: true);
            Check(Find<Button>("SpaceMenuButton") != null && Find<Panel>("SpaceButtons") == null,
                "At the minimum top-strip width the menu replaces the space row.");
            window.Width = 1040;
            await Layout();
            AssertInline(Orientation.Horizontal);
            var last = (Button)SpaceRow().Children[spaces.Count - 1];
            Check(Press(last, Key.Home).Handled && Press(last, Key.End).Handled,
                "The space row handles Home and End for keyboard traversal.");
            last.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Layout();
            Check(window.ActiveProfileSpace == spaces[^1] && AutomationProperties.GetItemStatus((Button)SpaceRow().Children[spaces.Count - 1]) == "Current space",
                "The top strip switches to a space beyond the numbered shortcuts and announces the active space.");

            prefs.Layout = TabLayout.Sidebar;
            prefs.Sidebar = SidebarState.Icons;
            window.Height = 720;
            await Layout(refresh: true);
            AssertInline(Orientation.Vertical);
            prefs.AlwaysShowDownloads = true;
            window.Height = window.MinHeight;
            await Layout(refresh: true);
            Check(Find<Button>("SpaceMenuButton") != null && Find<Panel>("SpaceButtons") == null,
                "The space menu replaces the full column at the release minimum.");
            // Simulate a smaller work area with an extension and a download present.
            const string extension = "aaaaaaaaaaaaaaaabbbbbbbbbbbbbbbb";
            window.Library.ExtensionPages.Add(extension, new ExtensionEntry("Column fixture", null, null, null) { Pinned = true });
            window.MinHeight = 340;
            window.Height = 340;
            await Layout(refresh: true);
            var menu = Find<Button>("SpaceMenuButton");
            var tabList = VisualChildren(window).OfType<ScrollViewer>().Single(view => view.IsVisible &&
                AutomationProperties.GetName(view) == "Tab list");
            Check(menu != null && Find<Panel>("SpaceButtons") == null && tabList.ActualHeight >= Metrics.iconTile,
                $"A short icon column keeps a menu and room for tabs. Menu {menu?.ActualHeight}, tab list {tabList.ActualHeight}, " +
                $"footer {Find<FrameworkElement>("SidebarFooter")?.ActualHeight}, window {window.ActualHeight}.");
            var tools = Find<ScrollViewer>("ColumnTools")!;
            Check(tools.ScrollableHeight > 0, $"A crowded column scrolls the tools above the space menu. " +
                $"Tools {tools.ExtentHeight}/{tools.ViewportHeight}, tabs {tabList.ActualHeight}, window {window.ActualHeight}.");
            tools.ScrollToEnd();
            await Layout();
            Check(tools.VerticalOffset > 0 && menu!.IsVisible, "The last tool and the space menu remain reachable.");
            window.Library.ExtensionPages.Remove(extension);
            prefs.AlwaysShowDownloads = false;
            window.MinHeight = Math.Min(420, SystemParameters.WorkArea.Height);
            window.Height = 720;
            await Layout(refresh: true);
            AssertInline(Orientation.Vertical);

            var remote = new Workspace { Name = "Other profile space", Profile = "Profile-" + Guid.NewGuid().ToString("N") };
            var other = app.OpenWindow(new WindowSession { SpaceId = remote.Id, Spaces = [remote] }, show: false);
            try
            {
                prefs.Sidebar = SidebarState.Full;
                prefs.SidebarWidth = 420;
                prefs.ButtonsAtTop = true;
                other.RefreshPreferences();
                other.Show();
                await Idle(other, token);
                var headerSpaces = VisualChildren(other).OfType<StackPanel>().Single(item => item.IsVisible &&
                    AutomationProperties.GetAutomationId(item) == "SpaceButtons");
                Check(DockPanel.GetDock(headerSpaces) == Dock.Right && headerSpaces.Children.OfType<Button>()
                    .Select(AutomationProperties.GetName).SequenceEqual([remote.Name, "New space"]),
                    "Buttons at the top puts the space and its plus in the sidebar's title row.");
                other.Hide();
                prefs.Layout = TabLayout.AcrossTop;
                prefs.ButtonsAtTop = false;
                prefs.ProfilesInOneWindow = true;
                await Layout(refresh: true);
                Check(!VisibleButtons(window).Any(button => AutomationProperties.GetName(button) == remote.Name),
                    "The default switcher remains in its own profile in a merged window.");
                prefs.SpaceButtonsEveryProfile = true;
                await Layout(refresh: true);
                Invoke(window, remote.Name);
                await Idle(other, token);
                Check(other.IsVisible && other.ActiveProfileSpace == remote && window.IsTucked,
                    "An every-profile button switches to the selected profile's own window.");
            }
            finally { other.Close(); }
        }
        finally
        {
            window.Close();
            (prefs.Layout, prefs.Sidebar, prefs.SidebarWidth, prefs.UsesSpaces, prefs.SpaceButtons,
                prefs.SpaceDots, prefs.SpacePlus, prefs.SpaceHeading, prefs.WrapSpaces, prefs.SpaceButtonsEveryProfile,
                prefs.ProfilesInOneWindow, prefs.ButtonsAtTop, prefs.AlwaysShowAddress, prefs.HideSidebarUntilHover,
                prefs.HideProfileButton, prefs.HideBookmarksButton, prefs.AlwaysShowDownloads, prefs.SpacesSpread, prefs.InstantMotion,
                prefs.SettingsPage, prefs.OneWindowProfileOrder) = before;
        }

        static IEnumerable<Button> VisibleButtons(BrowserWindow owner) => VisualChildren(owner).OfType<Button>().Where(button => button.IsVisible);
        T? Find<T>(string id) where T : FrameworkElement => VisualChildren(window).OfType<T>().SingleOrDefault(item =>
            item.IsVisible && AutomationProperties.GetAutomationId(item) == id);
        StackPanel SpaceRow() => Find<StackPanel>("SpaceButtons") ?? throw new InvalidOperationException("The space row is missing.");
        async Task Layout(bool refresh = false)
        {
            if (refresh) window.RefreshPreferences();
            await window.Dispatcher.InvokeAsync(window.UpdateLayout, DispatcherPriority.ApplicationIdle, token);
        }
        async Task Toggle(string id, bool value)
        {
            var toggle = Find<CheckBox>(id) ?? throw new InvalidOperationException("Missing Spaces setting " + id);
            toggle.IsChecked = value;
            toggle.RaiseEvent(new RoutedEventArgs(CheckBox.ClickEvent));
            await Layout();
        }
        KeyEventArgs Press(Button button, Key key)
        {
            var args = new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(button)!, 0, key)
                { RoutedEvent = Keyboard.PreviewKeyDownEvent };
            PlainInput(() => button.RaiseEvent(args));
            return args;
        }
        void AssertInline(Orientation orientation)
        {
            var row = SpaceRow();
            Check(row.Orientation == orientation && row.Children.OfType<Button>().Select(AutomationProperties.GetName)
                .SequenceEqual(spaces.Select(space => space.Name).Append("New space")) && Find<Button>("SpaceMenuButton") == null,
                "An expanded space strip shows every button in order and the plus after the last.");
        }
    }
}
