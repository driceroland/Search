using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    // One place in the tab list. Each member still uses Search's normal tab
    // button, so middle-click, previews, audio, tab menus and shortcuts keep
    // their individual owners.
    private bool AddSplitRow(Panel list, Tab tab, TabGroup? group = null, int depth = 0)
    {
        if (tab.IsPin || browser.Space.Splits.Find(split => split.Contains(tab.Id)) is not { Count: >= 2 } ids)
            return false;
        var members = ids.Select(id => browser.Space.Tabs.Find(item => item.Id == id)).OfType<Tab>().ToArray();
        if (members.Length != ids.Count || members.Any(item => item.IsPin || item.GroupId != tab.GroupId ||
            item.Private != tab.Private || item.PutDown)) return false;
        if (members[0] != tab) return true;
        var across = top || !icons && Prefs.SplitsInOneLine;
        var run = new UniformGrid { Rows = across ? 1 : members.Length, Columns = across ? members.Length : 1 };
        var shell = new Border
        {
            Child = run, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(9),
            Margin = new Thickness(!top && !icons && group != null ? Math.Min(depth, 4) * 9 : 0, 0,
                top ? 4 : 0, Metrics.tabGap), ClipToBounds = true
        };
        if (top) shell.Width = Math.Max(145, members.Length * 84);
        AutomationProperties.SetAutomationId(shell, "SplitRow-" + members[0].Id);
        Design.Use(shell, Border.BackgroundProperty, "Tile");
        Design.Use(shell, Border.BorderBrushProperty, "Hairline");
        if (!top && group != null && ParseColor(SpacePalette.Colour(group.FolderColour ?? 1)) is { } accent)
        {
            shell.BorderBrush = new SolidColorBrush(accent);
            shell.BorderThickness = new Thickness(3, 0, 1, 1);
        }

        var buttons = new List<Button>();
        foreach (var member in members)
        {
            var button = MakeTabRow(member, compact: icons, pinned: false, splitMember: true);
            buttons.Add(button);
            button.Width = double.NaN;
            button.Margin = new Thickness(0);
            button.Tag = new CornerRadius(7);
            button.ClipToBounds = true;
            if (across)
            {
                button.Padding = new Thickness(4, 1, 2, 1);
                if (button.Content is DockPanel row)
                {
                    var close = row.Children.OfType<Button>().FirstOrDefault(candidate =>
                        AutomationProperties.GetName(candidate).StartsWith("Close ", StringComparison.Ordinal));
                    if (close is { Visibility: Visibility.Visible })
                    {
                        // Only the half under the pointer makes room for its
                        // own cross. A very narrow half gives up its badge.
                        var leading = row.Children[0];
                        var hovering = false;
                        void ShowCross()
                        {
                            var visible = hovering || close.IsKeyboardFocused;
                            close.Visibility = visible ? Visibility.Visible : Visibility.Collapsed;
                            close.Opacity = visible ? 1 : 0;
                            leading.Visibility = visible && button.ActualWidth < 55 ?
                                Visibility.Collapsed : Visibility.Visible;
                        }
                        button.MouseEnter += (_, _) => { hovering = true; ShowCross(); };
                        button.MouseLeave += (_, _) => { hovering = false; ShowCross(); };
                        close.IsKeyboardFocusedChanged += (_, _) => ShowCross();
                        button.SizeChanged += (_, _) => ShowCross();
                        ShowCross();
                    }
                }
            }
            var part = new Grid();
            part.Children.Add(button);
            if (buttons.Count > 1)
            {
                var before = buttons[^2];
                var divider = new Border
                {
                    IsHitTestVisible = false,
                    HorizontalAlignment = across ? HorizontalAlignment.Left : HorizontalAlignment.Stretch,
                    VerticalAlignment = across ? VerticalAlignment.Stretch : VerticalAlignment.Top,
                    Margin = across ? new Thickness(0, 6, 0, 6) : new Thickness(6, 0, 6, 0)
                };
                if (across) divider.Width = 1;
                else divider.Height = 1;
                Design.Use(divider, Border.BackgroundProperty, "Hairline");
                var selected = Active == member || Active == members[buttons.Count - 2];
                void Line() => divider.Opacity = selected || before.IsMouseOver || button.IsMouseOver ? 0 : 1;
                button.MouseEnter += (_, _) => Line();
                button.MouseLeave += (_, _) => Line();
                before.MouseEnter += (_, _) => Line();
                before.MouseLeave += (_, _) => Line();
                Line();
                part.Children.Add(divider);
            }
            run.Children.Add(part);
        }
        list.Children.Add(shell);
        return true;
    }

    private void AttachSplitDrop(Button button, Tab target)
    {
        if (top || !Prefs.SplitsOnDrop) return;
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(SplitLayout.SettleMilliseconds) };
        var original = button.Content;
        Tab? pending = null;
        SplitSide side = SplitSide.Left;
        Point anchor = default;
        bool shown = false;

        void Clear()
        {
            timer.Stop();
            pending = null;
            if (shown) button.Content = original;
            shown = false;
        }
        void Show()
        {
            timer.Stop();
            if (pending == null || !button.IsLoaded || !browser.CanDropOnTab(pending, target)) { Clear(); return; }
            var preview = new UniformGrid { Columns = 2, Rows = 1, IsHitTestVisible = false };
            foreach (var item in side == SplitSide.Left ? new[] { pending, target } : new[] { target, pending })
            {
                var half = new DockPanel { Margin = new Thickness(3, 0, 3, 0), ClipToBounds = true };
                var badge = MakeTabBadge(item);
                DockPanel.SetDock(badge, Dock.Left);
                half.Children.Add(badge);
                var title = Design.Text(item.Label, "Ink", 11.5);
                title.Margin = new Thickness(4, 0, 0, 0);
                half.Children.Add(title);
                var capsule = new Border { Child = half, CornerRadius = new CornerRadius(6) };
                Design.Use(capsule, Border.BackgroundProperty, item == pending ? "Wash" : "Tile");
                preview.Children.Add(capsule);
            }
            button.Content = preview;
            shown = true;
        }

        timer.Tick += (_, _) => Show();
        button.PreviewDragOver += (_, args) =>
        {
            var point = args.GetPosition(button);
            var position = SplitLayout.DropSide(point.X, point.Y, button.ActualWidth, button.ActualHeight);
            if (position == null || DraggedTab(args) is not { } moved || !browser.CanDropOnTab(moved, target))
            {
                Clear();
                return;
            }
            if (pending != moved || !shown && (point - anchor).Length > 4)
            {
                Clear();
                pending = moved;
                anchor = point;
                timer.Start();
            }
            var flipped = position.Value != side;
            side = position.Value;
            if (flipped && shown) Show();
            args.Effects = DragDropEffects.Move;
            args.Handled = true;
        };
        button.DragLeave += (_, _) => Clear();
        button.Unloaded += (_, _) => Clear();
        button.PreviewDrop += (_, args) =>
        {
            var point = args.GetPosition(button);
            var where = SplitLayout.DropSide(point.X, point.Y, button.ActualWidth, button.ActualHeight);
            var moved = DraggedTab(args);
            var join = shown && pending == moved;
            Clear();
            // The existing Drop handler still reorders a tab if the hand
            // swept past the row without resting over it.
            if (!join || moved == null || where == null || !browser.DropOnTab(moved, target, where.Value)) return;
            args.Handled = true;
            args.Effects = DragDropEffects.Move;
            Draw();
            app.Dirty();
        };
    }
}
