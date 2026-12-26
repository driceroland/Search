using System.Windows.Controls.Primitives;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private Popup? folderPopup;
    private Button? folderAnchor;
    private int folderRequest;

    private void HideHoverCards()
    {
        HideTabPreview();
        folderRequest++;
        folderAnchor = null;
        if (folderPopup is null) return;
        folderPopup.IsOpen = false;
        folderPopup = null;
    }

    private void AttachFolderPeek(Button heading, TabGroup group)
    {
        if (!Prefs.PinFolderPeek || !group.Collapsed || browser.FolderPages(group.Id).Count == 0) return;
        heading.ToolTip = null;
        heading.MouseEnter += async (_, _) =>
        {
            if (MousePressed || !IsActive) return;
            if (heading == folderAnchor && folderPopup != null) { folderRequest++; return; }
            HideHoverCards();
            folderAnchor = heading;
            var request = folderRequest;
            await Task.Delay(500);
            if (request != folderRequest || !heading.IsVisible || !heading.IsMouseOver || MousePressed ||
                !IsActive || closed || FolderCard(group) is not { } card) return;
            card.MouseEnter += (_, _) => ++folderRequest;
            card.MouseLeave += (_, _) => LeaveFolder(heading);
            card.PreviewKeyDown += (_, _) => HideHoverCards();
            folderPopup = CardPopup(heading, card, interactive: true);
            folderPopup.IsOpen = true;
        };
        heading.MouseLeave += (_, _) => LeaveFolder(heading);
        heading.Unloaded += (_, _) => { if (heading == folderAnchor) HideHoverCards(); };
    }

    private async void LeaveFolder(Button heading)
    {
        if (heading != folderAnchor) return;
        if (folderPopup is null) { HideHoverCards(); return; }
        var request = ++folderRequest;
        await Task.Delay(300);
        if (request != folderRequest || heading.IsMouseOver || folderPopup?.Child?.IsMouseOver == true) return;
        HideHoverCards();
        if (hiddenRevealed && !sidebar.IsMouseOver)
        {
            hiddenRevealed = false;
            DrawChrome();
        }
    }

    internal Border? FolderCard(TabGroup group)
    {
        var tabs = browser.FolderPages(group.Id);
        if (tabs.Count == 0) return null;
        var body = new StackPanel { Width = 228, Margin = new Thickness(6) };
        var title = Design.Text(group.Name, "Muted", 11);
        title.Margin = new Thickness(8, 0, 8, 2);
        body.Children.Add(title);
        var rows = new StackPanel();
        foreach (var tab in tabs)
        {
            var row = new DockPanel();
            var icon = MakeTabBadge(tab);
            icon.Margin = new Thickness(0, 0, 8, 0);
            DockPanel.SetDock(icon, Dock.Left);
            row.Children.Add(icon);
            row.Children.Add(Design.Text(tab.Label, "Ink", 12));
            var button = Design.Button(row, tab.Label, () =>
            {
                HideHoverCards();
                if (browser.Space.Tabs.Contains(tab) && tab.GroupId == group.Id) Select(tab, keepFolded: true);
            });
            button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            button.MinHeight = button.Height = 26;
            button.Focusable = false;
            AttachPreview(button, tab);
            rows.Children.Add(button);
        }
        body.Children.Add(new ScrollViewer
        {
            Height = Math.Min(12, tabs.Count) * 26, Content = rows,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, VerticalScrollBarVisibility = ScrollBarVisibility.Auto
        });
        return CardBorder(body);
    }
}
