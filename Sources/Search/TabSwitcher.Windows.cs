using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    internal BrowserWindow? SwitcherParent(string profile) => windows.LastOrDefault(window =>
        !window.IsClosed && !window.Transient && !window.PrivateWindow && window.CurrentProfile == profile);
    internal void SwitchTo(BrowserWindow window) => ShowFront(window);
}

internal sealed partial class BrowserWindow
{
    private sealed record Card(BrowserWindow Owner, Tab Tab)
    {
        public bool Available => !Owner.closed && Owner.browser.Space.Tabs.Contains(Tab);
    }

    private readonly List<Card> cards = [];
    private readonly List<(Border Border, Button Close)> cardViews = [];
    private readonly DispatcherTimer revealSwitcher = new() { Interval = TimeSpan.FromMilliseconds(150) };
    private int pickedCard;
    private Point pointerStart;
    private bool pointerMoved;
    internal Tab? PickedCard => cyclingRecent && pickedCard >= 0 && pickedCard < cards.Count ? cards[pickedCard].Tab : null;
    internal bool SwitcherShown => cyclingRecent && cardViews.Count > 0;

    private IEnumerable<Card> RecentCards()
    {
        if (Active == null) yield break;
        var regular = LittlePreview ? app.SwitcherParent(CurrentProfile) : this;
        if (LittlePreview) yield return new(this, Active);
        if (!PrivateWindow && !Active.Private && LittlePreview)
            foreach (var (owner, tab) in SmallCards()) yield return new(owner, tab);
        if (regular is { Active: not null } && regular.Active.Private == Active.Private)
            foreach (var tab in regular.browser.SwitcherTabs(tab => regular.web.GetValueOrDefault(tab.Id)?.Core?.IsSuspended == true))
                yield return new(regular, tab);
        if (!PrivateWindow && !Active.Private && !LittlePreview)
            foreach (var (owner, tab) in SmallCards()) yield return new(owner, tab);

        IEnumerable<(BrowserWindow Window, Tab Tab)> SmallCards() =>
            app.VisibleTabs(CurrentProfile, includeSmall: true).Where(it => it.Window.LittlePreview && it.Window != this)
                .Take(TabSwitcher.LittleLimit - (LittlePreview ? 1 : 0));
    }

    private void CycleRecent(int direction)
    {
        if (cyclingRecent) { StepCard(direction); return; }
        DismissOverlay();
        ClearHints();
        cards.AddRange(RecentCards());
        if (cards.Count < 2) { cards.Clear(); return; }
        cyclingRecent = switchMode = true;
        pickedCard = direction < 0 ? cards.Count - 1 : 1;
        pointerMoved = false;
        pointerStart = Mouse.GetPosition(this);
        revealSwitcher.Tick += RevealCards;
        revealSwitcher.Start();
    }

    private void RevealCards(object? sender, EventArgs args) => ShowSwitcher();

    private void EndSwitcher()
    {
        if (!cyclingRecent) return;
        revealSwitcher.Stop();
        revealSwitcher.Tick -= RevealCards;
        cards.Clear();
        cardViews.Clear();
        pickedCard = -1;
        cyclingRecent = switchMode = false;
    }

    internal void AcceptSwitcher()
    {
        if (!cyclingRecent) return;
        var chosen = cards.ElementAtOrDefault(pickedCard);
        DismissOverlay();
        if (chosen?.Available != true) return;
        var window = chosen.Owner;
        if (window != this) app.SwitchTo(window);
        var split = window.browser.Space.Splits.Find(group => group.FirstOrDefault() == chosen.Tab.Id);
        var tab = split == null ? chosen.Tab :
            window.browser.Space.Tabs.Where(candidate => split.Contains(candidate.Id)).MaxBy(candidate => candidate.LastUsed);
        window.Select(tab ?? chosen.Tab);
    }

    private void StepCard(int direction)
    {
        if (Math.Abs(direction) == TabSwitcher.Columns)
        {
            var inSmallWindow = cards[pickedCard].Owner.LittlePreview;
            var step = inSmallWindow ? Math.Sign(direction) : direction;
            var peers = cards.Where(item => item.Owner.LittlePreview == inSmallWindow).ToList();
            var index = peers.IndexOf(cards[pickedCard]);
            var next = inSmallWindow ? Math.Clamp(index + step, 0, peers.Count - 1) : TabSwitcher.Move(index, peers.Count, step);
            pickedCard = cards.IndexOf(peers[next]);
        }
        else pickedCard = TabSwitcher.Move(pickedCard, cards.Count, direction);
        if (!SwitcherShown) ShowSwitcher();
        else HighlightCard();
    }

