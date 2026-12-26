using System.Windows.Controls.Primitives;
using System.Windows.Interop;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private HwndSource? folderPopup;
    private Button? folderAnchor;
    private int folderRequest;

    private void HideHoverCards()
    {
        HideTabPreview();
        HideFolderPeek();
    }

    private void HideFolderPeek()
    {
        folderRequest++;
        folderAnchor = null;
        if (previewFromFolder && previewAnchor is { } pending) LeavePreview(pending);
        if (shownPreviewFromFolder) CloseTabPreview();
        var peek = folderPopup;
        folderPopup = null;
        peek?.Dispose();
        UpdateHoverInput();
        if (peek is not null && OverPage && !edgeColumn.IsMouseOver) LeaveColumn(1);
    }

    private void AttachFolderPeek(Button heading, TabGroup group)
    {
        if (browser.FolderPages(group.Id).Count == 0) return;
        heading.ToolTip = null;
        heading.MouseEnter += async (_, _) =>
        {
            if (MousePressed || !IsActive || heading == folderAnchor) return;
            HideFolderPeek();
            folderAnchor = heading;
            var request = folderRequest;
            UpdateHoverInput();
            await Task.Delay(500);
            if (request != folderRequest) return;
            var pages = browser.FolderPages(group.Id);
            if (!Ready() || !heading.IsMouseOver || MousePressed || pages.Count == 0)
            {
                HideFolderPeek();
                return;
            }
            var card = FolderCard(group, pages);
            var side = top ? Dock.Bottom : Prefs.SidebarOnRight ? Dock.Left : Dock.Right;
            folderPopup = ShowHoverCard(heading, card, side, interactive: true);
            if (folderPopup is null)
            {
                HideFolderPeek();
                return;
            }
            var bounds = HoverScreenBounds(heading);
            var pageIds = pages.Select(tab => tab.Id).ToArray();
            long? awaySince = null;
            while (request == folderRequest)
            {
                await Task.Delay(100);
                if (request != folderRequest) return;
                if (!Ready() || HoverScreenBounds(heading) != bounds ||
                    !browser.FolderPages(group.Id).Select(tab => tab.Id).SequenceEqual(pageIds)) break;
                var now = Environment.TickCount64;
                var cursor = System.Windows.Forms.Cursor.Position;
                var pointer = new Point(cursor.X, cursor.Y);
                var dpi = VisualTreeHelper.GetDpi(heading);
                var list = HoverScreenBounds(card);
                if (OverFolderPeek(pointer, bounds, list, dpi)) awaySince = null;
                else awaySince ??= now;
                if (awaySince is { } since && now - since > 300) break;
            }
            HideFolderPeek();
        };
        heading.MouseLeave += (_, _) =>
        {
            if (heading == folderAnchor && folderPopup is null) HideFolderPeek();
        };
        heading.Unloaded += (_, _) => { if (heading == folderAnchor) HideFolderPeek(); };

        bool Ready() => !closed && IsActive && heading.IsVisible && (!barHidden || OverPage) &&
            PresentationSource.FromVisual(heading) is not null;
    }

    internal static bool OverFolderPeek(Point pointer, Rect heading, Rect list, DpiScale dpi)
    {
        if (!heading.IsEmpty)
        {
            heading.Inflate(4 * dpi.DpiScaleX, 2 * dpi.DpiScaleY);
            if (heading.Contains(pointer)) return true;
        }
        if (list.IsEmpty) return false;
        list.Inflate(4 * dpi.DpiScaleX, 4 * dpi.DpiScaleY);
        return list.Contains(pointer);
    }

    internal Border? FolderCard(TabGroup group)
    {
        var tabs = browser.FolderPages(group.Id);
        return tabs.Count == 0 ? null : FolderCard(group, tabs);
    }

    private Border FolderCard(TabGroup group, IReadOnlyList<Tab> tabs)
    {
        const double rowHeight = 26;
        var body = new Grid { Margin = new Thickness(6) };
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        body.RowDefinitions.Add(new RowDefinition());
        var title = Design.Text(group.Name, "Muted", 11);
        title.FontWeight = FontWeights.Medium;
        title.Margin = new Thickness(8, 0, 8, 4);
        body.Children.Add(title);
        var rows = new StackPanel();
        foreach (var tab in tabs)
        {
            var row = new DockPanel();
            var icon = MakeTabBadge(tab);
            icon.Margin = new Thickness(0, 0, 8, 0);
            if (PreviewAsleep(tab)) icon.Opacity = .55;
            DockPanel.SetDock(icon, Dock.Left);
            row.Children.Add(icon);
            row.Children.Add(Design.Text(tab.Label, "Ink", 12));
            var button = Design.Button(row, tab.Label, () =>
            {
                HideHoverCards();
                if (browser.FolderPages(group.Id).Contains(tab)) Select(tab, keepFolded: true);
            });
            button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            button.Height = rowHeight;
            button.MinHeight = 0;
            button.Padding = new Thickness(8, 0, 8, 0);
            button.Tag = new CornerRadius(6);
            button.Focusable = false;
            button.ToolTip = null;
            AttachPreview(button, tab, fromFolder: true);
            rows.Children.Add(button);
        }
        var scroll = new ScrollViewer
        {
            MaxHeight = Math.Min(12, tabs.Count) * rowHeight, Content = rows, Focusable = false,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, VerticalScrollBarVisibility = ScrollBarVisibility.Auto
        };
        var scrollbar = new Style(typeof(ScrollBar));
        scrollbar.Setters.Add(new Setter(FocusableProperty, false));
        scroll.Resources[typeof(ScrollBar)] = scrollbar;
        Grid.SetRow(scroll, 1);
        body.Children.Add(scroll);
        var card = CardBorder(body);
        card.Width = 242;
        return card;
    }
}
