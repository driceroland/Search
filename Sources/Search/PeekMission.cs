using System.Windows.Automation;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private PeekMission? peekMission;
    private bool PeekMissionVisible => peekMission is { } mission && overlay.Children.Contains(mission.Layer);
    internal bool AnimatePeeks => !Prefs.InstantMotion && SystemParameters.ClientAreaAnimation;

    internal IReadOnlyList<(Tab Owner, TabPage[] Pages)> PeekStacks => browser.Space.Tabs
        .Where(tab => peekStacks.ContainsKey(tab.Id)).OrderByDescending(tab => tab.Id == peekFrom)
        .Select(tab => (tab, peekStacks[tab.Id].ToArray())).ToArray();

    internal void BringPeekToFront(Tab owner, TabPage page)
    {
        DismissOverlay();
        if (page.IsDisposed || !browser.Space.Tabs.Contains(owner) ||
            !peekStacks.TryGetValue(owner.Id, out var pages) || !pages.Remove(page)) return;
        pages.Add(page);
        if (peekFrom != owner.Id && Active != owner) Select(owner, focus: false);
        Front(owner.Id, page);
        if (!page.IsDisposed) page.FocusPage();
        DrawChrome();
    }

    private bool TakePeekKey(Key key, ModifierKeys mods)
    {
        if (PeekMissionVisible && (key == Key.Escape && mods == ModifierKeys.None || key == Key.W && mods == Ctrl))
        {
            ClosePeekMission();
            return true;
        }
        if (peek is not { } page || !CanKeepPeekWithKey(page) || page.View.IsKeyboardFocusWithin ||
            key != Key.Enter || mods != Ctrl && mods != (Ctrl | Alt)) return false;
        KeepPeek(mods.HasFlag(Alt));
        return true;
    }

    private bool CanKeepPeekWithKey(TabPage page) => !closed && page == peek && !page.IsDisposed &&
        !PeekMissionVisible && overlay.Visibility != Visibility.Visible && peekInField == null &&
        findBox?.IsKeyboardFocusWithin != true &&
        Keyboard.FocusedElement is not (System.Windows.Controls.Primitives.TextBoxBase or PasswordBox);

    internal void KeepPeekFromPage(TabPage page, bool beside)
    {
        if (IsActive && page.View.IsKeyboardFocusWithin && CanKeepPeekWithKey(page)) KeepPeek(beside);
    }

    private void ShowPeekOverview()
    {
        if (!Prefs.PeekOverview || peekStacks.Count == 0 || PeekMissionVisible) return;
        DismissOverlay();
        peek?.ReleasePointer();
        peek?.CancelPermission();
        var mission = new PeekMission(this);
        peekMission = mission;
        overlay.Background = new SolidColorBrush(Color.FromArgb(82, 0, 0, 0));
        overlay.MouseDown -= OutsideCard;
        overlay.Visibility = Visibility.Visible;
        overlay.Children.Add(mission.Layer);
        mission.Refresh();
        FocusMission(mission, mission.Back);
        if (peek is { } top) _ = UpdateMissionPicture(mission, top);
    }

    private static async Task UpdateMissionPicture(PeekMission mission, TabPage top)
    {
        await top.CaptureBrowserPreview();
        mission.UpdatePreview(top);
    }

    private void RefreshPeekMission()
    {
        if (closed || peekMission is not { Closing: false } mission || !PeekMissionVisible) return;
        if (peekStacks.Count == 0 || !Prefs.PeekOverview) ClosePeekMission(animate: false);
        else mission.Refresh();
    }

    private void ClosePeekMission(bool animate = true)
    {
        if (peekMission is not { Closing: false } mission || !PeekMissionVisible) return;
        mission.Closing = true;
        if (animate && AnimatePeeks)
            FadeMission(mission, TimeSpan.FromMilliseconds(160), Finish);
        else Finish();

        void Finish()
        {
            if (peekMission != mission || !PeekMissionVisible) return;
            DismissOverlay();
            (peek ?? ActivePage)?.FocusPage();
        }
    }

    private void CloseMissionPeeks(PeekMission mission)
    {
        if (peekMission != mission || !PeekMissionVisible || mission.Closing) return;
        mission.Closing = true;
        CloseAllPeeks(dismissMission: false);
        DrawChrome();
        if (AnimatePeeks)
        {
            mission.SendCardsToCloseAll();
            FadeMission(mission, TimeSpan.FromMilliseconds(240 + 8 * 12), Finish);
        }
        else Finish();

        void Finish()
        {
            if (peekMission != mission || !PeekMissionVisible) return;
            DismissOverlay();
            ActivePage?.FocusPage();
        }
    }

    private static void FadeMission(PeekMission mission, TimeSpan duration, Action complete)
    {
        mission.Layer.IsHitTestVisible = false;
        var fade = new DoubleAnimation(1, 0, duration);
        fade.Completed += (_, _) => complete();
        mission.Layer.BeginAnimation(OpacityProperty, fade);
    }

    private void FocusMission(PeekMission mission, Button control)
    {
        control.Focus();
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (peekMission == mission && PeekMissionVisible && !mission.Closing &&
                !mission.Layer.IsKeyboardFocusWithin) control.Focus();
        });
    }

    private static FrameworkElement PeekPicture(TabPage page, Image? preview = null)
    {
        var surface = new Grid { ClipToBounds = true, IsHitTestVisible = false };
        Design.Use(surface, Panel.BackgroundProperty, "Wash");
        var fallback = PeekMark(page.Tab, page.Favicon, 30);
        fallback.HorizontalAlignment = HorizontalAlignment.Center;
        fallback.VerticalAlignment = VerticalAlignment.Center;
        surface.Children.Add(fallback);
        if (!page.Tab.Private && (preview != null || page.PreviewImage != null))
        {
            preview ??= new Image { Source = page.PreviewImage };
            preview.Stretch = Stretch.UniformToFill;
            surface.Children.Add(preview);
        }
        return surface;
    }

    private static FrameworkElement PeekMark(Tab tab, ImageSource? icon, double size)
    {
        FrameworkElement mark = tab.Private ? Design.Icon("\uE72E", "Muted", size * .72)
            : icon != null ? new Image { Source = icon, Stretch = Stretch.Uniform }
            : Design.Text(PeekSite(tab).FirstOrDefault('•').ToString().ToUpperInvariant(), "Muted", size * .72);
        mark.Width = size;
        mark.Height = size;
        if (mark is TextBlock text) text.TextAlignment = TextAlignment.Center;
        return mark;
    }

    private static string PeekSite(Tab tab) =>
        Uri.TryCreate(tab.Url, UriKind.Absolute, out var url) && Peek.IsWeb(url)
            ? url.Host.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? url.Host[4..] : url.Host
            : tab.Label;

    private sealed class PeekMission
    {
        private readonly BrowserWindow owner;
        private readonly Canvas canvas = new() { ClipToBounds = true };
        private readonly Canvas flight = new() { IsHitTestVisible = false };
        private readonly ScrollViewer scroll = new()
        {
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Padding = new Thickness(0), ClipToBounds = true, Focusable = false
        };
        private readonly Button clear;
        private readonly List<MissionGroup> groups = [];
        private bool entering = true;

        internal Grid Layer { get; } = new() { ClipToBounds = true, Background = Brushes.Transparent };
        internal Button Back { get; }
        internal bool Closing { get; set; }

        internal PeekMission(BrowserWindow owner)
        {
            this.owner = owner;
            AutomationProperties.SetAutomationId(Layer, "PeekMissionControl");
            AutomationProperties.SetName(Layer, "Peek Mission Control");
            KeyboardNavigation.SetTabNavigation(Layer, KeyboardNavigationMode.Cycle);
            KeyboardNavigation.SetDirectionalNavigation(Layer, KeyboardNavigationMode.Contained);
            Layer.RowDefinitions.Add(new RowDefinition { Height = new GridLength(64) });
            Layer.RowDefinitions.Add(new RowDefinition());
            Layer.RowDefinitions.Add(new RowDefinition { Height = new GridLength(28) });
            var actions = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top,
                Margin = new Thickness(0, 14, 0, 0)
            };
            Back = Design.Button("Back to peek", "Back to peek", () => owner.ClosePeekMission(), "Ground");
            clear = Design.Button("Close all peeks", "Close all peeks", () => owner.CloseMissionPeeks(this), "Ground");
            clear.Margin = new Thickness(8, 0, 0, 0);
            actions.Children.Add(Back);
            actions.Children.Add(clear);
            scroll.Content = canvas;
            Grid.SetRow(scroll, 1);
            Layer.Children.Add(scroll);
            Grid.SetRowSpan(flight, 3);
            Layer.Children.Add(flight);
            Layer.Children.Add(actions);
            Layer.MouseLeftButtonDown += (_, args) =>
            {
                args.Handled = true;
                owner.ClosePeekMission();
            };
            scroll.SizeChanged += (_, _) => PlaceCards();
            scroll.ScrollChanged += (_, args) =>
            {
                if (args.ViewportWidthChange != 0 || args.ViewportHeightChange != 0) PlaceCards();
            };
            Layer.Unloaded += (_, _) =>
            {
                if (owner.peekMission == this) owner.peekMission = null;
            };
        }

        internal void Refresh()
        {
            if (Closing) return;
            var previous = groups.SelectMany(group => group.Cards).ToArray();
            var focused = Array.FindIndex(previous, card => card.Frame.IsKeyboardFocusWithin);
            var hadCloseFocus = focused >= 0 && previous[focused].Close.IsKeyboardFocused;
            var current = owner.PeekStacks;
            canvas.Children.Clear();
            groups.Clear();
            foreach (var (tab, pages) in current)
            {
                var header = GroupTitle(tab, pages.Length);
                var cards = pages.Reverse().Select(page => Card(tab, page)).ToArray();
                groups.Add(new MissionGroup(header, cards));
                canvas.Children.Add(header);
                foreach (var card in cards) canvas.Children.Add(card.Frame);
            }
            PlaceCards();
            if (focused >= 0)
            {
                var remaining = groups.SelectMany(group => group.Cards).ToArray();
                var next = remaining.FirstOrDefault(card => card.Page == previous[focused].Page)
                    ?? remaining.ElementAtOrDefault(Math.Min(focused, remaining.Length - 1));
                owner.FocusMission(this, next == null ? Back : hadCloseFocus ? next.Close : next.Pick);
            }
        }

        private Border GroupTitle(Tab tab, int count)
        {
            var content = new DockPanel();
            var mark = PeekMark(tab, owner.Prefs.SiteIcons ? owner.web.GetValueOrDefault(tab.Id)?.Favicon : null, 16);
            mark.Margin = new Thickness(0, 0, 6, 0);
            content.Children.Add(mark);
            var total = Design.Text(count == 1 ? "1 peek" : $"{count} peeks", "Muted", 11);
            DockPanel.SetDock(total, Dock.Right);
            content.Children.Add(total);
            var title = Design.Text(tab.Label, "Ink", 12);
            title.FontWeight = FontWeights.SemiBold;
            title.Margin = new Thickness(0, 0, 8, 0);
            content.Children.Add(title);
            var header = PeekSurface(content, 13);
            header.Padding = new Thickness(9, 0, 9, 0);
            AutomationProperties.SetName(header, $"{tab.Label}, {total.Text}");
            return header;
        }

        private MissionCard Card(Tab tab, TabPage page)
        {
            var front = page == owner.peek;
            var image = page.Tab.Private ? null : new Image { Source = page.PreviewImage };
            var preview = PeekSurface(PeekPicture(page, image), 8);
            var content = new Grid { Margin = new Thickness(PeekMissionLayout.CardPad - 1) };
            content.RowDefinitions.Add(new RowDefinition());
            content.RowDefinitions.Add(new RowDefinition { Height = new GridLength(PeekMissionLayout.FooterHeight + 8) });
            content.Children.Add(preview);
            var footer = new DockPanel { Margin = new Thickness(0, 8, 0, 0) };
            var mark = PeekMark(page.Tab, owner.Prefs.SiteIcons ? page.Favicon : null, 17);
            mark.Margin = new Thickness(0, 0, 7, 0);
            mark.VerticalAlignment = VerticalAlignment.Top;
            footer.Children.Add(mark);
            var labels = new StackPanel();
            labels.Children.Add(Design.Text(page.Tab.Label, "Ink", 12.5));
            var host = PeekSite(page.Tab);
            if (!page.Tab.Private && !host.Equals(page.Tab.Label, StringComparison.OrdinalIgnoreCase))
                labels.Children.Add(Design.Text(host, "Muted", 10.5));
            footer.Children.Add(labels);
            Grid.SetRow(footer, 1);
            content.Children.Add(footer);

            var pick = Design.Button(content, "Show peek " + page.Tab.Label, () =>
            {
                if (!Closing) owner.BringPeekToFront(tab, page);
            }, "Ground");
            pick.Tag = new CornerRadius(12);
            pick.Padding = new Thickness(0);
            pick.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            Design.Use(pick, Control.BorderBrushProperty, "Hairline");
            AutomationProperties.SetItemStatus(pick, front ? "In front" : "");
            var frame = new Grid { ClipToBounds = true };
            frame.Children.Add(pick);
            if (front)
            {
                var badge = PeekSurface(Design.Text("In front", "Ink", 10), 10);
                badge.HorizontalAlignment = HorizontalAlignment.Left;
                badge.VerticalAlignment = VerticalAlignment.Top;
                badge.Margin = new Thickness(14);
                badge.Padding = new Thickness(7, 2, 7, 2);
                badge.IsHitTestVisible = false;
                frame.Children.Add(badge);
            }
            var remove = PeekKnob("\uE711", "Close peek " + page.Tab.Label, () =>
            {
                if (Closing) return;
                owner.RemovePeek(page);
                owner.DrawChrome();
            }, 23);
            remove.HorizontalAlignment = HorizontalAlignment.Right;
            remove.VerticalAlignment = VerticalAlignment.Top;
            remove.Margin = new Thickness(12);
            remove.Opacity = 0;
            remove.IsHitTestVisible = false;
            frame.MouseEnter += (_, _) => SetClose();
            frame.MouseLeave += (_, _) => SetClose();
            frame.IsKeyboardFocusWithinChanged += (_, _) => SetClose();
            frame.Children.Add(remove);
            return new MissionCard(page, frame, content, pick, remove, image);

            void SetClose()
            {
                remove.IsHitTestVisible = frame.IsMouseOver || frame.IsKeyboardFocusWithin;
                remove.Opacity = remove.IsHitTestVisible ? 1 : 0;
            }
        }

        private void PlaceCards()
        {
            if (Closing) return;
            var width = scroll.ViewportWidth > 0 ? scroll.ViewportWidth : scroll.ActualWidth;
            var height = scroll.ViewportHeight > 0 ? scroll.ViewportHeight : scroll.ActualHeight;
            if (width <= 0 || height <= 0) return;
            var page = owner.peekLayer.RenderSize;
            var front = PeekFan.Frame(page, 0);
            var ratio = front.Width > 0 ? front.Height / front.Width : .68;
            var layout = PeekMissionLayout.Create(groups.Select(group => group.Cards.Length).ToArray(), new Size(width, height), ratio);
            canvas.Width = width;
            canvas.Height = layout.Height;
            var order = 0;
            for (var group = 0; group < groups.Count; group++)
            {
                var slots = layout.Groups[group];
                var visuals = groups[group];
                Place(visuals.Header, slots.Header, widthIsLimit: true);
                for (var index = 0; index < visuals.Cards.Length; index++)
                {
                    var card = visuals.Cards[index];
                    var bounds = slots.Cards[index];
                    Place(card.Frame, bounds);
                    card.Content.Width = Math.Max(0, bounds.Width - 2 * PeekMissionLayout.CardPad);
                    card.Content.Height = Math.Max(0, bounds.Height - 2 * PeekMissionLayout.CardPad);
                    if (entering && owner.AnimatePeeks)
                    {
                        var fan = owner.peekFrom is { } from && owner.peekStacks.TryGetValue(from, out var pages) &&
                            pages.Contains(card.Page);
                        var origin = new Point(0, 13);
                        if (fan && owner.peekFrom is { } active)
                        {
                            var stack = owner.peekStacks[active];
                            var depth = stack.Count - 1 - stack.IndexOf(card.Page);
                            var frame = PeekFan.Frame(page, depth);
                            var center = owner.peekLayer.TranslatePoint(new Point(frame.Left + frame.Width / 2,
                                frame.Top + frame.Height / 2), canvas);
                            origin = new Point(center.X - bounds.Left - bounds.Width / 2,
                                center.Y - bounds.Top - bounds.Height / 2);
                        }
                        Move(card.Frame, origin, new Point(), fan ? 1.08 : .86, 1, 0, 1,
                            Math.Min(order, 6) * 22, 200);
                    }
                    order++;
                }
            }
            entering = false;
        }

        private static void Place(FrameworkElement element, Rect bounds, bool widthIsLimit = false)
        {
            Canvas.SetLeft(element, bounds.Left);
            Canvas.SetTop(element, bounds.Top);
            if (widthIsLimit) element.MaxWidth = bounds.Width;
            else element.Width = bounds.Width;
            element.Height = bounds.Height;
        }

        internal void UpdatePreview(TabPage page)
        {
            var card = groups.SelectMany(group => group.Cards).FirstOrDefault(card => card.Page == page);
            if (card?.Preview is { } preview) preview.Source = page.PreviewImage;
        }

        internal void SendCardsToCloseAll()
        {
            var target = clear.TranslatePoint(new Point(clear.ActualWidth / 2, clear.ActualHeight / 2), flight);
            var visible = new Rect(scroll.TranslatePoint(new Point(), flight), scroll.RenderSize);
            var order = 0;
            foreach (var card in groups.SelectMany(group => group.Cards))
            {
                var frame = card.Frame;
                var placed = new Rect(canvas.TranslatePoint(new Point(Canvas.GetLeft(frame), Canvas.GetTop(frame)), flight),
                    frame.RenderSize);
                if (!visible.IntersectsWith(placed)) continue;
                canvas.Children.Remove(frame);
                flight.Children.Add(frame);
                Place(frame, placed);
                var to = new Point(target.X - placed.Left - placed.Width / 2, target.Y - placed.Top - placed.Height / 2);
                Move(frame, new Point(), to, 1, .05, 1, 0, Math.Min(order++, 8) * 12, 240);
            }
        }

        private static void Move(FrameworkElement frame, Point from, Point to, double fromScale, double toScale,
            double fromOpacity, double toOpacity, int delay, int duration)
        {
            var scale = new ScaleTransform(fromScale, fromScale);
            var shift = new TranslateTransform(from.X, from.Y);
            frame.RenderTransformOrigin = new Point(.5, .5);
            frame.RenderTransform = new TransformGroup { Children = { scale, shift } };
            frame.Opacity = fromOpacity;
            scale.BeginAnimation(ScaleTransform.ScaleXProperty, Motion(fromScale, toScale));
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, Motion(fromScale, toScale));
            shift.BeginAnimation(TranslateTransform.XProperty, Motion(from.X, to.X));
            shift.BeginAnimation(TranslateTransform.YProperty, Motion(from.Y, to.Y));
            frame.BeginAnimation(OpacityProperty, Motion(fromOpacity, toOpacity));

            DoubleAnimation Motion(double start, double end) => new(start, end, TimeSpan.FromMilliseconds(duration))
            {
                BeginTime = TimeSpan.FromMilliseconds(delay),
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }
            };
        }

        private sealed record MissionGroup(Border Header, MissionCard[] Cards);
        private sealed record MissionCard(TabPage Page, Grid Frame, Grid Content, Button Pick, Button Close, Image? Preview);
    }
}

