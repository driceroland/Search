using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseOpenedIconPills(App app, string origin, CancellationToken token)
    {
        Check(app.IsTest && new Uri(origin).IsLoopback, "Opened icon pills use a loopback fixture and a test profile.");
        Check(!new Preferences().OpenedIconPills, "Opened icon pills are off by default.");
        const string setting = "Opened icons as one pill per tab";
        var prefs = app.Prefs;
        var before = (prefs.OpenedIconPills, prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.FoldToIcons,
            prefs.FoldStaysPut, prefs.HideSidebarUntilHover, prefs.InstantMotion, prefs.IconCloseOnEveryTab,
            prefs.IconCloseInMiddle, prefs.PinPreviews, prefs.PageCard, prefs.FloatingColumn, prefs.ShowsPlayer);
        prefs.OpenedIconPills = prefs.FoldStaysPut = prefs.HideSidebarUntilHover = prefs.IconCloseOnEveryTab =
            prefs.IconCloseInMiddle = prefs.PinPreviews = prefs.PageCard = prefs.FloatingColumn = prefs.ShowsPlayer = false;
        prefs.FoldToIcons = prefs.InstantMotion = true;
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Icons;
        var current = new Tab { Url = origin + "/pill/current", Name = "Current pill" };
        var audio = new Tab { Url = origin + "/pill/audio", Name = "Audio pill" };
        var pin = new Tab { Url = origin + "/pill/pin", Name = "Pinned pill" };
        pin.SetPin(true);
        var space = new Workspace
        {
            Tabs = [pin, current, audio], ActiveId = current.Id, Profile = "IconPills-" + Guid.NewGuid().ToString("N")
        };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        try
        {
            var currentPage = window.GetPage(current);
            await WaitFor(currentPage, "/pill/current", token);
            var audioPage = window.GetPage(audio);
            await WaitFor(audioPage, "/pill/audio", token);
            audio.PlayingAudio = true;

            foreach (var right in new[] { false, true })
            {
                prefs.SidebarOnRight = right;
                window.RefreshPreferences();
                window.ShowEdgeColumn(false);
                await Idle(window, token);
                var pageBounds = Bounds(currentPage.View);
                Check(!Rows().Any(), "The closed icon strip has no titled rows.");
                await OpenIcons();
                var off = Parts(current);
                var offPin = Parts(pin);
                Check(SameBounds(pageBounds, Bounds(currentPage.View)), "Opening the icon titles leaves the WebView bounds alone.");
                Check(right ? off.Title.Right < off.Tile.Left : off.Title.Left > off.Tile.Right,
                    "Each title is inward of its icon on the chosen side.");
                Check(Ground(Row(current), "Wash").ActualWidth == Metrics.iconTile,
                    "With the switch off, the active ground is confined to the tile.");
                var cornerSpeaker = FindButton(Row(audio), "Mute tab " + audio.Label);
                Check(cornerSpeaker.ActualWidth < 16 && Bounds(Part(audio, "Tile")).IntersectsWith(Bounds(cornerSpeaker)),
                    "With the switch off, audio is in the icon's corner.");

                await ChangeSwitch(true);
                var on = Parts(current);
                var onPin = Parts(pin);
                Check(SameBounds(off.Tile, on.Tile) && SameBounds(offPin.Tile, onPin.Tile) &&
                    SameTitlePosition(off.Title, on.Title, right) && SameTitlePosition(offPin.Title, onPin.Title, right),
                    "Switching on pills preserves the icon and title positions of loose and pinned tabs.");
                var activeGround = Ground(Row(current), "Wash");
                Check(activeGround.ActualWidth > Metrics.iconTile * 2 && activeGround.CornerRadius.TopLeft == 9,
                    "The active ground is one rounded pill spanning the tile and title.");

                var row = Row(audio);
                var cross = FindButton(row, "Close " + audio.Label);
                var speaker = FindButton(row, "Mute tab " + audio.Label);
                var title = Bounds(Part(audio, "Title"));
                Check(cross.Visibility == Visibility.Hidden && HitButton(Bounds(cross)) == row,
                    "Before hover, the reserved close area belongs to the tab.");
                Check(speaker.ActualWidth == 30 && speaker.ActualHeight == Metrics.iconTile &&
                    HitButton(Bounds(speaker)) == speaker &&
                    (right ? Bounds(speaker).Right < title.Left : Bounds(speaker).Left > title.Right),
                    "The audio target is full height and sits at the inner end of the pill.");
                Hover(row, true);
                Check(Ground(row, "Hover").ActualWidth == row.ActualWidth && cross.IsVisible &&
                    cross.ActualWidth == 30 && cross.ActualHeight == Metrics.iconTile && HitButton(Bounds(cross)) == cross &&
                    (right ? Bounds(cross).Right == Bounds(speaker).Left : Bounds(cross).Left == Bounds(speaker).Right),
                    "Hover reveals a separate full-height close target past the speaker on either side.");
                Hover(row, false);
                Check(cross.Visibility == Visibility.Hidden && HitButton(Bounds(cross)) == row,
                    "Leaving disables the close hit target immediately.");
                Invoke(window, "Mute tab " + audio.Label);
                await Idle(window, token);
                Check(audio.Muted && audioPage.Core!.IsMuted && window.Active == current,
                    "The pill speaker mutes its WebView without selecting the tab.");
                audio.PlayingAudio = false;
                Invoke(window, "Unmute tab " + audio.Label);
                await Idle(window, token);
                Check(!audio.Muted && !audioPage.Core!.IsMuted && window.Active == current,
                    "A muted background pill can be unmuted after playback stops.");
                audio.PlayingAudio = true;
                Check(HitButton(Bounds(Part(audio, "Title"))) == Row(audio), "A title press resolves to the tab button.");
                PlainInput(() => Row(audio).RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent)));
                await Idle(window, token);
                Check(window.Active == audio, "Invoking the pill still selects its tab.");
                window.Select(current, false);

                var closePath = right ? "/pill/close-right" : "/pill/close-left";
                var background = window.OpenTab(origin + closePath, foreground: false);
                background.Name = "Close fixture";
                window.RefreshPreferences();
                await WaitFor(window.GetPage(background), closePath, token);
                await OpenIcons();
                var backgroundRow = Row(background);
                Check(HitButton(Bounds(Part(background, "Title"))) == backgroundRow && backgroundRow.ContextMenu is not null,
                    "The title is part of the same selectable tab and context menu as its icon.");
                Hover(backgroundRow, true);
                Invoke(window, "Close " + background.Label);
                await Idle(window, token);
                Check(!space.Tabs.Contains(background) && window.Active == current,
                    "Closing a background icon pill leaves the active tab alone with corner closes disabled.");

                await ChangeSwitch(false);
                Check(SameBounds(off.Tile, Parts(current).Tile) && Ground(Row(current), "Wash").ActualWidth == Metrics.iconTile,
                    "Turning off the switch restores the separate tile presentation.");
            }
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            (prefs.OpenedIconPills, prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.FoldToIcons,
                prefs.FoldStaysPut, prefs.HideSidebarUntilHover, prefs.InstantMotion, prefs.IconCloseOnEveryTab,
                prefs.IconCloseInMiddle, prefs.PinPreviews, prefs.PageCard, prefs.FloatingColumn, prefs.ShowsPlayer) = before;
            app.PreferencesChanged();
        }

        async Task OpenIcons()
        {
            window.ShowEdgeColumn(true);
            await Idle(window, token);
            Check(window.IsFloatingColumn, "The test opens the folded icon overlay.");
        }

        async Task ChangeSwitch(bool enabled)
        {
            window.ShowSettingsCategory("Appearance");
            await Idle(window, token);
            var settings = VisualChildren(window).OfType<WpfSettings>().Single();
            var advanced = VisualChildren(settings).OfType<Button>().Single(b =>
                AutomationProperties.GetName(b) == "Advanced Appearance settings");
            if (AutomationProperties.GetItemStatus(advanced) != "Expanded")
            {
                advanced.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));
                await Idle(window, token);
            }
            var toggle = VisualChildren(settings).OfType<CheckBox>().Single(box => AutomationProperties.GetName(box) == setting);
            Check(toggle.IsEnabled && toggle.IsChecked == prefs.OpenedIconPills, "Appearance shows the current pill setting.");
            toggle.IsChecked = enabled;
            toggle.RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));
            Check(prefs.OpenedIconPills == enabled, "The native Appearance switch saves the pill preference.");
            window.CloseSettings();
            window.Select(current, false);
            await OpenIcons();
        }

        IEnumerable<Button> Rows() => VisualChildren(window).OfType<Button>().Where(button =>
            AutomationProperties.GetAutomationId(button).StartsWith("OpenedIconRow-", StringComparison.Ordinal));
        Button Row(Tab tab) => Rows().Single(button => AutomationProperties.GetAutomationId(button) == "OpenedIconRow-" + tab.Id);
        FrameworkElement Part(Tab tab, string name) => VisualChildren(Row(tab)).OfType<FrameworkElement>()
            .Single(child => AutomationProperties.GetAutomationId(child) == $"OpenedIcon{name}-{tab.Id}");
        (Rect Tile, Rect Title) Parts(Tab tab) => (Bounds(Part(tab, "Tile")), Bounds(Part(tab, "Title")));
        Rect Bounds(FrameworkElement element) => new(element.TranslatePoint(new Point(), window), element.RenderSize);
        Border Ground(Button row, string brush) => VisualChildren(row).OfType<Border>().Single(border =>
            border.CornerRadius.TopLeft == 9 && ReferenceEquals(border.Background, row.FindResource(brush)));

        Button? HitButton(Rect bounds)
        {
            var point = new Point(bounds.Left + bounds.Width / 2, bounds.Top + bounds.Height / 2);
            for (var hit = window.InputHitTest(point) as Visual; hit is not null; hit = VisualTreeHelper.GetParent(hit) as Visual)
                if (hit is Button candidate) return candidate;
            return null;
        }

        static Button FindButton(Button row, string name) => VisualChildren(row).OfType<Button>()
            .Single(button => AutomationProperties.GetName(button) == name);
        static bool Near(double a, double b) => Math.Abs(a - b) < 1;
        static bool SameBounds(Rect a, Rect b) => Near(a.X, b.X) && Near(a.Y, b.Y) && Near(a.Width, b.Width) && Near(a.Height, b.Height);
        static bool SameTitlePosition(Rect a, Rect b, bool right) => Near(a.Y, b.Y) && Near(right ? a.Right : a.Left, right ? b.Right : b.Left);
        static void Hover(Button row, bool enter) => row.RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice, Environment.TickCount)
            { RoutedEvent = enter ? Mouse.MouseEnterEvent : Mouse.MouseLeaveEvent });
    }
}
