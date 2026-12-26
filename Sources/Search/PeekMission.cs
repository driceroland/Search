using System.Windows.Automation;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal IReadOnlyList<(Tab Owner, TabPage[] Pages)> PeekStacks => browser.Space.Tabs
        .Where(tab => peekStacks.ContainsKey(tab.Id)).OrderByDescending(tab => tab.Id == peekFrom)
        .Select(tab => (tab, peekStacks[tab.Id].ToArray())).ToArray();

    internal void BringPeekToFront(Tab owner, TabPage page)
    {
        DismissOverlay();
        if (!browser.Space.Tabs.Contains(owner) || !peekStacks.TryGetValue(owner.Id, out var pages) ||
            !pages.Remove(page)) return;
        pages.Add(page);
        if (Active != owner) Select(owner, focus: false);
        if (!page.IsDisposed) Front(owner.Id, page);
        page.FocusPage();
        DrawChrome();
    }

    private void ShowPeekOverview()
    {
        DismissOverlay();
        var stacks = PeekStacks;
        if (!Prefs.PeekOverview || stacks.Count == 0) return;
        peek?.RememberPreview(overview: true);
        var wall = new DockPanel { Margin = new Thickness(10) };
        AutomationProperties.SetName(wall, "Peek overview");
        var heading = new DockPanel { Margin = new Thickness(4, 0, 4, 10) };
        var close = Design.Button("Done", "Close peek overview", DismissOverlay);
        DockPanel.SetDock(close, Dock.Right);
        heading.Children.Add(close);
        var clear = Design.Button("Close all peeks", "Close all peeks", () =>
        {
            DismissOverlay();
            CloseAllPeeks();
            DrawChrome();
        });
        DockPanel.SetDock(clear, Dock.Right);
        heading.Children.Add(clear);
        var title = Design.Text("Peeks", "Ink", 19);
        title.VerticalAlignment = VerticalAlignment.Center;
        heading.Children.Add(title);
        DockPanel.SetDock(heading, Dock.Top);
        wall.Children.Add(heading);
        var grid = new WrapPanel();
        foreach (var (owner, pages) in stacks)
        {
            var stack = new StackPanel { Width = 244, Margin = new Thickness(8) };
            var label = Design.Text(owner.Label, "Muted", 13);
            label.TextTrimming = TextTrimming.CharacterEllipsis;
            label.Margin = new Thickness(3, 0, 3, 6);
            stack.Children.Add(label);
            foreach (var page in pages)
            {
                var card = new Grid { Margin = new Thickness(0, 0, 0, 8) };
                var preview = new StackPanel();
                var picture = new Border { Height = 115, CornerRadius = new CornerRadius(8), ClipToBounds = true };
                Design.Use(picture, Border.BackgroundProperty, "Wash");
                if (!page.Tab.Private && page.PreviewImage is { } image)
                    picture.Child = new Image { Source = image, Stretch = Stretch.UniformToFill, VerticalAlignment = VerticalAlignment.Top };
                else if (!page.Tab.Private && page.Favicon is { } icon)
                    picture.Child = new Image { Source = icon, Height = 28, Width = 28 };
                else picture.Child = Design.Icon(page.Tab.Private ? "\uE72E" : "\uE774", "Muted", 22);
                preview.Children.Add(picture);
                var text = Design.Text(page.Tab.Label, "Ink", 12);
                text.TextTrimming = TextTrimming.CharacterEllipsis;
                text.Margin = new Thickness(4, 6, 4, 3);
                preview.Children.Add(text);
                var pick = Design.Button(preview, "Show peek " + page.Tab.Label, () => BringPeekToFront(owner, page),
                    page == peek ? "Wash" : "Tile");
                pick.HorizontalContentAlignment = HorizontalAlignment.Stretch;
                card.Children.Add(pick);
                var remove = Design.Button(Design.Icon("\uE711", "Muted", 10), "Close peek " + page.Tab.Label, () =>
                {
                    RemovePeek(page);
                    DrawChrome();
                    ShowPeekOverview();
                }, "Ground");
                remove.HorizontalAlignment = HorizontalAlignment.Right;
                remove.VerticalAlignment = VerticalAlignment.Top;
                card.Children.Add(remove);
                stack.Children.Add(card);
            }
            grid.Children.Add(stack);
        }
        wall.Children.Add(new ScrollViewer
        {
            Content = grid, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto, MaxHeight = Math.Max(170, ActualHeight - 190)
        });
        ShowCard(wall, width: Math.Min(ActualWidth - 60, 58 + 260 * stacks.Count));
    }
}