internal sealed record PeekMissionLayout(PeekMissionLayout.Group[] Groups, double Height)
{
    internal const double CardPad = 8;
    internal const double FooterHeight = 32;
    internal const double MinCardWidth = 176;
    private const double HeaderHeight = 26;
    private const double HeaderGap = 10;
    private const double Gap = 16;
    private const double GroupGap = 28;
    private const double RowGap = 22;

    internal static PeekMissionLayout Create(IReadOnlyList<int> counts, Size size, double pageRatio)
    {
        if (counts.Count == 0 || size.Width <= 0 || size.Height <= 0) return new PeekMissionLayout([], 0);
        var available = Math.Max(1, size.Width - Math.Min(72, size.Width / 4));
        var ratio = Math.Clamp(pageRatio, .28, 1.75);
        var high = Math.Min(300, available);
        var low = Math.Min(MinCardWidth, high);
        var widest = Plan(high);
        var chosen = widest;
        if (widest.Height > size.Height)
        {
            chosen = Plan(low);
            for (var attempt = 0; attempt < 18 && low < high && chosen.Height <= size.Height; attempt++)
            {
                var mid = (low + high) / 2;
                var candidate = Plan(mid);
                if (candidate.Height <= size.Height)
                {
                    chosen = candidate;
                    low = mid;
                }
                else high = mid;
            }
        }

        var groups = new List<Group>(counts.Count);
        var y = Math.Max(0, (size.Height - chosen.Height) / 2);
        foreach (var row in chosen.Rows)
        {
            var rowWidth = row.Sum(stack => stack.Width) + (row.Count - 1) * GroupGap;
            var x = (size.Width - rowWidth) / 2;
            foreach (var stack in row)
            {
                var header = new Rect(x, y, stack.Width, HeaderHeight);
                var cards = Enumerable.Range(0, stack.Count).Select(index => new Rect(
                    x + index % stack.Columns * (chosen.CardWidth + Gap),
                    y + HeaderHeight + HeaderGap + index / stack.Columns * (chosen.CardHeight + Gap),
                    chosen.CardWidth, chosen.CardHeight)).ToArray();
                groups.Add(new Group(header, cards));
                x += stack.Width + GroupGap;
            }
            y += row.Max(stack => stack.Height) + RowGap;
        }
        return new PeekMissionLayout(groups.ToArray(), Math.Max(size.Height, chosen.Height));

        Layout Plan(double cardWidth)
        {
            var cardHeight = Math.Max(1, cardWidth - 2 * CardPad) * ratio + 2 * CardPad + 8 + FooterHeight;
            var maxColumns = Math.Max(1, (int)((available + Gap) / (cardWidth + Gap)));
            var rows = new List<List<Stack>>();
            var rowWidth = 0d;
            foreach (var count in counts)
            {
                if (count < 1) continue;
                var columns = Math.Min(count, maxColumns);
                var lines = (count + columns - 1) / columns;
                var width = columns * cardWidth + (columns - 1) * Gap;
                var height = HeaderHeight + HeaderGap + lines * cardHeight + (lines - 1) * Gap;
                if (rows.Count == 0 || rowWidth + GroupGap + width > available)
                {
                    rows.Add([]);
                    rowWidth = width;
                }
                else rowWidth += GroupGap + width;
                rows[^1].Add(new Stack(count, columns, width, height));
            }
            var total = rows.Sum(row => row.Max(stack => stack.Height)) + Math.Max(0, rows.Count - 1) * RowGap;
            return new Layout(cardWidth, cardHeight, rows, total);
        }
    }

    internal sealed record Group(Rect Header, Rect[] Cards);
    private sealed record Stack(int Count, int Columns, double Width, double Height);
    private sealed record Layout(double CardWidth, double CardHeight, List<List<Stack>> Rows, double Height);
}
