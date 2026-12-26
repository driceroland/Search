namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseAddressLineLaunch(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        prefs.FloatingNewTab = true;
        prefs.AlwaysShowAddress = true;
        prefs.Layout = TabLayout.Sidebar;
        window.RefreshPreferences();
        await Idle(window, token);
        var page = window.Active!;
        var space = window.SpaceRows.First(space => space.Active == page);
        var count = space.Tabs.Count;
        RestingAddress(window).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        await Idle(window, token);
        Check(!window.FloatingAddressVisible, "A click starts at the inline address bar.");
        AddressEditor(window).Text = "unsubmitted words";
        await Press(Key.T);
        Check(window.Launching && window.FloatingAddressVisible && AddressEditor(window).Text == "unsubmitted words",
            "Ctrl+T carries an inline address draft over the page.");
        await Press(Key.T);
        Check(!window.Launching && window.Active == page && space.Tabs.Count == count, "Dismissing the floating field creates no tab.");
        prefs.AlwaysShowAddress = false;
        window.RefreshPreferences();
        await Press(Key.T);
        Check(window.Launching && AddressEditor(window).Text == "unsubmitted words",
            "Reopening after a dismissal restores the draft with the bar turned off.");
        window.RunShortcut(Key.Escape, ModifierKeys.None);
        await Press(Key.T);
        AddressEditor(window).Text = origin + "/address-aside";
        window.SubmitAddress(AddressEditor(window).Text, false, aside: true);
        var created = window.Active!;
        Check(created != page && !window.Launching && space.Tabs.Count == count + 1,
            "Ctrl+Enter opens the typed link in a tab of its own.");
        await WaitFor(window.GetPage(created), "/address-aside", token);
        await Press(Key.T);
        Check(AddressEditor(window).Text == "", "A submitted address does not become a draft.");
        window.SubmitAddress(origin + "/address-float", false);
        var launched = window.Active!;
        Check(launched != created && space.Tabs.Count == count + 2 && created.Url == origin + "/address-aside",
            "Enter opens a new tab without navigating the page underneath.");
        await WaitFor(window.GetPage(launched), "/address-float", token);
        prefs.AlwaysShowAddress = true;
        window.RefreshPreferences();
        await Idle(window, token);
        RestingAddress(window).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        await Press(Key.K);
        Check(window.FloatingAddressVisible && !window.Launching, "Ctrl+K floats after an inline edit.");
        window.RunShortcut(Key.Escape, ModifierKeys.None);
        prefs.FloatingNewTab = false;
        await Press(Key.T);
        Check(window.Active?.Url == Address.Blank && window.FloatingAddressVisible && !window.Launching,
            "A normal new tab gets its own field even with the address line visible.");
        window.RunShortcut(Key.Escape, ModifierKeys.None);
        await Press(Key.L);
        Check(!window.FloatingAddressVisible, "Ctrl+L can work in the address line on a blank tab.");
        window.RunShortcut(Key.Escape, ModifierKeys.None);

        foreach (var (position, above, line, expectedFloat) in new[]
        {
            (SidebarState.Hidden, false, true, true), (SidebarState.Icons, false, true, true),
            (SidebarState.Hidden, true, true, false), (SidebarState.Full, false, false, true),
            (SidebarState.Full, false, true, false)
        })
        {
            prefs.Sidebar = position;
            prefs.AddressAbovePage = above;
            prefs.AlwaysShowAddress = line;
            window.RefreshPreferences();
            await Idle(window, token);
            await Press(Key.L);
            Check(window.FloatingAddressVisible == expectedFloat, "Ctrl+L uses the address bar only when in sight.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
        }
        prefs.Layout = TabLayout.AcrossTop;
        foreach (var high in new[] { true, false })
        {
            prefs.NewTabFieldHigh = high;
            window.RefreshPreferences();
            await Idle(window, token);
            await Press(Key.L);
            Check(!window.FloatingAddressVisible, "An empty tab can use the address line above the tabs.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            await Idle(window, token);
            var home = VisualChildren(window).OfType<Button>().Single(button => button.IsVisible &&
                System.Windows.Automation.AutomationProperties.GetName(button) == "New tab field");
            var parent = (Grid)home.Parent;
            var expected = high ? parent.ActualHeight * .24 : (parent.ActualHeight - 110) / 2;
            Check(Math.Abs(home.TranslatePoint(new Point(), parent).Y - expected) < 2,
                "Escape restores the new tab field at its preferred height.");
        }
        prefs.Layout = TabLayout.Sidebar;
        window.RefreshPreferences();
        await Idle(window, token);

        if (InternationalDomain.CanCheckDisplay)
        {
            const string original = "https://xn--wgv71a119e.test:8443/a?q=%2F#b";
            const string shown = "https://日本語.test:8443/a?q=%2F#b";
            var tab = window.Active!;
            tab.Url = original;
            window.FocusAddress(true);
            await Idle(window, token);
            var editor = AddressEditor(window);
            Check(editor.Text == shown, "The floating address displays an eligible international hostname.");
            editor.SelectAll();
            Check(CopySelection() == original, "Copying the full address keeps the original URL.");
            editor.Select(0, 5);
            Check(CopySelection() == "https", "A partial selection stays as selected.");
            editor.Text = shown.Replace("#b", "#c");
            editor.SelectAll();
            Check(CopySelection() == editor.Text, "An edited address is copied literally.");
            tab.Url = Address.Blank;
            window.RunShortcut(Key.Escape, ModifierKeys.None);

            string CopySelection()
            {
                var data = new DataObject(DataFormats.UnicodeText, editor.SelectedText);
                editor.RaiseEvent(new DataObjectCopyingEventArgs(data, false));
                return (string)data.GetData(DataFormats.UnicodeText);
            }
        }

        async Task Press(Key key)
        {
            Check(window.RunShortcut(key, ModifierKeys.Control), "Shortcut Ctrl+" + key);
            await Idle(window, token);
        }
    }
}
