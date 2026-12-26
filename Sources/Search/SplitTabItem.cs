using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private sealed record StageDrop(Tab Source, Tab Target, SplitEdge Edge, bool Whole, bool Carry);
    private sealed record StageDropArea(Tab Source, Tab Target, SplitFrame Frame, bool Whole, bool Carry, SplitEdge[] Edges)
    {
        internal bool SamePlace(StageDropArea? other) =>
            other != null && Source == other.Source && Target == other.Target && Frame == other.Frame;
    }

    private DispatcherTimer? stageDropTimer;
    private Canvas? stageDropOverlay;
    private StageDropArea? stageDropArea;
    private StageDrop? pendingStageDrop;
    private StageDrop? shownStageDrop;
    private Point stageDropAnchor;
    private Action? clearSidebarDrop;

    private void RegisterSplitStageDrop()
    {
        ClearStageDrop();
        if (stageDropTimer != null) return;
        stageDropTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(SplitLayout.SettleMilliseconds) };
        stageDropTimer.Tick += (_, _) => ShowStageDrop();
        stage.SizeChanged += (_, args) =>
        {
            if (args.HeightChanged && !args.WidthChanged && !CancelSplitResize()) RefreshSplitStage();
            ClearStageDrop();
        };
        stageCard.PreviewDragOver += (_, args) =>
        {
            if (!args.Data.GetDataPresent(TabDragFormat)) return;
            var point = args.GetPosition(stage);
            var area = StageDropUnder(DraggedTab(args), point);
            var target = StageDropAt(area, point);
            if (area == null) ClearStageDrop();
            else if (!area.SamePlace(stageDropArea) || target != pendingStageDrop ||
                target != null && shownStageDrop == null && (point - stageDropAnchor).Length >= 6)
            {
                ClearStageDrop();
                stageDropArea = area;
                pendingStageDrop = target;
                stageDropAnchor = point;
                if (target != null) stageDropTimer.Start();
                PaintStageDropHint(area);
            }
            HoverSplitPane(null);
            args.Effects = target == null ? DragDropEffects.None : DragDropEffects.Move;
            args.Handled = true;
        };
        stageCard.PreviewDragLeave += (_, args) =>
        {
            if (args.Data.GetDataPresent(TabDragFormat) && !new Rect(stage.RenderSize).Contains(args.GetPosition(stage)))
                ClearStageDrop();
        };
        stageCard.PreviewDrop += (_, args) =>
        {
            if (!args.Data.GetDataPresent(TabDragFormat)) return;
            var point = args.GetPosition(stage);
            var target = StageDropAt(StageDropUnder(DraggedTab(args), point), point);
            var accepted = target != null && target == shownStageDrop;
            ClearStageDrop();
            args.Handled = true;
            args.Effects = DragDropEffects.None;
            if (!accepted || target == null ||
                !browser.DropOnPane(target.Source, target.Target, target.Edge, target.Whole, target.Carry)) return;
            args.Effects = DragDropEffects.Move;
            Draw();
            app.Dirty();
        };
        QueryContinueDrag += (_, args) =>
        {
            if (!args.EscapePressed) return;
            ClearStageDrop();
            clearSidebarDrop?.Invoke();
        };
    }

    private void ClearStageDrop()
    {
        stageDropTimer?.Stop();
        if (stageDropOverlay is { } preview) stageSurface.Children.Remove(preview);
        stageDropOverlay = null;
        stageDropArea = null;
        pendingStageDrop = shownStageDrop = null;
    }

    private SplitFrame StageFrame() => new(0, 0, stage.ActualWidth, stage.ActualHeight);

    private StageDropArea? StageDropUnder(Tab? source, Point point)
    {
        if (source == null || Active is not { } active || peek != null || overlay.Visibility == Visibility.Visible ||
            !StageFrame().Contains(point.X, point.Y)) return null;
        var panes = browser.Space.Panes;
        var full = StageFrame();
        var frame = full;
        var target = active;
        var whole = panes.Count > 1 && !panes.Contains(source.Id);
        var carry = !panes.Contains(source.Id) && browser.Space.Splits.Any(split => split.Contains(source.Id));
        if (panes.Count > 1 && soloSplitPane == null)
        {
            var pages = browser.Space.ShapeFor(panes).Geometry(full.Width, full.Height).Pages;
            var index = Array.FindIndex(pages, page => page.Contains(point.X, point.Y));
            if (index < 0 && !whole) return null;
            if (index >= 0 && !whole)
            {
                target = browser.Space.Tabs.First(tab => tab.Id == panes[index]);
                frame = pages[index];
            }
        }
        bool Allowed(SplitEdge edge) => (SplitShape.IsAcross(edge) ||
            frame.Height >= 2 * SplitLayout.MinimumPaneHeight + SplitLayout.Gutter) &&
            browser.PreviewPaneDrop(source, target, edge, whole, carry) != null;
        var edges = Enum.GetValues<SplitEdge>().Where(Allowed).ToArray();
        return edges.Length > 0 ? new(source, target, frame, whole, carry, edges) : null;
    }

    private StageDrop? StageDropAt(StageDropArea? area, Point point)
    {
        if (area == null) return null;
        var shown = shownStageDrop is { } previous && previous.Target == area.Target && previous.Source == area.Source
            ? previous.Edge : (SplitEdge?)null;
        return SplitLayout.DropEdge(area.Frame, point.X, point.Y, shown, area.Edges.Contains) is { } side
            ? new(area.Source, area.Target, side, area.Whole, area.Carry) : null;
    }

    private Canvas StageDropOverlay()
    {
        if (stageDropOverlay != null) return stageDropOverlay;
        var canvas = new Canvas { IsHitTestVisible = false, ClipToBounds = true };
        stageSurface.Children.Insert(stageSurface.Children.IndexOf(stage) + 1, canvas);
        return stageDropOverlay = canvas;
    }

    private void PaintStageDropHint(StageDropArea area)
    {
        const double inset = 6;
        var frame = area.Frame;
        var sideWidth = SplitLayout.SideBand(frame.Width);
        var stackHeight = SplitLayout.StackBand(frame.Height);
        var tint = SystemColors.HighlightColor;
        var fill = new SolidColorBrush(Color.FromArgb(36, tint.R, tint.G, tint.B));
        foreach (var edge in area.Edges)
        {
            var across = SplitShape.IsAcross(edge);
            var before = SplitShape.IsBefore(edge);
            var band = across
                ? new SplitFrame(frame.X + (before ? 0 : frame.Width - sideWidth), frame.Y, sideWidth, frame.Height)
                : new SplitFrame(frame.X + sideWidth, frame.Y + (before ? 0 : frame.Height - stackHeight),
                    frame.Width - sideWidth * 2, stackHeight);
            if (band.Width <= 2 * inset || band.Height <= 2 * inset) continue;
            var icon = new Border
            {
                Child = SplitDirectionIcon(across, 15), CornerRadius = new CornerRadius(12),
                Padding = new Thickness(10, 4, 10, 4), HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            Design.Use(icon, Border.BackgroundProperty, "Ground");
            var hint = new Border
            {
                Child = icon, CornerRadius = new CornerRadius(10), Background = fill,
                BorderThickness = new Thickness(1.5)
            };
            hint.SetResourceReference(Border.BorderBrushProperty, SystemColors.HighlightBrushKey);
            PlaceSplitElement(hint, new(band.X + inset, band.Y + inset, band.Width - 2 * inset, band.Height - 2 * inset));
            StageDropOverlay().Children.Add(hint);
        }
    }

    private static FrameworkElement SplitDirectionIcon(bool across, double size)
    {
        var frame = "M 1,2.1 H 11 V 9.9 H 1 Z ";
        var icon = new System.Windows.Shapes.Path
        {
            Data = Geometry.Parse(frame + (across ? "M 6,2.1 V 9.9" : "M 1,6 H 11")),
            Stretch = Stretch.Uniform, Width = size, Height = size, StrokeThickness = 1.15,
            StrokeLineJoin = PenLineJoin.Round
        };
        Design.Use(icon, System.Windows.Shapes.Shape.StrokeProperty, "Ink");
        return icon;
    }

    private void ShowStageDrop()
    {
        stageDropTimer?.Stop();
        if (pendingStageDrop is not { } target ||
            browser.PreviewPaneDrop(target.Source, target.Target, target.Edge, target.Whole, target.Carry) is not { } preview)
            return;
        shownStageDrop = target;
        var canvas = StageDropOverlay();
        canvas.Children.Clear();
        var full = StageFrame();
        var frame = full;
        if (!target.Whole && browser.Space.Panes.Count > 1 && soloSplitPane == null)
        {
            var current = browser.Space.ShapeFor(browser.Space.Panes);
            // Reordering a page inside its own split redraws the whole proposed layout.
            if (!current.Tabs.Contains(target.Source.Id))
                frame = current.Geometry(full.Width, full.Height).Pages[Array.IndexOf(current.Tabs, target.Target.Id)];
        }
        var source = target.Carry
            ? browser.Space.Splits.Find(split => split.Contains(target.Source.Id))?.ToHashSet() ?? [target.Source.Id]
            : new HashSet<Guid> { target.Source.Id };
        var frames = preview.Geometry(frame.Width, frame.Height, gutter: 2, leastWidth: 0, leastHeight: 0).Pages;
        for (var index = 0; index < preview.Tabs.Length; index++)
        {
            var id = preview.Tabs[index];
            var name = browser.Space.Tabs.Find(tab => tab.Id == id)?.Label ?? "New Tab";
            var text = Design.Text(name, "Ink", 13);
            text.HorizontalAlignment = HorizontalAlignment.Center;
            text.VerticalAlignment = VerticalAlignment.Center;
            var tile = new Border { Child = text, CornerRadius = new CornerRadius(9), ClipToBounds = true,
                BorderThickness = new Thickness(1), Opacity = .94 };
            Design.Use(tile, Border.BackgroundProperty, source.Contains(id) ? "Wash" : "Ground");
            Design.Use(tile, Border.BorderBrushProperty, source.Contains(id) ? "Muted" : "Hairline");
            PlaceSplitElement(tile, frames[index] with { X = frame.X + frames[index].X, Y = frame.Y + frames[index].Y });
            canvas.Children.Add(tile);
        }
    }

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
        var dividers = new List<Border>();
        Button? hovered = null;
        void UpdateJoins()
        {
            bool Lit(int index) => members[index] == Active || buttons[index] == hovered ||
                browser.Selection.Contains(members[index].Id);
            for (var index = 0; index < buttons.Count; index++)
            {
                var before = index > 0 && Lit(index - 1);
                var after = index + 1 < buttons.Count && Lit(index + 1);
                // Square only the side facing a lit neighbour. The two fills
                // then meet without cutting a notch in the shared highlight.
                var start = before ? 0 : 9;
                var end = after ? 0 : 9;
                buttons[index].Tag = across ? new CornerRadius(start, end, end, start)
                    : new CornerRadius(start, start, end, end);
                if (index > 0) dividers[index - 1].Opacity = before || Lit(index) ? 0 : 1;
            }
        }

        foreach (var member in members)
        {
            var button = MakeTabRow(member, compact: icons, pinned: false, splitMember: true);
            buttons.Add(button);
            button.Width = double.NaN;
            button.Margin = new Thickness(0);
            button.MouseEnter += (_, _) => { hovered = button; UpdateJoins(); };
            button.MouseLeave += (_, _) => { if (hovered == button) { hovered = null; UpdateJoins(); } };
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
                dividers.Add(divider);
                part.Children.Add(divider);
            }
            run.Children.Add(part);
        }
        UpdateJoins();
        list.Children.Add(shell);
        return true;
    }

    private void AttachSplitDrop(Button button, Tab target)
    {
        var timer = new DispatcherTimer();
        var original = button.Content;
        var dimmed = new List<(FrameworkElement Row, double Opacity)>();
        Tab? pending = null;
        SplitSide? side = null;
        bool after = false;
        Point anchor = default;
        bool shown = false;

        void Clear()
        {
            timer.Stop();
            if (clearSidebarDrop == Clear) clearSidebarDrop = null;
            pending = null;
            if (shown && side.HasValue) button.Content = original;
            foreach (var (row, opacity) in dimmed) row.SetCurrentValue(OpacityProperty, opacity);
            dimmed.Clear();
            shown = false;
        }
        void Show()
        {
            timer.Stop();
            if (pending == null || !button.IsLoaded) { Clear(); return; }
            if (side == null)
            {
                if (!browser.CanMoveSplitRow(pending, target)) { Clear(); return; }
                foreach (var id in browser.Space.Splits.First(split => split.Contains(pending.Id)))
                {
                    if (id == pending.Id || !shortcutRows.TryGetValue(id, out var row)) continue;
                    dimmed.Add((row, row.Opacity));
                    row.SetCurrentValue(OpacityProperty, row.Opacity * .45);
                }
                shown = true;
                return;
            }
            if (!browser.CanDropOnTab(pending, target)) { Clear(); return; }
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
            if (top || !Prefs.SplitsOnDrop || DraggedTab(args) is not { } moved) { Clear(); return; }
            var point = args.GetPosition(button);
            var position = SplitLayout.DropSide(point.X, point.Y, button.ActualWidth, button.ActualHeight);
            if (!browser.CanDropOnTab(moved, target)) position = null;
            if (position == null && !browser.CanMoveSplitRow(moved, target))
            {
                Clear();
                return;
            }
            var below = point.Y > button.ActualHeight / 2;
            if (pending != moved || side.HasValue != position.HasValue ||
                position == null && below != after || (point - anchor).Length >= 6 && (!shown || position == null))
            {
                clearSidebarDrop?.Invoke();
                Clear();
                pending = moved;
                anchor = point;
                side = position;
                after = below;
                clearSidebarDrop = Clear;
                timer.Interval = TimeSpan.FromMilliseconds(side.HasValue ? SplitLayout.SettleMilliseconds : SplitLayout.PartingMilliseconds);
                timer.Start();
            }
            var flipped = position != side;
            side = position;
            if (flipped && shown) Show();
            args.Effects = DragDropEffects.Move;
            args.Handled = true;
        };
        button.PreviewDragLeave += (_, args) =>
        {
            if (!new Rect(button.RenderSize).Contains(args.GetPosition(button))) Clear();
        };
        button.Unloaded += (_, _) => Clear();
        button.PreviewDrop += (_, args) =>
        {
            var point = args.GetPosition(button);
            var where = SplitLayout.DropSide(point.X, point.Y, button.ActualWidth, button.ActualHeight);
            var moved = DraggedTab(args);
            var below = top ? point.X > button.ActualWidth / 2 : point.Y > button.ActualHeight / 2;
            var join = shown && pending == moved && side.HasValue && side == where;
            var separate = shown && pending == moved && side == null && after == below &&
                (point - anchor).Length < 6 && Prefs.SplitsOnDrop && !top;
            Clear();
            if (moved == null) return;
            if (join && where is { } direction && browser.DropOnTab(moved, target, direction))
            {
                args.Handled = true;
                args.Effects = DragDropEffects.Move;
                Draw();
                app.Dirty();
            }
            else if (!moved.IsPin && browser.Space.Splits.Any(split => split.Contains(moved.Id)))
            {
                args.Handled = true;
                if (!browser.MoveSplitRow(moved, target, below, separate)) return;
                args.Effects = DragDropEffects.Move;
                Draw();
                app.Dirty();
            }
        };
    }
}
