using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseFold(BrowserWindow window, App app, CancellationToken token)
    {
        var prefs = app.Prefs;
        var settings = VisualChildren(window).OfType<WpfSettings>().Single();
        var search = VisualChildren(settings).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Find a setting");
        foreach (var (words, label) in new (string, string)[]
        {
            ("own sites", "Websites in the side panel"),
            ("translate pages", "Translate pages on this device"),
            ("translation language", "Translation language"),
            ("tidy titles", "Tidy tab titles"),
            ("scroll bars", Scrollbars.Title),
            ("fresh window", "When Search opens"),
            ("bug report", "Found something wrong?"),
            ("MIDI keyboard", "Let sites ask to read a MIDI keyboard"),
            ("profiles in one window", "Profiles in one window"),
            ("without pins", "Tabs dragged out open in a window without pins"),
            ("same tabs", "Same tabs in every window"),
            ("live pages", "Move the page to the window you're using"),
            ("site access", "Where an extension runs"),
            ("SOCKS5", "Proxy"),
            ("fullscreen overlay", "Menu bar over the page in full screen"),
            ("spelling", "Correct spelling as you type"),
            ("inline predictions", "Show inline predictions"),
            ("generate new password", "Suggest strong passwords"),
            ("updates.auto", "Windows updates"),
            ("bench", "Allow local test plans"),
            ("web inspector dark", "Keep the Web Inspector dark"),
            ("120 Hz", FrameRate.Title),
            ("captive portal", "Notice Wi-Fi sign-ins"),
            ("HTTPS first", "Try HTTPS first"),
            ("sync devices", "Sync devices through a folder"),
            ("GitHub", "Show GitHub pull request status on tabs")
        })
        {
            search.Text = words;
            await WaitForSettingsSearch(window, settings, search.Text, token);
            await Idle(window, token);
            Check(VisualChildren(settings).OfType<TextBlock>().Any(text => text.Text == label),
                $"Find {label} by searching Settings for {words}.");
        }
        const string snappyKey = "motion.snappySpaces";
        Check(!prefs.SnappySpaces && !System.Text.Json.JsonSerializer.Serialize(prefs).Contains(snappyKey, StringComparison.Ordinal),
            "The faster spring is optional and its default isn't written to disk.");
        foreach (var phrase in new[] { "snappy spaces", "space spring", "motion" })
        {
            search.Text = phrase;
            await WaitForSettingsSearch(window, settings, search.Text, token);
            await Idle(window, token);
            var spring = VisualChildren(settings).OfType<CheckBox>().Single(box =>
                AutomationProperties.GetName(box) == "Snappier space switches");
            Check(spring.IsChecked == false, "Find the default motion preference by " + phrase);
            if (phrase != "motion") continue;
            spring.IsChecked = true;
            spring.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            var saved = System.Text.Json.JsonSerializer.Serialize(prefs);
            Check(saved.Contains(snappyKey, StringComparison.Ordinal) &&
                System.Text.Json.JsonSerializer.Deserialize<Preferences>(saved)?.SnappySpaces == true,
                "The space switch spring round-trips through the release setting.");
            prefs.SnappySpaces = false;
        }
        search.Text = "folded stays";
        await WaitForSettingsSearch(window, settings, search.Text, token);
        await Idle(window, token);
        var toggle = VisualChildren(settings).OfType<CheckBox>().Single(box =>
            AutomationProperties.GetName(box) == "Only Ctrl+S brings the folded column back");
        Check(toggle.IsChecked == false, "The manual-fold behavior is optional.");
        toggle.IsChecked = true;
        toggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        Check(prefs.FoldStaysPut, "The switch is linked to the saved preference.");
        search.Clear();
        var original = (window.Width, prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.SidebarWidth,
            prefs.FoldToIcons, prefs.HideSidebarUntilHover);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.FoldToIcons = prefs.HideSidebarUntilHover = false;
        window.RefreshPreferences();
        window.RunShortcut(Key.S, ModifierKeys.Control);
        await Idle(window, token);
        Check(prefs.Sidebar == SidebarState.Hidden && !VisualChildren(window).OfType<Border>().Any(item =>
            Equals(item.ToolTip, "Show tabs")), "Manually folded tabs stay hidden when the preference is on.");
        window.RunShortcut(Key.S, ModifierKeys.Control);
        await Idle(window, token);
        Check(prefs.Sidebar == SidebarState.Full, "Ctrl+S restores the folded column.");
        prefs.FoldStaysPut = false;
        prefs.SidebarWidth = 260;
        var motion = prefs.InstantMotion;
        prefs.InstantMotion = true;
        window.Width = 752;
        foreach (var right in new[] { false, true })
        {
            prefs.SidebarOnRight = right;
            window.RefreshPreferences();
            await Idle(window, token);
            window.FocusAddress(true);
            await Idle(window, token);
            // After a resize and a side change the next WPF layout pass can run after ApplicationIdle.
            using var layout = CancellationTokenSource.CreateLinkedTokenSource(token);
            layout.CancelAfter(TimeSpan.FromSeconds(4));
            var input = await Poll(() => VisualChildren(window).OfType<TextBox>().SingleOrDefault(box =>
                    box.IsVisible && box.ActualWidth > 0 && AutomationProperties.GetName(box) == "Search or enter an address"),
                layout.Token, $"The floating address editor never appeared with SidebarOnRight={right}.");
            var field = VisualChildren(window).OfType<Border>().Single(element =>
                AutomationProperties.GetAutomationId(element) == "FloatingAddressField" && element.IsAncestorOf(input));
            var left = field.TranslatePoint(new Point(), window).X;
            var distance = right ? window.ActualWidth - left - field.ActualWidth : left;
            Check(distance >= 273 && Math.Abs(field.ActualWidth - (window.ActualWidth - 288)) < 2,
                "The floating field clears a 260-pixel sidebar on either side. Space left " + distance + ", width " + field.ActualWidth);
            window.RunShortcut(Key.Escape, ModifierKeys.None);
        }
        prefs.InstantMotion = motion;
        (window.Width, prefs.Layout, prefs.Sidebar, prefs.SidebarOnRight, prefs.SidebarWidth,
            prefs.FoldToIcons, prefs.HideSidebarUntilHover) = original;
        window.RefreshPreferences();
        await Idle(window, token);
    }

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
            var caption = strip.Children.OfType<TrafficLights>().Single();
            var red = (TrafficLightButton)caption.Children[0];
            var center = red.TranslatePoint(new Point(red.ActualWidth / 2, red.ActualHeight / 2), strip);
            Check(strip.ActualHeight == (compact ? 36 : 52) &&
                Math.Abs(center.X + strip.Margin.Left - 26) < .6 &&
                Math.Abs(center.Y - strip.ActualHeight / 2) < .6,
                "The 36 and 52 point tab bars keep the close light centered at x = 26.");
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
