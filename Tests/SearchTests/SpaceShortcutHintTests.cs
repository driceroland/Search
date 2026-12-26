namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseShortcutHints(App app, CancellationToken token)
    {
        const ModifierKeys ctrl = ModifierKeys.Control;
        const ModifierKeys both = ctrl | ModifierKeys.Alt;
        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.ShowsTabShortcuts, prefs.SpacesOnControl, prefs.UsesSpaces,
            prefs.HideSidebarUntilHover);
        prefs.UsesSpaces = prefs.ShowsTabShortcuts = true;
        prefs.SpacesOnControl = prefs.HideSidebarUntilHover = false;
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var tabs = Enumerable.Range(1, 12).Select(n => new Tab { Name = "Number " + n }).ToList();
        var primary = new Workspace { Profile = profile, ActiveId = tabs[0].Id, Tabs = tabs.ToList() };
        var other = new Workspace { Profile = profile, Name = "Work", Tabs = [new Tab()] };
        var window = app.OpenWindow(new WindowSession { SpaceId = primary.Id, Spaces = [primary, other] });
        try
        {
            await Idle(window, token);
            var hints = window.ShortcutNumbers(ctrl);
            Check(hints.Count == 9 && hints[tabs[^1].Id] == 9 && !hints.ContainsKey(tabs[8].Id),
                "Nine identifies the last tab when there are more than nine.");
            window.UpdateHints(ctrl);
            Check(window.NumberHintsShowing == 9, "The numbered tabs have adorners over their rows.");
            window.UpdateHints(ctrl | ModifierKeys.Shift);
            Check(window.NumberHintsShowing == 0, "Adding Shift clears the shortcut numbers.");
            window.UpdateHints(ctrl);
            Check(window.NumberHintsShowing == 9, "Releasing Shift restores the numbers.");
            window.UpdateHints(ModifierKeys.None);
            Check(window.NumberHintsShowing == 0, "Releasing Ctrl removes the numbers.");
            foreach (var n in new[] { 1, 3, 2, 9 })
            {
                var wanted = hints.Single(pair => pair.Value == n).Key;
                Check(window.RunShortcut(Key.D0 + n, ctrl) && Equals(window.Active?.Id, wanted),
                    "The shortcut selects the numbered tab.");
            }
            window.ExecuteCommand("tabs.visitedBack");
            Check(window.Active == tabs[1], "Previous visited tab moves once.");
            window.ExecuteCommand("tabs.visitedBack");
            Check(window.Active == tabs[2], "A second press goes further back.");
            window.ExecuteCommand("tabs.visitedForward");
            Check(window.Active == tabs[1], "Next visited tab walks forward.");
            Check(window.RunShortcut(Key.Tab, ctrl) && window.PickedCard == tabs[2] && !window.SwitcherShown,
                "A quick Ctrl+Tab picks the last row without immediately showing a panel.");
            window.AcceptSwitcher();
            Check(window.Active == tabs[2] && window.PickedCard == null, "Releasing Ctrl takes the chosen tab.");
            window.RunShortcut(Key.Tab, ctrl);
            for (var n = 0; n < 60 && !window.SwitcherShown; n++) await Task.Delay(20, token);
            Check(window.SwitcherShown && window.PickedCard == tabs[1], "Holding Ctrl reveals the grid.");
            window.RunShortcut(Key.M, ctrl);
            Check(tabs[1].Muted && window.SwitcherShown, "Ctrl+M toggles the chosen card's sound.");
            window.RunShortcut(Key.M, ctrl);
            window.RunShortcut(Key.Right, ctrl);
            Check(window.PickedCard != tabs[1], "The arrow keys move the selection in the grid.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(!window.SwitcherShown && window.PickedCard == null && window.Active == tabs[2],
                "Escape leaves the original tab in place.");
            window.RunShortcut(Key.Tab, ctrl);
            window.RunShortcut(Key.W, ctrl);
            Check(!window.CurrentTabs.Contains(tabs[1]) && window.SwitcherShown && window.PickedCard != null,
                "Ctrl+W closes the selected card without dismissing the grid.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);
            Check(window.ShortcutNumbers(both)[other.Id] == 2, "Space hints follow the display order.");
            prefs.SpacesOnControl = true;
            Check(window.ShortcutNumbers(ctrl)[other.Id] == 2 && window.ShortcutNumbers(both)[tabs[^1].Id] == 9,
                "The space preference exchanges the two sets of hints.");
            Check(window.RunShortcut(Key.D2, ctrl) && window.CurrentLinkSpace == other.Id,
                "The numbered space can be selected with the same modifiers.");
            prefs.ShowsTabShortcuts = false;
            Check(window.ShortcutNumbers(ctrl).Count + window.ShortcutNumbers(both).Count == 0,
                "Turning the setting off clears both sets of hints.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.Layout, prefs.Sidebar, prefs.ShowsTabShortcuts, prefs.SpacesOnControl, prefs.UsesSpaces,
                prefs.HideSidebarUntilHover) = saved;
            app.PreferencesChanged();
        }
    }
}
