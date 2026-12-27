using System.Windows.Automation;
using System.Windows.Interop;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseTabCommands(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.KeepWindowOpen, prefs.CloseWindowWithPage, prefs.CloseUnderField, prefs.FloatingNewTab,
            prefs.FloatingAddressOnCommand, prefs.AlwaysShowAddress, prefs.ClickKeepsName, prefs.ClickRenames,
            prefs.CloseGroupedTabs, prefs.SaveHistory, prefs.Layout, prefs.Sidebar);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.KeepWindowOpen = prefs.SaveHistory = prefs.FloatingAddressOnCommand = true;
        prefs.FloatingNewTab = prefs.AlwaysShowAddress = true;
        prefs.CloseUnderField = prefs.CloseGroupedTabs = false;
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var first = new Tab { Url = origin + "/first", Name = "First tab" };
        var other = new Tab { Url = origin + "/other", Name = "Other tab" };
        var space = new Workspace { Profile = profile, ActiveId = first.Id, Tabs = [first, other] };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
        BrowserWindow? reopened = null;
        Button Tile(Tab tab) => VisualChildren(window).OfType<Button>().Single(button =>
            button.IsVisible && AutomationProperties.GetName(button) == tab.Label);
        async Task KeyPress(Key key, ModifierKeys mods = ModifierKeys.Control)
        {
            Check(window.RunShortcut(key, mods), "Command is bound to " + key);
            await Idle(window, token);
        }
        try
        {
            var page = window.GetPage(first);
            await WaitFor(page, "/first", token);
            Check(window.CopyText(other) == other.Url && window.CopyText() == first.Url && window.Active == first,
                "The background tab menu copies its own page without picking it.");
            window.PeekLink(page, new Uri(origin + "/peek"));
            await Idle(window, token);
            Check(window.CopyText() == origin + "/peek" && window.Active == first, "A peek supplies the address in front.");
            await KeyPress(Key.W);
            Check(window.CopyText() == first.Url && space.Tabs.Count == 2, "Ctrl+W closes the peek first.");
            prefs.ClickKeepsName = true;
            PlainInput(() => Tile(first).RaiseEvent(new RoutedEventArgs(Button.ClickEvent)));
            await Idle(window, token);
            Check(!window.FloatingAddressVisible && !VisualChildren(window).OfType<TextBox>().Any(box =>
                box.IsVisible && AutomationProperties.GetName(box) == "Search or enter an address"),
                "With a permanent address field, a click can leave the title alone.");
            prefs.ClickRenames = true;
            Tile(first).RaiseEvent(new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, MouseButton.Left)
                { RoutedEvent = Control.PreviewMouseDoubleClickEvent });
            await Idle(window, token);
            var editor = window.TabNameEditor!;
            Check(editor is { IsVisible: true }, "Double-clicking a tab shows an inline editor.");
            editor.Text = "Renamed";
            editor.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(window)!,
                Environment.TickCount, Key.Enter) { RoutedEvent = Keyboard.PreviewKeyDownEvent });
            await Idle(window, token);
            Check(first.Name == "Renamed" && window.TabNameEditor == null, "Enter stores the new name.");
            await KeyPress(Key.L);
            Check(window.FloatingAddressVisible, "Ctrl+L opens the address field.");
            await KeyPress(Key.W);
            Check(!window.FloatingAddressVisible && window.Active == first && space.Tabs.Count == 2, "Ctrl+W initially dismisses the field.");
            prefs.CloseUnderField = true;
            await KeyPress(Key.T);
            Check(window.Launching, "Ctrl+T creates a draft.");
            await KeyPress(Key.W);
            Check(!window.Launching && window.Active == first && space.Tabs.Count == 2, "Ctrl+W dismisses a new-tab draft in both modes.");
            await KeyPress(Key.L);
            await KeyPress(Key.W);
            Check(window.Active == other && space.Tabs.Count == 1, "The opt-in closes the page behind the field.");
            await KeyPress(Key.T, ModifierKeys.Control | ModifierKeys.Shift);
            Check(window.Active == first && space.Tabs.Count == 2, "Ctrl+Shift+T returns the page.");
            await WaitFor(window.GetPage(first), "/first", token);
            var group = new TabGroup { Name = "Batch" };
            space.Groups.Add(group);
            first.GroupId = other.GroupId = group.Id;
            await KeyPress(Key.W);
            Check(first.PutDown && !window.HasLivePage(first) && window.Active == other,
                "Ctrl+W puts a grouped page away without forgetting it.");
            prefs.CloseGroupedTabs = true;
            await KeyPress(Key.W);
            Check(!space.Tabs.Contains(other) && space.Tabs.Contains(first), "One press closes just the foreground member.");
            window.Select(first);
            await WaitFor(window.GetPage(first), "/first", token);
            foreach (var extra in space.Tabs.Where(tab => tab != first).ToArray())
            {
                Check(extra.Url == Address.Blank, "Only an empty tab can remain beside the restored group.");
                window.Select(extra);
                await KeyPress(Key.W);
            }
            Check(window.Active == first && space.Tabs.Count == 1, "The restored page is the only one left.");
            first.GroupId = null;
            prefs.CloseWindowWithPage = true;
            await KeyPress(Key.W);
            Check(window.IsClosed, "The last page closes its window when requested.");
            var saved = app.RecentlyClosedWindows.All(profile).Single();
            reopened = app.ReopenWindow(saved.Id, profile);
            Check(reopened?.Active?.Url == first.Url && !app.RecentlyClosedWindows.All(profile).Any(),
                "The last page is recoverable as a window once.");
        }
        finally
        {
            if (reopened is { IsClosed: false }) reopened.CloseRequested();
            if (!window.IsClosed) window.CloseRequested();
            app.ClearHistory(profile);
            (prefs.KeepWindowOpen, prefs.CloseWindowWithPage, prefs.CloseUnderField, prefs.FloatingNewTab,
                prefs.FloatingAddressOnCommand, prefs.AlwaysShowAddress, prefs.ClickKeepsName, prefs.ClickRenames,
                prefs.CloseGroupedTabs, prefs.SaveHistory, prefs.Layout, prefs.Sidebar) = before;
            app.PreferencesChanged();
        }
    }
}
