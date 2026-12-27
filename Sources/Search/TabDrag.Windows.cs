using System.Runtime.InteropServices;
using System.Windows.Interop;
using TabDropPoint = System.Drawing.Point;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private const string TabDragFormat = "Search.Windows.Tab";
    private (Tab Tab, string Token)? activeTabDrag;

    private void DragTab(Button button, Tab tab)
    {
        var space = browser.Space;
        if (activeTabDrag != null || !space.Tabs.Contains(tab)) return;
        HideHoverCards();
        var canLeave = !tab.IsPin && !Transient && !little;
        var cancelled = false;
        TabDropPoint? release = null;
        bool StillHere() => !closed && browser.Space == space && space.Tabs.Contains(tab);

        using (var preview = canLeave ? new TabDragPreview(this, tab) : null)
        {
            void Continue(object sender, QueryContinueDragEventArgs args)
            {
                cancelled |= args.EscapePressed || args.Action == DragAction.Cancel || !StillHere();
                if (cancelled)
                {
                    args.Action = DragAction.Cancel;
                    args.Handled = true;
                }
                else if (!args.KeyStates.HasFlag(DragDropKeyStates.LeftMouseButton))
                    release = Forms.Cursor.Position;
            }

            void Follow(object sender, GiveFeedbackEventArgs args)
            {
                if (preview == null) return;
                var at = Forms.Cursor.Position;
                preview.Move(at);
                var target = WindowAtTabDrop(at);
                var accepts = target != null ? CanMoveDraggedTab(tab, target) : OutsideTabDrag(at) && CanTearOff(tab);
                if (!accepts) return;
                Mouse.SetCursor(Cursors.Arrow);
                args.UseDefaultCursors = false;
                args.Handled = true;
            }

            button.QueryContinueDrag += Continue;
            button.GiveFeedback += Follow;
            try
            {
                var token = Guid.NewGuid().ToString("N");
                activeTabDrag = (tab, token);
                preview?.Move(Forms.Cursor.Position);
                _ = DragDrop.DoDragDrop(button, new DataObject(TabDragFormat, token), DragDropEffects.Move);
            }
            finally
            {
                activeTabDrag = null;
                button.QueryContinueDrag -= Continue;
                button.GiveFeedback -= Follow;
                ClearStageDrop();
                clearSidebarDrop?.Invoke();
            }
        }

        if (!canLeave || cancelled || release is not { } drop || !StillHere()) return;
        if (WindowAtTabDrop(drop) is { } destination)
        {
            if (destination != this) MoveDraggedTab(tab, destination, drop);
        }
        else if (OutsideTabDrag(drop) && CanTearOff(tab))
            MoveToWindow(tab, drop);
    }

    private Tab? DraggedTab(DragEventArgs args) =>
        activeTabDrag is { } drag && args.Data.GetData(TabDragFormat, autoConvert: false) as string == drag.Token &&
        browser.Space.Tabs.Contains(drag.Tab) ? drag.Tab : null;

    private bool CanTearOff(Tab tab) => tab.Url != Address.Blank || tab.Draft.Length > 0 ||
        browser.DrawnTabs.Any(other => other != tab);

    private bool OutsideTabDrag(TabDropPoint point) =>
        !new Rect(RenderSize).Contains(PointFromScreen(new Point(point.X, point.Y)));

    private static BrowserWindow? WindowAtTabDrop(TabDropPoint at)
    {
        const uint root = 2;
        var handle = TabDropRoot(TabDropWindowAt(at), root);
        return handle == 0 ? null : HwndSource.FromHwnd(handle)?.RootVisual as BrowserWindow;
    }

    private bool CanMoveDraggedTab(Tab tab, BrowserWindow destination) => destination != this &&
        !closed && !Transient && !little && !tab.IsPin && browser.Space.Tabs.Contains(tab) &&
        !destination.closed && !destination.Transient && !destination.little &&
        PrivateWindow == destination.PrivateWindow && browser.Space.SharesStore(destination.browser.Space) &&
        !destination.browser.Space.Tabs.Exists(item => item.Id == tab.Id);

    internal bool MoveDraggedTab(Tab tab, BrowserWindow destination, TabDropPoint drop)
    {
        if (!CanMoveDraggedTab(tab, destination)) return false;
        var space = destination.browser.Space;
        if (!CanTransferTab(tab) || !CanMoveDraggedTab(tab, destination) || destination.browser.Space != space) return false;
        var (slot, group) = destination.TabDropSlot(tab, drop);
        if (!TransferTabPage(tab, destination)) return false;
        DetachMovedTab(tab, leaveBlank: true);
        destination.AcceptMovedTab(tab, slot, group, fromDrag: true);
        destination.Activate();
        return true;
    }

    private (int Slot, Guid? Group) TabDropSlot(Tab arriving, TabDropPoint drop)
    {
        var space = browser.Space;
        if (!IsLoaded || InputHitTest(PointFromScreen(new Point(drop.X, drop.Y))) is not Visual hit)
            return (space.Tabs.Count, null);
        foreach (var target in space.Tabs.Where(tab => !tab.IsPin))
        {
            if (!shortcutRows.TryGetValue(target.Id, out var row) || hit != row && !row.IsAncestorOf(hit)) continue;
            var position = row.PointFromScreen(new Point(drop.X, drop.Y));
            var after = top ? position.X > row.ActualWidth / 2 : position.Y > row.ActualHeight / 2;
            var group = target.GroupId;
            var split = space.Splits.Find(ids => ids.Contains(target.Id));
            // A drop beside a split keeps the target's members together.
            // Private tabs stay outside groups, including the group under the pointer.
            bool InRun(Tab item) => group != null && arriving.Private ? item.GroupId == group :
                split?.Contains(item.Id) ?? item == target;
            var index = after ? space.Tabs.FindLastIndex(InRun) + 1 : space.Tabs.FindIndex(InRun);
            return (index, arriving.Private ? null : group);
        }
        return (space.Tabs.Count, null);
    }

    private bool CanTransferTab(Tab tab)
    {
        if (closed || !browser.Space.Tabs.Contains(tab)) return false;
        if (web.GetValueOrDefault(tab.Id) is { } current && PageFillsScreen(current))
        {
            Status("Exit full screen before moving this page.");
            return false;
        }
        var space = browser.Space;
        return CanCloseDocument(tab) && !closed && browser.Space == space && space.Tabs.Contains(tab);
    }

    private bool TransferTabPage(Tab tab, BrowserWindow destination)
    {
        if (web.GetValueOrDefault(tab.Id) is { } page)
        {
            var live = page.Core != null;
            if (live && !page.ReparentWebView(destination))
            {
                Status("The page couldn't be moved to another window.");
                return false;
            }
            web.Remove(tab.Id);
            ForgetFloatingVideo(page);
            page.CancelSwipe();
            if (page.View.Parent is Border host) host.Child = null;
            if (live)
            {
                page.TransferTo(destination);
                destination.EnsureSwipeInput();
                destination.web.Add(tab.Id, page);
            }
            else page.Dispose();
        }
        if (privateSites.Remove(tab.Id, out var local)) destination.privateSites.Add(tab.Id, local);
        return true;
    }

    private void DetachMovedTab(Tab tab, bool leaveBlank)
    {
        DismissOverlay();
        ReleaseFind();
        CancelPageCapture();
        CloseStack(tab.Id);
        TidyTitleClosed(tab);
        RemoveDocument(tab);
        ForgetSwitcherPreview(tab.Id);
        browser.CloseOne(tab, remember: false);
        if (Active == null)
        {
            if (!leaveBlank && (PrivateWindow || Transient || !browser.KeepsEmptyTab && tab.Url == Address.Blank))
            {
                CloseRequested();
                return;
            }
            browser.Open();
        }
        Draw();
    }

    private void AcceptMovedTab(Tab tab, int slot, Guid? group, bool fromDrag)
    {
        DismissOverlay();
        ReleaseFind();
        ClosePeek();
        tab.GroupId = group;
        tab.OpenedFrom = tab.LinkOpener = null;
        // The original mirrored row publishes a removal. The arriving row publishes this page as a new member.
        if (fromDrag && MirrorsTabs) tab.TwinId = null;
        browser.Space.Tabs.Insert(slot, tab);
        browser.Select(tab);
        Draw();
        app.Dirty();
    }

    [DllImport("user32.dll", EntryPoint = "WindowFromPoint")]
    private static extern nint TabDropWindowAt(TabDropPoint point);

    [DllImport("user32.dll", EntryPoint = "GetAncestor")]
    private static extern nint TabDropRoot(nint window, uint flags);

    private sealed class TabDragPreview : IDisposable
    {
        private readonly HwndSource source;
        private readonly Size size;
        private Int32Rect bounds;

        internal TabDragPreview(BrowserWindow owner, Tab tab)
        {
            var title = Design.Text(tab.Label, "Ink", 13);
            title.TextTrimming = TextTrimming.CharacterEllipsis;
            title.VerticalAlignment = VerticalAlignment.Center;
            var row = new DockPanel();
            var mark = owner.web.GetValueOrDefault(tab.Id)?.Favicon is { } icon
                ? (FrameworkElement)new Image { Source = icon, Width = 16, Height = 16 }
                : Symbols.Draw(tab.Private ? "eye.slash" : "globe", "Muted", 16);
            mark.Margin = new Thickness(0, 0, 8, 0);
            DockPanel.SetDock(mark, Dock.Left);
            row.Children.Add(mark);
            row.Children.Add(title);
            var card = new Border
            {
                Child = row, CornerRadius = new CornerRadius(9), Padding = new Thickness(10, 0, 10, 0),
                MinWidth = 100, MaxWidth = 240, Height = 32, BorderThickness = new Thickness(1),
                Background = (Brush)owner.FindResource("Ground"), BorderBrush = (Brush)owner.FindResource("Hairline"),
                IsHitTestVisible = false, Opacity = .95
            };
            title.Foreground = (Brush)owner.FindResource("Ink");
            row.Resources["Muted"] = owner.FindResource("Muted");
            card.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            size = card.DesiredSize;

            var start = Forms.Cursor.Position;
            const int noActivate = 0x08000000, toolWindow = 0x00000080, transparent = 0x00000020;
            source = new HwndSource(new HwndSourceParameters("Search tab drag preview")
            {
                WindowStyle = unchecked((int)0x80000000), // WS_POPUP.
                ExtendedWindowStyle = noActivate | toolWindow | transparent,
                UsesPerPixelOpacity = true, PositionX = start.X, PositionY = start.Y, Width = 1, Height = 1
            });
            source.AddHook(HitTest);
            source.RootVisual = card;
        }

        private static nint HitTest(nint window, int message, nint wParam, nint lParam, ref bool handled)
        {
            if (message != 0x0084) return 0; // WM_NCHITTEST.
            handled = true;
            return -1; // HTTRANSPARENT.
        }

        internal void Move(TabDropPoint at)
        {
            var scale = source.CompositionTarget?.TransformToDevice ?? Matrix.Identity;
            var width = (int)Math.Ceiling(size.Width * scale.M11);
            var height = (int)Math.Ceiling(size.Height * scale.M22);
            var area = Forms.Screen.FromPoint(at).Bounds;
            var x = at.X + 14 + width <= area.Right ? at.X + 14 : at.X - 14 - width;
            var y = at.Y + 17 + height <= area.Bottom ? at.Y + 17 : at.Y - 17 - height;
            var next = new Int32Rect(x, y, width, height);
            if (next == bounds) return;
            bounds = next;
            const uint show = 0x0040, noActivate = 0x0010;
            ShowHoverHwnd(source.Handle, -1, x, y, width, height, show | noActivate);
        }

        public void Dispose() => source.Dispose();
    }
}
