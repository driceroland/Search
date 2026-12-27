using System.Windows.Automation;
using System.Windows.Threading;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseFolderHeadings(App app, CancellationToken token)
    {
        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.NarrowsToIcons, prefs.HideSidebarUntilHover,
            prefs.ListPins, prefs.PinFolders, prefs.ArcSidebar, prefs.RoomyTabs);
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.NarrowsToIcons = prefs.HideSidebarUntilHover = false;
        prefs.ListPins = prefs.PinFolders = prefs.RoomyTabs = true;
        prefs.ArcSidebar = false;

        var outer = new TabGroup { PinFolder = true, Name = "Reading", Collapsed = true };
        var inner = new TabGroup { PinFolder = true, Name = "Today", ParentId = outer.Id };
        var group = new TabGroup { Name = "Notes" };
        var active = new Tab { Url = Address.Blank };
        var member = new Tab { Url = "https://example.invalid/notes", Title = "Note", GroupId = group.Id };
        var space = new Workspace { Tabs = [active, member], ActiveId = active.Id, Groups = [outer, inner, group] };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] }, show: false);
        window.ShowActivated = false;
        window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();

        try
        {
            await Ready();
            var folderHeading = Heading(outer)!;
            var groupHeading = Heading(group)!;
            Check(folderHeading.ActualHeight == 36 && groupHeading.ActualHeight == 24 &&
                Disclosure(groupHeading).Visibility == Visibility.Hidden,
                "Roomy folder rows retain tab height and group headings reserve their hover disclosure.");
            Check(Heading(inner) is null && AutomationProperties.GetItemStatus(folderHeading) == "Collapsed folder",
                "A collapsed folder exposes its state and hides its nested heading.");

            DoubleClick(folderHeading);
            await Ready();
            var field = window.TabNameEditor!;
            Check(outer.Collapsed && field.Text == "Reading" && VisualChildren(folderHeading).Contains(field),
                "Double-click opens the name field in a full folder heading and keeps its disclosure state.");
            field.Text = "  Reading list  ";
            Press(field, Key.Enter);
            Check(outer.Name == "Reading list" && window.TabNameEditor == null &&
                AutomationProperties.GetName(folderHeading) == outer.Name, "Enter saves the trimmed name and updates its accessible label.");

            Press(groupHeading, Key.F2);
            await Ready();
            field = window.TabNameEditor!;
            field.Text = "Discard this";
            Press(field, Key.Escape);
            Check(group.Name == "Notes" && !group.Collapsed && window.TabNameEditor == null,
                "F2 edits the group name and Escape cancels the draft.");

            Press(folderHeading, Key.Right);
            await Ready();
            var nestedHeading = Heading(inner)!;
            var expanded = Heading(outer)!;
            Check(!outer.Collapsed && nestedHeading.AllowDrop && AutomationProperties.GetItemStatus(expanded) == "Expanded folder" &&
                ((RotateTransform)Disclosure(expanded).RenderTransform).GetAnimationBaseValue(RotateTransform.AngleProperty) is 0d,
                "Right expands the folder, restores nested drop targets and points the disclosure down.");
            var outerTitle = Title(expanded, outer.Name);
            var innerTitle = Title(nestedHeading, inner.Name);
            Check(Math.Abs(innerTitle.TranslatePoint(new Point(), nestedHeading).X -
                outerTitle.TranslatePoint(new Point(), expanded).X - 14) < .1,
                "Folders indent their title by fourteen DIPs per level.");

            prefs.ArcSidebar = true;
            prefs.RoomyTabs = false;
            window.RefreshPreferences();
            await Ready();
            expanded = Heading(outer)!;
            Check(expanded.ActualHeight == 28 && VisualChildren(expanded).All(item =>
                AutomationProperties.GetAutomationId(item) != "SectionDisclosure"),
                "The Arc folder layout uses its folder mark and the regular tab height.");

            prefs.Sidebar = SidebarState.Icons;
            window.RefreshPreferences();
            await Ready();
            var compact = Heading(outer)!;
            Check(compact.ActualHeight == 18 && Title(compact, "R").FontSize == 9.5 &&
                AutomationProperties.GetName(compact) == "Reading list", "Compact headings show an initial and retain the full accessible name.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.Layout, prefs.Sidebar, prefs.NarrowsToIcons, prefs.HideSidebarUntilHover,
                prefs.ListPins, prefs.PinFolders, prefs.ArcSidebar, prefs.RoomyTabs) = saved;
        }

        Task Ready() => window.Dispatcher.InvokeAsync(window.UpdateLayout, DispatcherPriority.ApplicationIdle, token).Task;
        Button? Heading(TabGroup item) => VisualChildren(window).OfType<Button>().SingleOrDefault(row =>
            AutomationProperties.GetAutomationId(row) == "SectionHeading-" + item.Id);
        static FrameworkElement Disclosure(Button row) => VisualChildren(row).OfType<FrameworkElement>().Single(item =>
            AutomationProperties.GetAutomationId(item) == "SectionDisclosure");
        static TextBlock Title(Button row, string text) => VisualChildren(row).OfType<TextBlock>().Single(item => item.Text == text);
        static void DoubleClick(Button row) => row.RaiseEvent(new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, MouseButton.Left)
            { RoutedEvent = Control.PreviewMouseDoubleClickEvent });
        void Press(UIElement element, Key key) => PlainInput(() => element.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,
            PresentationSource.FromVisual(window)!, Environment.TickCount, key) { RoutedEvent = Keyboard.PreviewKeyDownEvent }));
    }
}