    private bool SwitcherKey(Key key, ModifierKeys mods)
    {
        if (!cyclingRecent) return false;
        if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftShift or Key.RightShift) return false;
        if (key == Key.Escape) { DismissOverlay(); return true; }
        if (key == Key.Enter) { AcceptSwitcher(); return true; }
        if (key == Key.Tab && mods.HasFlag(Ctrl)) { StepCard(mods.HasFlag(Shift) ? -1 : 1); return true; }
        if (key is Key.Left or Key.Right or Key.Up or Key.Down)
        {
            StepCard(key switch { Key.Left => -1, Key.Right => 1, Key.Up => -TabSwitcher.Columns, _ => TabSwitcher.Columns });
            return true;
        }
        if (mods == Ctrl && key is Key.W or Key.R or Key.M or Key.O)
        {
            var card = cards[pickedCard];
            if (!card.Available) { DismissOverlay(); return true; }
            if (key == Key.W || key == Key.O && card.Owner.LittlePreview) RemoveCard(card, key == Key.O);
            else if (key == Key.R)
            {
                if (card.Owner.Active == card.Tab) card.Owner.ExecuteCommand("reload");
                else if (card.Owner.web.TryGetValue(card.Tab.Id, out var page)) page.Reload();
            }
            else if (key == Key.M) { card.Owner.ToggleMute(card.Tab); ShowSwitcher(); }
            return true;
        }
        DismissOverlay();
        return false;
    }

    private void RemoveCard(Card card, bool keep = false)
    {
        var index = cards.IndexOf(card);
        if (index < 0) return;
        var remaining = cards.Where(item => item != card).ToArray();
        DismissOverlay();
        if (card.Available)
        {
            if (keep) card.Owner.KeepLittlePage();
            else if (card.Owner.LittlePreview) card.Owner.CloseRequested();
            else if (!card.Owner.PutAway(card.Tab)) card.Owner.CloseTab(card.Tab, single: true);
        }
        if (closed || index == 0 || card.Available && !card.Tab.PutDown) return;
        cards.AddRange(remaining.Where(item => item.Available));
        if (cards.Count < 2) { cards.Clear(); return; }
        cyclingRecent = switchMode = true;
        pickedCard = index % cards.Count;
        ShowSwitcher();
    }

    private void HighlightCard()
    {
        for (var n = 0; n < cardViews.Count; n++)
        {
            var (border, close) = cardViews[n];
            if (pickedCard == n) Design.Use(border, Border.BorderBrushProperty, "Ink");
            else border.BorderBrush = Brushes.Transparent;
            close.Visibility = pickedCard == n ? Visibility.Visible : Visibility.Hidden;
        }
    }

    private void ShowSwitcher()
    {
        revealSwitcher.Stop();
        if (!cyclingRecent || cards.Count == 0) return;
        var small = cards.Count(card => card.Owner.LittlePreview);
        var columns = Math.Min(TabSwitcher.Columns, cards.Count - small);
        var available = Math.Max(240, ActualWidth - 64);
        var side = small == 0 ? 0 : Math.Min(156, available * .25);
        var width = Math.Min(192, (available - side) / Math.Max(1, columns));
        var grid = new UniformGrid { Columns = Math.Max(columns, 1), VerticalAlignment = VerticalAlignment.Center };
        var littleList = new StackPanel { Width = side, VerticalAlignment = VerticalAlignment.Center };
        var layout = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(4) };
        AutomationProperties.SetName(layout, "Tab switcher");
        layout.Children.Add(grid);
        layout.Children.Add(littleList);
        cardViews.Clear();
        for (var i = 0; i < cards.Count; i++)
        {
            var index = i;
            var item = cards[index];
            var tab = item.Tab;
            var compact = item.Owner.LittlePreview;
            var content = new StackPanel();
            if (!compact)
            {
                var preview = new Grid { Height = Math.Min(width * .62, Math.Max(32, (ActualHeight - 230) / 2)) };
                var panes = item.Owner.browser.Space.Splits.Find(split => split.FirstOrDefault() == tab.Id) ?? [tab.Id];
                foreach (var id in panes)
                {
                    var column = preview.ColumnDefinitions.Count;
                    preview.ColumnDefinitions.Add(new ColumnDefinition());
                    var page = item.Owner.web.GetValueOrDefault(id);
                    if (page != null && item.Owner.browser.Space.Panes.Contains(id)) page.RememberPreview(overview: true);
                    FrameworkElement visual = page?.PreviewImage is { } image
                        ? new Image { Source = image, Stretch = Stretch.UniformToFill, VerticalAlignment = VerticalAlignment.Top }
                        : Design.Icon(tab.Private ? "\uE72E" : "\uE774", "Muted", 18);
                    var cell = new Border { Child = visual, ClipToBounds = true };
                    Design.Use(cell, Border.BackgroundProperty, "Ground");
                    Grid.SetColumn(cell, column);
                    preview.Children.Add(cell);
                }
                content.Children.Add(preview);
            }
            var label = Design.Text((tab.Muted ? "Muted · " : "") + tab.Label, "Ink", 11.5);
            label.TextTrimming = TextTrimming.CharacterEllipsis;
            label.Margin = new Thickness(3, 5, compact ? 21 : 3, 3);
            content.Children.Add(label);
            var pick = Design.Button(content, "Switch to " + tab.Label, () => { pickedCard = index; AcceptSwitcher(); }, "Tile");
            pick.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            pick.Padding = new Thickness(3);
            var group = new Grid();
            group.Children.Add(pick);
            var close = Design.Button(Design.Icon("\uE711", "Muted", 10), "Close " + tab.Label, () => RemoveCard(item), "Ground");
            close.HorizontalAlignment = HorizontalAlignment.Right;
            close.VerticalAlignment = VerticalAlignment.Top;
            group.Children.Add(close);
            var frame = new Border { Child = group, Margin = new Thickness(2), BorderThickness = new Thickness(2),
                CornerRadius = new CornerRadius(8), Width = Math.Max(25, (compact ? side : width) - 4) };
            frame.MouseMove += (_, _) =>
            {
                if (!pointerMoved && (Mouse.GetPosition(this) - pointerStart).Length < 2) return;
                pointerMoved = true;
                if (pickedCard != index) { pickedCard = index; HighlightCard(); }
            };
            cardViews.Add((frame, close));
            (compact ? (Panel)littleList : grid).Children.Add(frame);
        }
        HighlightCard();
        ShowCard(layout, width: width * columns + side + 30, dim: true);
        if (overlay.Children.OfType<Border>().FirstOrDefault() is { } panel)
        {
            panel.Margin = new Thickness(0);
            panel.VerticalAlignment = VerticalAlignment.Center;
        }
    }
}
