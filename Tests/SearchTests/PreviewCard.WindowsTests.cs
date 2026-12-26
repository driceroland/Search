using System.Windows.Automation;
using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExercisePreviewCards(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var area = new Rect(-1200, 40, 1200, 780);
        var anchor = new Rect(-1000, 200, 150, 30);
        var size = new Size(256, 200);
        Check(BrowserWindow.HoverCardPlacement(anchor, area, size, Dock.Right, 6, 7, 6) == new Rect(-851, 187, 256, 200) &&
            BrowserWindow.HoverCardPlacement(anchor, area, size, Dock.Left, 6, 7, 6) == new Rect(-1196, 187, 256, 200) &&
            BrowserWindow.HoverCardPlacement(anchor, area, size, Dock.Bottom, 6, 7, 6) == new Rect(-1007, 229, 256, 200),
            "The hover cards align beside either column and below a top strip heading, including on a negative-coordinate monitor.");
        var edge = new Rect(-200, 780, 80, 30);
        Check(BrowserWindow.HoverCardPlacement(edge, area, size, Dock.Right, 10, 7, 4, preferClearSide: true) ==
            new Rect(-459, 616, 256, 200) &&
            BrowserWindow.HoverCardPlacement(edge, new Rect(-200, 775, 55, 60), size, Dock.Bottom, 6, 7, 6) ==
            new Rect(-196, 779, 47, 52),
            "A nested card uses the free side, and oversized cards fit within the work area.");
        Check(BrowserWindow.OverFolderPeek(new Point(-846, 210), anchor, new Rect(-844, 194, 240, 200), new DpiScale(1.5, 1.5)) &&
            !BrowserWindow.OverFolderPeek(new Point(-850, 390), anchor, new Rect(-844, 194, 240, 200), new DpiScale(1, 1)),
            "The folder's crossing allowance follows the monitor scale and excludes points away from both surfaces.");
        var portrait = Enumerable.Range(0, 100).SelectMany(y => new byte[] { y < 15 ? (byte)0 : (byte)255, 0,
            y < 15 ? (byte)255 : (byte)0, 255 }).ToArray();
        var picture = BitmapSource.Create(1, 100, 96, 96, PixelFormats.Bgra32, null, portrait, 4);
        var image = new BrowserWindow.HoverPicture(picture);
        image.Measure(new Size(260, 200));
        image.Arrange(new Rect(image.DesiredSize));
        var rendered = new RenderTargetBitmap(260, 170, 96, 96, PixelFormats.Pbgra32);
        rendered.Render(image);
        var sample = new byte[4];
        rendered.CopyPixels(new Int32Rect(130, 150, 1, 1), sample, 4, 0);
        Check(sample[2] == 255, "A portrait preview crops from the top of the original page.");
        rendered.CopyPixels(new Int32Rect(130, 165, 1, 1), sample, 4, 0);
        Check(sample[3] == 0, "The preview image is clipped at the lower edge of its fixed-height viewport.");

        var prefs = app.Prefs;
        var saved = (prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover, prefs.UsesSpaces, prefs.PinPreviews,
            prefs.TabPreviews, prefs.PinFolderPeek, prefs.ListPins, prefs.PinFolders, prefs.InstantMotion);
        var group = new TabGroup { Name = "Preview group", Collapsed = true };
        var folder = new TabGroup { Name = "Preview pins", Collapsed = true, PinFolder = true };
        var nested = new TabGroup { Name = "Nested", Collapsed = true, PinFolder = true, ParentId = folder.Id };
        var liveFolder = new TabGroup { Name = "Preview feed", Collapsed = true, PinFolder = true };
        var active = new Tab();
        var pin = new Tab { Pinned = true, PinnedAsRow = true, GroupId = folder.Id, Url = origin + "/preview-pin", Title = "Unread (3)" };
        var nestedPin = new Tab { Pinned = true, PinnedAsRow = true, GroupId = nested.Id, Url = origin + "/preview-nested" };
        var loose = Enumerable.Range(1, 14).Select(i => new Tab
        {
            Url = origin + "/preview-group-" + i, Title = "Grouped page " + i, GroupId = group.Id
        }).ToArray();
        loose[3].Looked = loose[8].Looked = true;
        loose[3].LastUsed = DateTimeOffset.UtcNow.AddMinutes(-2);
        loose[8].LastUsed = DateTimeOffset.UtcNow.AddMinutes(-1);
        var space = new Workspace { Tabs = [active, pin, nestedPin, .. loose], Groups = [group, folder, nested, liveFolder], ActiveId = active.Id };
        BrowserWindow? source = null;
        try
        {
            prefs.Layout = TabLayout.Sidebar;
            prefs.Sidebar = SidebarState.Full;
            prefs.HideSidebarUntilHover = false;
            prefs.UsesSpaces = true;
            prefs.ListPins = prefs.PinFolders = prefs.PinPreviews = true;
            prefs.TabPreviews = prefs.PinFolderPeek = false;
            source = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] });
            await Idle(source, token);
            Check(source.CanPreviewTab(pin) && !source.CanPreviewTab(loose[0]) && !source.CanPreviewTab(active) &&
                source.FolderCard(group) is null && source.FolderCard(folder) is null,
                "The pin preview setting allows background pins, and the other hover cards default off.");
            prefs.TabPreviews = true;
            Check(source.CanPreviewTab(loose[0]) && !source.CanPreviewTab(active), "The all-tabs setting adds background sidebar rows.");
            space.Splits.Add([active.Id, loose[0].Id]);
            Check(!source.CanPreviewTab(loose[0]), "The visible pane of an active split has no preview.");
            space.Splits.Clear();
            prefs.PinPreviews = false;
            Check(!source.CanPreviewTab(pin) && !source.CanPreviewTab(loose[0], fromFolder: true),
                "Disabling pin previews also suppresses the all-tabs setting on folder rows.");
            prefs.PinPreviews = prefs.PinFolderPeek = true;
            prefs.Layout = TabLayout.AcrossTop;
            source.RefreshPreferences();
            await Idle(source, token);
            Check(!source.CanPreviewTab(loose[0]) && source.CanPreviewTab(loose[0], fromFolder: true),
                "Across the top, loose previews are available from the enabled group's peek list.");
            var groupCard = source.FolderCard(group) ?? throw new InvalidOperationException("The folded group should have a card.");
            LayoutCard(groupCard);
            var scroll = VisualChildren(groupCard).OfType<ScrollViewer>().Single();
            var groupRows = ((StackPanel)scroll.Content).Children.OfType<Button>().ToArray();
            Check(groupCard.ActualWidth == 242 && scroll.ViewportHeight == 12 * 26 && scroll.ExtentHeight == 14 * 26 &&
                groupRows.Select(AutomationProperties.GetName).SequenceEqual(
                    new[] { loose[8], loose[3] }.Concat(loose.Where((_, i) => i != 3 && i != 8)).Select(tab => tab.Label)) &&
                groupRows.All(row => !row.Focusable),
                "The folder card scrolls after twelve rows, with last-viewed members first and unopened members in order.");
            Check(!loose.Any(source.HasLivePage), "Building a group card leaves all of its unopened pages unopened.");

            var heading = VisualChildren(source).OfType<Button>().Single(button => AutomationProperties.GetName(button) == group.Name);
            app.SwitchTo(source);
            heading.Focus();
            var focus = Keyboard.FocusedElement;
            using (var nativeList = source.ShowHoverCard(heading, groupCard, Dock.Bottom, interactive: true)
                ?? throw new InvalidOperationException("The group card should open a native window."))
            {
                Check(focus == heading && SendMessage(nativeList.Handle, 0x0021, 0, 0) == 3 && Keyboard.FocusedElement == focus,
                    "The native folder card accepts a click without activating and keeps the browser's keyboard focus.");
            }

            prefs.Layout = TabLayout.Sidebar;
            source.RefreshPreferences();
            await Idle(source, token);
            var pinCard = source.FolderCard(folder) ?? throw new InvalidOperationException("The folded pin folder should have a card.");
            LayoutCard(pinCard);
            Check(VisualChildren(pinCard).OfType<Button>().Select(AutomationProperties.GetName).SequenceEqual([pin.Label]),
                "A pin folder lists its own tabs, with nested tabs omitted.");
            folder.Collapsed = false;
            liveFolder.FeedUrl = origin + "/preview-unrequested-feed";
            Check(source.FolderCard(folder) is null && source.FolderCard(liveFolder) is null,
                "Open folders and collapsed live feeds have no peek card.");
            liveFolder.FeedUrl = null;
            folder.Collapsed = true;
            var privateTab = new Tab { Private = true, Url = origin + "/preview-private", Title = string.Join(' ', Enumerable.Repeat("Long private title", 20)) };
            var preview = source.PreviewCard(privateTab);
            LayoutCard(preview);
            var title = VisualChildren(preview).OfType<TextBlock>().Single(label => label.Text == privateTab.Title);
            Check(preview.ActualWidth == 262 && preview.Clip is RectangleGeometry corners &&
                !corners.FillContains(new Point(0, 0)) && corners.FillContains(new Point(12, 1)) &&
                title.ActualHeight <= 2 * title.LineHeight && !VisualChildren(preview).OfType<Image>().Any() &&
                !source.HasLivePage(privateTab),
                "The metadata card clips its rounded corners and long titles, and builds no image or page for a private tab.");

            prefs.InstantMotion = true;
            var pinHeading = VisualChildren(source).OfType<Button>().Single(button => AutomationProperties.GetName(button) == folder.Name);
            using (var nativePreview = source.ShowHoverCard(pinHeading, preview, Dock.Right, interactive: false)
                ?? throw new InvalidOperationException("The tab card should open a native window."))
            {
                Check(!BrowserWindow.HoverCardAnimates(prefs) && nativePreview.RootVisual is UIElement { Opacity: 1 } &&
                    SendMessage(nativePreview.Handle, 0x0084, 0, 0) == -1,
                    "The native tab card is immediately visible with reduced motion and passes pointer hits through.");
            }
            prefs.InstantMotion = false;
            Check(BrowserWindow.HoverCardAnimates(prefs) == SystemParameters.ClientAreaAnimation,
                "The native preview fade follows the Windows animation preference when Reduce animations is off.");

            var pageToOpen = groupRows[0];
            pageToOpen.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Idle(source, token);
            Check(group.Collapsed && source.Active == loose[8] && !source.HasLivePage(loose[3]),
                "A folder row opens only its chosen tab and leaves the group folded.");
        }
        finally
        {
            source?.CloseRequested();
            (prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover, prefs.UsesSpaces, prefs.PinPreviews,
                prefs.TabPreviews, prefs.PinFolderPeek, prefs.ListPins, prefs.PinFolders, prefs.InstantMotion) = saved;
            window.RefreshPreferences();
            app.SwitchTo(window);
        }

        static void LayoutCard(Border card)
        {
            card.Measure(new Size(400, 500));
            card.Arrange(new Rect(card.DesiredSize));
            card.UpdateLayout();
        }
    }
}
