using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseTabsSettings(App app, CancellationToken token)
    {
        var prefs = app.Prefs;
        var layout = (prefs.Layout, prefs.Sidebar, prefs.AlwaysShowAddress, prefs.NarrowsToIcons, prefs.Narrowed);
        var shortcuts = (prefs.UsesSpaces, prefs.SpacesOnControl);
        var sleep = (prefs.SleepTabs, prefs.SleepAfterMinutes, prefs.SleepsSelfSaving);
        var memory = prefs.ShowsTabMemory;
        var closing = (prefs.KeepWindowOpen, prefs.CloseWindowWithPage);
        var window = app.OpenWindow(new WindowSession { Width = 1280, Height = 680 }, show: false);
        window.ShowActivated = window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        try
        {
            prefs.Layout = TabLayout.Sidebar;
            prefs.Sidebar = SidebarState.Icons;
            prefs.AlwaysShowAddress = true;
            prefs.SleepTabs = false;
            prefs.SleepAfterMinutes = 47;
            prefs.SleepsSelfSaving = true;
            prefs.ShowsTabMemory = false;
            prefs.UsesSpaces = true;
            prefs.SpacesOnControl = true;
            window.ShowSettingsCategory("Tabs");
            await Idle(window, token);
            var view = VisualChildren(window).OfType<WpfSettings>().Single();
            var search = Named<TextBox>("Find a setting");

            T Named<T>(string name) where T : FrameworkElement => VisualChildren(view).OfType<T>()
                .Single(item => AutomationProperties.GetName(item) == name);
            T? ById<T>(string id) where T : FrameworkElement => VisualChildren(view).OfType<T>()
                .SingleOrDefault(item => AutomationProperties.GetAutomationId(item) == id);
            void Press(string title) => Named<Button>(title).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            async Task SearchFor(string query)
            {
                search.Text = query;
                await WaitForSettingsSearch(window, view, query, token);
                await Idle(window, token);
            }

            Check(ById<StackPanel>("tabs.marks") == null && ById<CheckBox>("tabs.memory") == null,
                "Tab titles and indicators starts inside the collapsed Advanced settings.");
            Check(ById<CheckBox>("tabs.sleep.selfSaving") == null && prefs.SleepAfterMinutes == 47 &&
                AutomationProperties.GetItemStatus(Named<Button>("Never")) == "Selected",
                $"Never hides the autosave line and preserves a custom sleep interval. {prefs.SleepTabs}, {prefs.SleepAfterMinutes}, {AutomationProperties.GetItemStatus(Named<Button>("Never"))}, {ById<CheckBox>("tabs.sleep.selfSaving") != null}.");

            Press("Advanced Tabs settings");
            await Idle(window, token);
            var close = ById<StackPanel>("tabs.closeShortcut")!;
            Check(VisualChildren(close).OfType<CheckBox>().Select(AutomationProperties.GetAutomationId).SequenceEqual(
                ["tabs.closeGroupedTabs", "tabs.keepWindow", "tabs.closeWindowWithPage", "tabs.closeUnderField"]),
                "The four Ctrl+W rules form one panel in release order.");
            foreach (var id in new[] { "tabs.keepWindow", "tabs.closeWindowWithPage" })
            {
                var toggle = ById<CheckBox>(id)!;
                toggle.IsChecked = true;
                toggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                await Idle(window, token);
                Check(prefs.KeepWindowOpen != prefs.CloseWindowWithPage && ById<CheckBox>(id)?.IsChecked == true &&
                    ById<CheckBox>("tabs.keepWindow")?.IsChecked == prefs.KeepWindowOpen &&
                    ById<CheckBox>("tabs.closeWindowWithPage")?.IsChecked == prefs.CloseWindowWithPage,
                    "The mutually exclusive last-tab settings redraw together.");
            }
            var marks = ById<StackPanel>("tabs.marks")!;
            var expected = new List<string>
            {
                "tabs.sleep.dim", "tabs.sleep.dimWaitingPins", "tabs.keepAwakeRing", "pins.colours", "tabs.memory",
                "tabs.shortcuts", "tabs.groupColourBelow", "tabs.pullRequestStatus"
            };
            if (TidyTitles.Available) expected.Add("tabs.tidy");
            var switches = VisualChildren(marks).OfType<CheckBox>().ToArray();
            Check(Grid.GetRow(marks) == 1 && switches.All(box => box.IsEnabled) &&
                switches.Select(AutomationProperties.GetAutomationId).SequenceEqual(expected),
                "The indicators share a single wide row in release order and are available in icons-only mode with automatic sleep off.");
            Check(AutomationProperties.GetName(ById<CheckBox>("tabs.shortcuts")!) == "Show tab numbers while Ctrl+Alt is held" &&
                ById<CheckBox>("tabs.clickKeepsName") == null && ById<CheckBox>("tabs.clickRenames") == null,
                "Swapped space keys change the shortcut label, and icons-only mode omits title click switches.");

            var hover = ById<CheckBox>("tabs.memory")!;
            hover.IsChecked = true;
            hover.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Check(prefs.ShowsTabMemory, "The memory switch in the wide row writes the existing preference.");

            await SearchFor("ram process");
            Check(ById<StackPanel>("tabs.marks") == null && ById<CheckBox>("tabs.memory")?.IsChecked == true,
                "A renderer-memory search finds the individual live control.");
            Press("Open Tabs at Tab titles and indicators");
            await Idle(window, token);
            Check(search.Text.Length == 0 && ById<StackPanel>("tabs.marks") != null &&
                AutomationProperties.GetItemStatus(Named<Button>("Advanced Tabs settings")) == "Expanded",
                "The indicator search breadcrumb opens the Advanced group in Tabs.");
            await SearchFor("github");
            Check(ById<StackPanel>("tabs.marks") != null && ById<CheckBox>("tabs.pullRequestStatus") != null,
                "A matching wide row contains the PR control exactly once.");

            await SearchFor("tabs.clickKeepsName");
            var keepName = ById<CheckBox>("tabs.clickKeepsName");
            Check(keepName is { IsEnabled: false } && AutomationProperties.GetHelpText(keepName).Contains("tab titles visible"),
                "Search keeps an inapplicable title control visible with its requirement.");
            prefs.Layout = TabLayout.AcrossTop;
            prefs.AlwaysShowAddress = false;
            view.SwitchTo("Tabs");
            await Idle(window, token);
            Check(ById<CheckBox>("tabs.clickRenames") is { IsEnabled: true } && ById<CheckBox>("tabs.clickKeepsName") == null,
                "Across-the-top titles can be renamed, while keeping the title on click needs the visible address bar.");

            Press("Sooner");
            await Idle(window, token);
            Check(prefs.SleepTabs && prefs.SleepAfterMinutes == (int)SleepPace.Sooner &&
                ById<CheckBox>("tabs.sleep.selfSaving")?.IsChecked == true,
                "A sleep segment saves its pace and restores the autosave control's chosen state.");
            Press("Never");
            await SearchFor("Google Docs autosave");
            Check(!prefs.SleepTabs && prefs.SleepsSelfSaving && ById<CheckBox>("tabs.sleep.selfSaving") is { IsEnabled: false },
                "Turning off sleep preserves the dependent preference and disables its search result.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.Layout, prefs.Sidebar, prefs.AlwaysShowAddress, prefs.NarrowsToIcons, prefs.Narrowed) = layout;
            (prefs.UsesSpaces, prefs.SpacesOnControl) = shortcuts;
            (prefs.SleepTabs, prefs.SleepAfterMinutes, prefs.SleepsSelfSaving) = sleep;
            prefs.ShowsTabMemory = memory;
            (prefs.KeepWindowOpen, prefs.CloseWindowWithPage) = closing;
            app.PreferencesChanged();
        }
    }
}
