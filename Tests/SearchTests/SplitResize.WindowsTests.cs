using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseSplitResize(App app, string origin, CancellationToken token)
    {
        var snapped = false;
        var widths = new[] { 400d, 600d, 350d };
        var next = SplitLayout.ResizeNeighbours(widths, 0, 86, snap: true, ref snapped);
        Check(snapped && next.SequenceEqual([500d, 500d, 350d]), "Dragging snaps only the neighbouring panes to equal widths.");
        next = SplitLayout.ResizeNeighbours(widths, 0, 119, snap: true, ref snapped);
        Check(snapped && next[0] == 500, "The divider stays snapped within the release threshold.");
        next = SplitLayout.ResizeNeighbours(widths, 0, 400, snap: true, ref snapped);
        Check(!snapped && next.SequenceEqual([750d, 250d, 350d]), "The divider releases and stops at the minimum pane width.");

        var prefs = app.Prefs;
        var layout = prefs.Layout;
        prefs.Layout = TabLayout.AcrossTop;
        var tabs = Enumerable.Range(1, 3).Select(i => new Tab { Url = origin + $"/resize-{i}" }).ToArray();
        var ids = tabs.Select(tab => tab.Id).ToList();
        var space = new Workspace { Tabs = tabs.ToList(), ActiveId = tabs[1].Id, Splits = [ids] };
        space.SetSplitWidths(ids, [.38, .32, .30]);
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space] }, show: false);
        window.ShowActivated = false;
        window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Width = 1180;
        window.Show();

        try
        {
            await Idle(window, token);
            var pages = tabs.Select(window.GetPage).ToArray();
            GridSplitter[] Dividers() => VisualChildren(window).OfType<GridSplitter>()
                .Where(item => AutomationProperties.GetName(item) == "Resize split pages").ToArray();
            var dividers = Dividers();
            Check(dividers.Length == 2 && dividers.All(item => item.IsVisible && item.ActualWidth == SplitLayout.Gutter),
                "A three-pane split draws two resize grips.");

            var divider = dividers[0];
            void Menu(string title) => divider.ContextMenu!.Items.OfType<MenuItem>()
                .Single(item => Equals(item.Header, title)).RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            void KeyPress(Key key) => divider.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,
                PresentationSource.FromVisual(window)!, Environment.TickCount, key) { RoutedEvent = Keyboard.PreviewKeyDownEvent });
            bool Shares(double a, double b, double c) => ids.Select(space.PaneShare).Zip(new[] { a, b, c })
                .All(pair => Math.Abs(pair.First - pair.Second) < 1e-6);

            KeyPress(Key.Home);
            await Idle(window, token);
            Check(Shares(.35, .35, .30) && Math.Abs(pages[0].View.ActualWidth - pages[1].View.ActualWidth) < 2,
                "Resetting a divider evens its neighbours in the live pane layout.");
            Menu("Even Out");
            Check(Shares(1d / 3, 1d / 3, 1d / 3), "Even Out resets every pane.");
            Check(window.RunShortcut(Key.Z, ModifierKeys.Control) && Shares(.35, .35, .30) && !window.UndoSplitSize(),
                "Ctrl+Z restores one completed sizing change.");

            KeyPress(Key.Right);
            await Idle(window, token);
            var share = space.PaneShare(ids[0]);
            Check(share > .35 && Math.Abs(space.PaneShare(ids[2]) - .30) < .002,
                "A divider's keyboard resize leaves other panes in place.");
            window.Width = 680;
            await Idle(window, token);
            Check(dividers.All(item => !item.IsVisible) && !pages[0].View.IsVisible && pages[1].View.IsVisible &&
                !pages[2].View.IsVisible && space.Panes.SequenceEqual(ids), "A narrow stage shows its focused page and keeps the split.");
            window.ExecuteCommand("paneLeft");
            await Idle(window, token);
            Check(pages[0].View.IsVisible && !pages[1].View.IsVisible, "Moving focus brings the other page into the narrow stage.");
            window.Width = 1180;
            await Idle(window, token);
            dividers = Dividers();
            Check(dividers.Length == 2 && dividers.All(item => item.IsVisible) && pages.All(page => page.View.IsVisible) &&
                Math.Abs(space.PaneShare(ids[0]) - share) < 1e-6, "A wider stage brings back the same pane sizes.");
            divider = dividers[0];
            Menu("Undo Resize");
            Check(Shares(.35, .35, .30), "The divider menu restores the last size after the stage changes width.");

            async Task SplitKey()
            {
                Check(window.RunShortcut(Key.N, ModifierKeys.Control | ModifierKeys.Alt),
                    "Ctrl+Alt+N is bound to the Split View command.");
                await Idle(window, token);
            }
            var focused = window.Active!;
            await SplitKey();
            Check(space.Panes.Count == 1 && window.Active == focused && space.Tabs.Count == 3,
                "The split shortcut on a set separates it and keeps every page.");
            await SplitKey();
            Check(space.Panes.Count == 2 && space.Panes[0] == focused.Id && window.Active?.Url == Address.Blank,
                "On a single page the same shortcut focuses a new blank pane to its right.");
            Check(window.UndoSplitChange() && space.Tabs.Count == 3 && window.Active == focused && space.Panes.Count == 1,
                "Undoing a fresh split removes only the untouched blank pane.");
            await Idle(window, token);
            await SplitKey();
            window.Select(focused);
            await SplitKey();
            Check(space.Panes.Count == 1 && window.Active == focused && space.Tabs.Count == 4,
                "Separating the new pair retains focus, the original document and the new tab.");
        }
        finally
        {
            window.CloseRequested();
            prefs.Layout = layout;
        }
    }
}
