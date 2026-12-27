using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    internal BrowserWindow? SwitcherParent(string profile) => windows.AsEnumerable().Reverse().Where(window =>
        !window.IsClosed && !window.Transient && !window.PrivateWindow && window.CurrentProfile == profile)
        .MaxBy(window => window.SwitcherActivation);

    internal IEnumerable<BrowserWindow> SwitcherMoons(string profile) => LittleWindows().Where(window =>
        window.IsVisible && !window.PrivateWindow && !window.WebsitePopup && window.CurrentProfile == profile &&
        window.Active is { Private: false })
        .OrderByDescending(window => window.SwitcherActivation);

    internal void SwitchTo(BrowserWindow window) => ShowFront(window);
}

internal sealed partial class BrowserWindow
{
    private sealed record Card(BrowserWindow Owner, Tab Tab, IReadOnlyList<Tab> Partners)
    {
        private string Profile { get; } = Owner.CurrentProfile;
        private Workspace Space { get; } = Owner.browser.Space;
        private bool Private { get; } = Tab.Private;
        public bool Moon => Owner.LittlePreview;
        public bool Available => !Owner.closed && Owner.CurrentProfile == Profile && Owner.browser.Space == Space &&
            Tab.Private == Private && Space.Tabs.Contains(Tab) && (!Moon || Owner.Active == Tab);
        public IEnumerable<Tab> Members
        {
            get
            {
                yield return Tab;
                foreach (var tab in Partners)
                    if (tab.Private == Private && Space.Tabs.Contains(tab)) yield return tab;
            }
        }
        public string Caption => string.Join(" · ", Members.Select(tab => tab.Label));
    }

    private sealed record CardView(Border Frame, Button Pick, Button Close, Border Selection,
        TextBlock Muted, TextBlock Recording);

    private sealed record SwitcherPicture(TabPage Page, string Address, ulong Navigation, BitmapSource Image, long Time);

    private readonly List<Card> cards = [];
    private readonly Dictionary<Card, CardView> switcherViews = [];
    private readonly Dictionary<Card, double> switcherScreens = [];
    private readonly HashSet<Card> switcherRecording = [];
    private readonly Dictionary<Guid, SwitcherPicture> switcherPreviews = [];
    private readonly DispatcherTimer revealSwitcher = new() { Interval = TimeSpan.FromMilliseconds(150) };
    private readonly DispatcherTimer pictureSwitcher = new() { Interval = TimeSpan.FromMilliseconds(120) };
    private Grid? switcherSurface;
    private Border? switcherSelection;
    private TranslateTransform? switcherOffset;
    private FrameworkElement? switcherKeepHint;
    private bool switcherPicturesStarted;
    private int pickedCard = -1;
    private Point pointerStart;
    private bool pointerMoved;
    internal long SwitcherActivation { get; private set; }

    internal Tab? PickedCard => cyclingRecent ? cards.ElementAtOrDefault(pickedCard)?.Tab : null;
    internal bool SwitcherShown => cyclingRecent && switcherSurface != null;
    internal void MarkSwitcherActivation() => SwitcherActivation = System.Diagnostics.Stopwatch.GetTimestamp();

    private IEnumerable<Card> RecentCards()
    {
        if (Active is not { } active) yield break;
        BrowserWindow? regular = this;
        if (LittlePreview)
        {
            yield return new(this, active, []);
            foreach (var moon in Moons()) yield return moon;
            regular = PrivateWindow || active.Private ? null : app.SwitcherParent(CurrentProfile);
        }
        if (regular is { Active: not null } && regular.Active.Private == active.Private)
            foreach (var tab in regular.browser.SwitcherTabs(tab => regular.web.GetValueOrDefault(tab.Id)?.Core?.IsSuspended == true))
            {
                var split = regular.browser.Space.Splits.Find(pair => pair.FirstOrDefault() == tab.Id);
                var partners = split?.Skip(1).Select(id => regular.browser.Space.Tabs.Find(member =>
                    member.Id == id && member.Private == tab.Private)).OfType<Tab>().ToArray() ?? [];
                yield return new(regular, tab, partners);
            }
        if (!LittlePreview)
            foreach (var moon in Moons()) yield return moon;

        IEnumerable<Card> Moons() => PrivateWindow || active.Private ? [] : app.SwitcherMoons(CurrentProfile)
            .Where(window => window != this)
            .Take(TabSwitcher.LittleLimit - (LittlePreview ? 1 : 0))
            .Select(window => new Card(window, window.Active!, []));
    }

    // Route Ctrl+Tab before WPF performs tab navigation in a Settings editor.
    // Rebuilding a Settings row can also detach the focus owner before Ctrl-up.
    private void SettingsSwitcherMessage(ref System.Windows.Interop.MSG message, ref bool handled)
    {
        if (handled || !IsActive || closed || (message.message != 0x100 && message.message != 0x101) ||
            (Active?.Url != Address.Settings && spreadSettings == null) ||
            message.hwnd != new System.Windows.Interop.WindowInteropHelper(this).Handle) return;
        var key = KeyInterop.KeyFromVirtualKey((int)message.wParam);
        if (message.message == 0x101)
        {
            if (cyclingRecent && key is Key.LeftCtrl or Key.RightCtrl &&
                !Keyboard.Modifiers.HasFlag(Ctrl)) AcceptSwitcher();
            return;
        }
        if (key == Key.Tab)
            handled = SettingsTabKey(Keyboard.Modifiers, ((long)message.lParam & (1L << 30)) != 0);
    }

    internal bool SettingsTabKey(ModifierKeys modifiers, bool repeat)
    {
        if (!modifiers.HasFlag(Ctrl) || !IsSwitcherGesture(Key.Tab, modifiers) ||
            (spreadSettings ?? settings)?.KeepsKey(Key.Tab, modifiers) == true) return false;
        if (repeat) return true;
        if (spreadSettings != null) CloseSpacesSpread();
        return RunShortcut(Key.Tab, modifiers);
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
        pointerStart = Mouse.GetPosition(root);
        revealSwitcher.Tick += RevealCards;
        revealSwitcher.Start();
    }

    private void RevealCards(object? sender, EventArgs args) => ShowSwitcher();

    private void EndSwitcher()
    {
        if (!cyclingRecent) return;
        revealSwitcher.Stop();
        revealSwitcher.Tick -= RevealCards;
        pictureSwitcher.Stop();
        pictureSwitcher.Tick -= CaptureSwitcherCards;
        if (switcherSurface != null)
        {
            overlay.SizeChanged -= ResizeSwitcher;
            overlay.Children.Remove(switcherSurface);
        }
        switcherSurface = null;
        switcherSelection = null;
        switcherOffset = null;
        switcherKeepHint = null;
        switcherPicturesStarted = false;
        cards.Clear();
        switcherViews.Clear();
        switcherScreens.Clear();
        switcherRecording.Clear();
        pickedCard = -1;
        cyclingRecent = switchMode = false;
    }

    private void CancelSwitcher(bool restorePage = false)
    {
        var restoreDetachedFocus = Keyboard.FocusedElement is not FrameworkElement { IsVisible: true } element ||
            !element.IsDescendantOf(root);
        DismissOverlay();
        if (restorePage || restoreDetachedFocus) (peek ?? ActivePage)?.FocusPage();
    }

    internal void AcceptSwitcher()
    {
        if (!cyclingRecent) return;
        var chosen = cards.ElementAtOrDefault(pickedCard);
        var stay = chosen is { } card && card.Owner == this && card.Members.Any(tab => tab == Active);
        CancelSwitcher(restorePage: stay);
        if (chosen?.Available != true) return;
        var window = chosen.Owner;
        if (window != this) app.SwitchTo(window);
        var tab = chosen.Members.MaxBy(member => member.LastUsed) ?? chosen.Tab;
        window.Select(tab);
    }

    private void StepCard(int direction)
    {
        if (Math.Abs(direction) == TabSwitcher.Columns)
        {
            var peers = cards.Where(item => item.Moon == cards[pickedCard].Moon).ToList();
            var index = peers.IndexOf(cards[pickedCard]);
            var next = cards[pickedCard].Moon ? TabSwitcher.MoveMoon(index, peers.Count, Math.Sign(direction)) :
                TabSwitcher.Move(index, peers.Count, direction);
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
        if (key == Key.Escape) { CancelSwitcher(); return true; }
        if (key == Key.Enter) { AcceptSwitcher(); return true; }
        if (key == Key.Tab && (mods & ~Shift) == Ctrl) { StepCard(mods.HasFlag(Shift) ? -1 : 1); return true; }
        if ((mods & ~Shift) == Ctrl && key is Key.Left or Key.Right or Key.Up or Key.Down)
        {
            StepCard(key switch { Key.Left => -1, Key.Right => 1, Key.Up => -TabSwitcher.Columns, _ => TabSwitcher.Columns });
            return true;
        }
        if (Prefs.SwitcherKeys && mods == Ctrl && key is Key.W or Key.R or Key.M or Key.O)
        {
            var card = cards[pickedCard];
            if (!card.Available) { CancelSwitcher(); return true; }
            switch (key)
            {
                case Key.W: RemoveCard(card); break;
                case Key.O when card.Moon:
                    CancelSwitcher();
                    card.Owner.KeepLittlePage();
                    break;
                case Key.R:
                    foreach (var tab in card.Members)
                        if (card.Owner.Active != tab || !card.Owner.ReloadMarkdown())
                            card.Owner.web.GetValueOrDefault(tab.Id)?.Reload();
                    break;
                case Key.M:
                    foreach (var tab in card.Members) card.Owner.ToggleMute(tab);
                    if (switcherViews.TryGetValue(card, out var view))
                        view.Muted.Visibility = card.Members.Any(tab => tab.Muted) ? Visibility.Visible : Visibility.Collapsed;
                    break;
            }
            return true;
        }
        CancelSwitcher();
        return false;
    }

    private void RemoveCard(Card card)
    {
        var index = cards.IndexOf(card);
        if (index < 0 || !card.Available) return;
        var home = cards[0];
        var selected = cards[pickedCard];
        var ring = cards.ToArray();
        if (card.Moon)
        {
            if (card.Owner == this) CancelSwitcher();
            card.Owner.CloseRequested();
        }
        else
        {
            var members = card.Members.OrderBy(tab => tab == card.Owner.Active).ToArray();
            if (members.Length == 1) CloseMember(members[0]);
            else card.Owner.browser.CloseTogether(() =>
            {
                foreach (var tab in members) CloseMember(tab);
            }, TabCloseAction.Selected);

            void CloseMember(Tab tab)
            {
                if (card.Owner.browser.Space.Tabs.Contains(tab) && !card.Owner.PutAway(tab))
                    card.Owner.CloseTab(tab, single: true);
            }
        }
        if (closed) return;
        if (card == home && (!card.Available || card.Tab.PutDown))
        {
            CancelSwitcher(restorePage: true);
            return;
        }

        // A background pin or grouped tab put down keeps its card for this gesture.
        var remaining = ring.Where(item => item.Available).ToArray();
        if (remaining.Length < 2) { CancelSwitcher(restorePage: true); return; }
        var next = remaining.Contains(selected) ? selected :
            ring.Skip(index + 1).Concat(ring.Take(index)).First(remaining.Contains);
        var running = cyclingRecent;
        cards.Clear();
        cards.AddRange(remaining);
        pickedCard = cards.IndexOf(next);
        cyclingRecent = switchMode = true;
        if (!running)
        {
            pointerStart = Mouse.GetPosition(root);
            pointerMoved = false;
        }
        ShowSwitcher();
    }

    private void HighlightCard(bool animate = true)
    {
        var chosen = cards[pickedCard];
        foreach (var (card, view) in switcherViews)
        {
            var selected = card == chosen;
            var opacity = selected ? 1d : 0d;
            if (card.Moon && (double)view.Selection.GetAnimationBaseValue(OpacityProperty) != opacity)
            {
                var from = view.Selection.Opacity;
                view.Selection.BeginAnimation(OpacityProperty, null);
                view.Selection.Opacity = opacity;
                if (animate && !Prefs.InstantMotion && SystemParameters.ClientAreaAnimation)
                    view.Selection.BeginAnimation(OpacityProperty, new DoubleAnimation(from, view.Selection.Opacity,
                        TimeSpan.FromMilliseconds(140)) { FillBehavior = FillBehavior.Stop });
            }
            view.Close.Visibility = selected ? Visibility.Visible : Visibility.Collapsed;
            AutomationProperties.SetItemStatus(view.Pick, selected ? "Selected" : "");
        }
        if (switcherSelection != null && switcherOffset != null)
        {
            var gridSelection = !chosen.Moon && switcherViews.ContainsKey(chosen);
            var slide = animate && switcherSelection.Visibility == Visibility.Visible;
            switcherSelection.Visibility = gridSelection ? Visibility.Visible : Visibility.Collapsed;
            if (gridSelection)
            {
                var frame = switcherViews[chosen].Frame;
                Design.Slide(switcherOffset, TranslateTransform.XProperty,
                    Grid.GetColumn(frame) * (frame.Width + 8), glide: true, animate: slide);
                Design.Slide(switcherOffset, TranslateTransform.YProperty,
                    Grid.GetRow(frame) * (frame.Height + 8), glide: true, animate: slide);
            }
        }
        if (switcherKeepHint != null) switcherKeepHint.Visibility = chosen.Moon ? Visibility.Visible : Visibility.Hidden;
        if (!switcherPicturesStarted)
        {
            pictureSwitcher.Stop();
            pictureSwitcher.Start();
        }
    }

    private void ShowSwitcher()
    {
        revealSwitcher.Stop();
        if (!cyclingRecent || cards.Count == 0) return;
        if (switcherSurface == null)
        {
            var surface = new Grid { Background = new SolidColorBrush(Color.FromArgb(31, 0, 0, 0)), ClipToBounds = true };
            AutomationProperties.SetName(surface, "Tab switcher");
            AutomationProperties.SetAutomationId(surface, "TabSwitcher");
            surface.PreviewMouseMove += (_, args) =>
            {
                var point = args.GetPosition(root);
                if (!pointerMoved && Math.Abs(point.X - pointerStart.X) + Math.Abs(point.Y - pointerStart.Y) <= 2) return;
                pointerMoved = true;
                var hit = cards.FindIndex(card => switcherViews.TryGetValue(card, out var view) &&
                    new Rect(view.Frame.TranslatePoint(default, root), view.Frame.RenderSize).Contains(point));
                if (hit < 0 || hit == pickedCard) return;
                pickedCard = hit;
                HighlightCard();
            };
            surface.MouseLeftButtonDown += (_, args) =>
            {
                if (args.OriginalSource != surface) return;
                args.Handled = true;
                CancelSwitcher(restorePage: true);
            };
            switcherSurface = surface;
            overlay.Background = Brushes.Transparent;
            overlay.Children.Add(surface);
            overlay.Visibility = Visibility.Visible;
            overlay.SizeChanged += ResizeSwitcher;
            pictureSwitcher.Tick += CaptureSwitcherCards;
        }
        BuildSwitcher();
    }

    private void ResizeSwitcher(object? sender, SizeChangedEventArgs args) => BuildSwitcher();

    private void BuildSwitcher()
    {
        if (switcherSurface == null || !cyclingRecent) return;
        var planet = cards.Where(card => !card.Moon).ToArray();
        var moons = cards.Where(card => card.Moon).ToArray();
        var columns = Math.Min(TabSwitcher.Columns, planet.Length);
        var rows = (planet.Length + TabSwitcher.Columns - 1) / TabSwitcher.Columns;
        var moonColumns = TabSwitcher.MoonColumns(moons.Length);
        var perColumn = TabSwitcher.MoonsPerColumn(moons.Length);
        var hostWidth = root.ActualWidth > 0 ? root.ActualWidth : ActualWidth;
        var hostHeight = root.ActualHeight > 0 ? root.ActualHeight : ActualHeight;
        var twoPanels = planet.Length > 0 && moons.Length > 0;
        var moonRoom = moonColumns == 0 ? 0 : 16 + (moonColumns - 1) * 6 + (twoPanels ? 14 : 0);
        var width = Math.Min(176, (hostWidth - 64 - Math.Max(0, columns - 1) * 8 - moonRoom) /
            Math.Max(1, columns + TabSwitcher.MoonScale * moonColumns));
        // Wide, short windows can run out of height before they run out of width.
        if (rows != 0)
            width = Math.Min(width, ((hostHeight - 40 - (rows - 1) * 8 - (Prefs.SwitcherKeys ? 52 : 0)) / rows - 39) / .62 + 16);
        if (perColumn != 0)
            width = Math.Min(width, ((hostHeight - 32 - (perColumn - 1) * 6) / perColumn - 32) / (.62 * TabSwitcher.MoonScale));
        width = Math.Max(40, width);
        var previewHeight = (width - 16) * .62;
        var cardHeight = previewHeight + 39;
        var moonWidth = width * TabSwitcher.MoonScale;
        var panels = new StackPanel
        {
            Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        };
        switcherViews.Clear();
        switcherSelection = null;
        switcherOffset = null;
        switcherKeepHint = null;
        if (planet.Length > 0)
        {
            var content = new StackPanel();
            var grid = new Grid { HorizontalAlignment = HorizontalAlignment.Left, ClipToBounds = true };
            for (var n = 0; n < columns; n++)
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(width + (n + 1 < columns ? 8 : 0)) });
            for (var n = 0; n < rows; n++)
                grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(cardHeight + (n + 1 < rows ? 8 : 0)) });
            switcherOffset = new TranslateTransform();
            switcherSelection = new Border
            {
                Width = width, Height = cardHeight, CornerRadius = new CornerRadius(8),
                RenderTransform = switcherOffset, IsHitTestVisible = false,
                HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top
            };
            AutomationProperties.SetAutomationId(switcherSelection, "TabSwitcherSelection");
            StyleSwitcherSelection(switcherSelection);
            Grid.SetColumnSpan(switcherSelection, columns);
            Grid.SetRowSpan(switcherSelection, rows);
            grid.Children.Add(switcherSelection);
            for (var n = 0; n < planet.Length; n++)
            {
                var card = BuildSwitcherCard(planet[n], width, previewHeight, cardHeight);
                Grid.SetColumn(card, n % TabSwitcher.Columns);
                Grid.SetRow(card, n / TabSwitcher.Columns);
                grid.Children.Add(card);
            }
            content.Children.Add(grid);
            if (Prefs.SwitcherKeys)
            {
                var moonsWidth = moonWidth * moonColumns + moonRoom;
                content.Children.Add(SwitcherLegend(Math.Max(72, hostWidth - moonsWidth - 64), moons.Length > 0));
            }
            panels.Children.Add(SwitcherPanel(content, 12, 12, "TabSwitcherGrid"));
        }
        if (moons.Length > 0)
        {
            var columnsPanel = new StackPanel { Orientation = Orientation.Horizontal };
            for (var column = 0; column < moonColumns; column++)
            {
                var stack = new StackPanel { Width = moonWidth, VerticalAlignment = VerticalAlignment.Center };
                if (column > 0) stack.Margin = new Thickness(6, 0, 0, 0);
                foreach (var moon in moons.Skip(column * perColumn).Take(perColumn))
                {
                    var size = Math.Max(24, moonWidth * TabSwitcher.MoonSize(switcherScreens.GetValueOrDefault(moon)));
                    var card = BuildSwitcherCard(moon, size, Math.Max(6, (size - 12) * .62), double.NaN);
                    card.HorizontalAlignment = HorizontalAlignment.Center;
                    if (stack.Children.Count != 0) card.Margin = new Thickness(0, 6, 0, 0);
                    stack.Children.Add(card);
                }
                columnsPanel.Children.Add(stack);
            }
            var content = new StackPanel();
            content.Children.Add(columnsPanel);
            if (planet.Length == 0 && Prefs.SwitcherKeys) content.Children.Add(SwitcherLegend(hostWidth - 64, true));
            var panel = SwitcherPanel(content, 8, 10, "TabSwitcherMoons");
            if (twoPanels) panel.Margin = new Thickness(14, 0, 0, 0);
            panels.Children.Add(panel);
        }
        switcherSurface.Children.Clear();
        switcherSurface.Children.Add(panels);
        HighlightCard(animate: false);
    }

    private static Border SwitcherPanel(FrameworkElement content, double padding, double radius, string id)
    {
        var panel = new Border { Child = content, Padding = new Thickness(padding - 1), CornerRadius = new CornerRadius(radius),
            BorderThickness = new Thickness(1), VerticalAlignment = VerticalAlignment.Center };
        Design.Use(panel, Border.BackgroundProperty, "Ground");
        Design.Use(panel, Border.BorderBrushProperty, "Hairline");
        AutomationProperties.SetAutomationId(panel, id);
        return panel;
    }

    private static void StyleSwitcherSelection(Border selection)
    {
        if (SystemParameters.HighContrast)
        {
            selection.BorderThickness = new Thickness(1);
            Design.Use(selection, Border.BorderBrushProperty, "Ink");
        }
        else Design.Use(selection, Border.BackgroundProperty, "Faint");
    }

    private FrameworkElement SwitcherLegend(double width, bool hasMoons)
    {
        var legend = new WrapPanel { Margin = new Thickness(0, 10, 0, 0), MaxWidth = width, HorizontalAlignment = HorizontalAlignment.Left };
        AutomationProperties.SetAutomationId(legend, "TabSwitcherKeys");
        Hint("W", "Close");
        Hint("R", "Reload");
        Hint("M", "Mute");
        if (hasMoons) switcherKeepHint = Hint("O", "Open in Search");
        return legend;

        FrameworkElement Hint(string key, string action)
        {
            var hint = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 14, 0) };
            var shortcut = Design.Text("Ctrl+" + key, "Ink", 10.5);
            shortcut.FontWeight = FontWeights.Medium;
            shortcut.Margin = new Thickness(0, 0, 4, 0);
            hint.Children.Add(shortcut);
            hint.Children.Add(Design.Text(action, "Muted", 10.5));
            legend.Children.Add(hint);
            return hint;
        }
    }

    private Border BuildSwitcherCard(Card card, double width, double previewHeight, double height)
    {
        var moon = card.Moon;
        var inset = moon ? 6 : 8;
        var visual = new Grid { Height = previewHeight };
        var panes = new Grid();
        if (moon)
        {
            visual.RowDefinitions.Add(new RowDefinition { Height = new GridLength(5) });
            visual.RowDefinitions.Add(new RowDefinition());
            var titlebar = new Border();
            Design.Use(titlebar, Border.BackgroundProperty, "Hairline");
            visual.Children.Add(titlebar);
            Grid.SetRow(panes, 1);
        }
        var members = card.Members.ToArray();
        for (var i = 0; i < members.Length; i++)
        {
            if (i > 0) panes.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(2) });
            panes.ColumnDefinitions.Add(new ColumnDefinition());
            var tab = members[i];
            var cell = new Border { ClipToBounds = true };
            AutomationProperties.SetAutomationId(cell, "TabSwitcherPicture");
            Design.Use(cell, Border.BackgroundProperty, "Hover");
            cell.Child = card.Owner.SwitcherPreview(tab) is { } image
                ? new Image { Source = image, Stretch = Stretch.UniformToFill }
                : card.Owner.SwitcherMark(tab, moon ? 18 : 26);
            Grid.SetColumn(cell, i * 2);
            panes.Children.Add(cell);
        }
        visual.Children.Add(panes);
        var corner = moon ? 4 : 5;
        visual.SizeChanged += (_, args) =>
            visual.Clip = new RectangleGeometry(new Rect(default, args.NewSize), corner, corner);
        if (moon)
        {
            var outline = new Border { BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(corner), IsHitTestVisible = false };
            Design.Use(outline, Border.BorderBrushProperty, "Hairline");
            Grid.SetRowSpan(outline, 2);
            visual.Children.Add(outline);
        }

        var caption = new Grid { Margin = new Thickness(0, moon ? 5 : 7, 0, 0) };
        caption.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        caption.ColumnDefinitions.Add(new ColumnDefinition());
        caption.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        caption.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        if (!moon && Prefs.SiteIcons && card.Tab.Url != Address.Blank)
        {
            var mark = card.Owner.SwitcherMark(card.Tab, 13);
            mark.Margin = new Thickness(0, 0, 6, 0);
            caption.Children.Add(mark);
        }
        var label = Design.Text(card.Caption, "Ink", moon ? 10.5 : 11.5);
        Grid.SetColumn(label, 1);
        caption.Children.Add(label);
        var muted = Design.Icon("\uE74F", "Muted", 9.5);
        muted.Margin = new Thickness(moon ? 4 : 6, 0, 0, 0);
        AutomationProperties.SetName(muted, "Muted");
        Grid.SetColumn(muted, 2);
        caption.Children.Add(muted);
        var recording = Design.Text("◉", "Ink", 10);
        if (!SystemParameters.HighContrast) recording.Foreground = Brushes.Red;
        recording.Margin = muted.Margin;
        recording.ToolTip = "Using the camera, microphone or screen";
        AutomationProperties.SetName(recording, "On a call or recording");
        Grid.SetColumn(recording, 3);
        caption.Children.Add(recording);
        var body = new StackPanel { Margin = new Thickness(inset), VerticalAlignment = VerticalAlignment.Top, ClipToBounds = true };
        body.Children.Add(visual);
        body.Children.Add(caption);

        var pick = new Button
        {
            Content = body, Template = SwitcherCardTemplate, Background = Brushes.Transparent,
            Focusable = false, IsTabStop = false
        };
        AutomationProperties.SetName(pick, (moon ? "Switch to the small window " : "Switch to ") + card.Caption);
        pick.Click += (_, _) =>
        {
            var index = cards.IndexOf(card);
            if (index < 0) return;
            pickedCard = index;
            AcceptSwitcher();
        };
        var closeSize = moon ? 14 : 16;
        var close = Design.Button(Design.Icon("\uE711", "Ink", closeSize / 2.0), "Close " + card.Tab.Label,
            () => RemoveCard(card), "Ground");
        Design.Use(close, Control.BorderBrushProperty, "Hairline");
        close.Focusable = close.IsTabStop = false;
        close.Padding = new Thickness(0);
        close.Tag = new CornerRadius(closeSize / 2.0);
        close.MinHeight = close.Width = close.Height = closeSize;
        close.Margin = new Thickness(inset + 3, inset + 3, 0, 0);
        close.HorizontalAlignment = HorizontalAlignment.Left;
        close.VerticalAlignment = VerticalAlignment.Top;
        AutomationProperties.SetAutomationId(close, "TabSwitcherClose");

        var group = new Grid();
        var selection = new Border { CornerRadius = new CornerRadius(6), IsHitTestVisible = false, Opacity = 0 };
        if (moon)
        {
            StyleSwitcherSelection(selection);
            group.Children.Add(selection);
        }
        group.Children.Add(pick);
        group.Children.Add(close);
        var frame = new Border
        {
            Child = group, Width = width, Height = height, HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Top, ClipToBounds = true
        };
        AutomationProperties.SetAutomationId(frame, moon ? "TabSwitcherMoonCard" : "TabSwitcherCard");
        muted.Visibility = members.Any(tab => tab.Muted) ? Visibility.Visible : Visibility.Collapsed;
        recording.Visibility = switcherRecording.Contains(card) ? Visibility.Visible : Visibility.Collapsed;
        switcherViews[card] = new(frame, pick, close, selection, muted, recording);
        return frame;
    }

    private static readonly ControlTemplate SwitcherCardTemplate = CreateSwitcherCardTemplate();

    private static ControlTemplate CreateSwitcherCardTemplate()
    {
        var hit = new FrameworkElementFactory(typeof(Border));
        hit.SetValue(Border.BackgroundProperty, Brushes.Transparent);
        hit.AppendChild(new FrameworkElementFactory(typeof(ContentPresenter)));
        return new ControlTemplate(typeof(Button)) { VisualTree = hit };
    }

    private FrameworkElement SwitcherMark(Tab tab, double size)
    {
        if (tab.Private) return Design.Icon("\uE72E", "Muted", size * .65);
        if (Prefs.SiteIcons && web.GetValueOrDefault(tab.Id)?.Favicon is { } icon)
            return new Image { Source = icon, Width = size, Height = size };
        var rune = tab.Label.EnumerateRunes().FirstOrDefault().ToString();
        var mark = Design.Text(string.IsNullOrWhiteSpace(rune) || rune == "\0" ? "+" : rune.ToUpperInvariant(), "Muted", size * .7);
        mark.HorizontalAlignment = HorizontalAlignment.Center;
        return mark;
    }

    internal void RememberSwitcherDeparture(Guid id)
    {
        if (web.GetValueOrDefault(id) is not { } page || !browser.Space.Tabs.Contains(page.Tab)) return;
        if (page.SwitcherCapture() is not { } image) return;
        switcherPreviews[id] = new(page, page.Tab.Url, page.SleepDocument, image, System.Diagnostics.Stopwatch.GetTimestamp());
        if (switcherPreviews.Count > TabSwitcher.Limit)
            switcherPreviews.Remove(switcherPreviews.MinBy(item => item.Value.Time).Key);
    }

    internal void ForgetSwitcherPreview(Guid id) => switcherPreviews.Remove(id);

    private BitmapSource? SwitcherPreview(Tab tab)
    {
        if (tab.Private || PrivateWindow || tab.PutDown || web.GetValueOrDefault(tab.Id) is not { } page) return null;
        return switcherPreviews.TryGetValue(tab.Id, out var picture) && picture.Page == page &&
            picture.Address == tab.Url && picture.Navigation == page.SleepDocument ? picture.Image : page.PreviewImage;
    }

    private async void CaptureSwitcherCards(object? sender, EventArgs args)
    {
        pictureSwitcher.Stop();
        if (switcherSurface is not { } surface || switcherPicturesStarted) return;
        switcherPicturesStarted = true;
        var selected = cards[pickedCard];
        var order = cards.OrderByDescending(card => card == selected).ToArray();
        foreach (var card in order.Where(card => card.Available))
            foreach (var tab in card.Members)
                if (card.Owner.browser.Space.Panes.Contains(tab.Id) && (card.Owner == this || card.Owner.SwitcherPreview(tab) == null))
                    card.Owner.RememberSwitcherDeparture(tab.Id);
        BuildSwitcher();

        async Task Read(Card card)
        {
            if (switcherSurface != surface || !card.Available) return;
            var members = card.Members.Select(tab => card.Owner.web.GetValueOrDefault(tab.Id)).OfType<TabPage>().ToArray();
            var states = await Task.WhenAll(members.Select(page => page.ReadSwitcherState(card.Moon)));
            if (switcherSurface != surface || !card.Available || !switcherViews.TryGetValue(card, out var view)) return;
            if (states.Any(state => state.Recording))
            {
                switcherRecording.Add(card);
                view.Recording.Visibility = Visibility.Visible;
            }
            if (card.Moon && states.FirstOrDefault().Screens is double screens)
            {
                switcherScreens[card] = screens;
                BuildSwitcher();
            }
        }
        var reading = new List<Task>();
        foreach (var card in order)
        {
            if (switcherSurface != surface) break;
            reading.Add(Read(card));
            await Task.Delay(40);
        }
        await Task.WhenAll(reading);
    }
}

internal sealed partial class TabPage
{
    internal BitmapSource? SwitcherCapture() => owner.PrivateWindow ? null : CaptureVisiblePreview(180);

    internal async Task<(bool Recording, double? Screens)> ReadSwitcherState(bool moon)
    {
        if (disposed || Core is not { IsSuspended: false } core || Loading) return default;
        var navigation = SleepDocument;
        var call = $"globalThis.{sleepProbe}?.()[1] === 'on a call or recording the screen'";
        var screens = moon ? "document.scrollingElement?.scrollHeight / Math.max(1, innerHeight)" : "null";
        try
        {
            PruneMediaFrames();
            var result = await Task.WhenAll(mediaFrames.Values.Select(frame => frame.Run(call))
                .Prepend(core.ExecuteScriptAsync($"[{call}, {screens}]"))).WaitAsync(TimeSpan.FromSeconds(2));
            if (disposed || navigation != SleepDocument) return default;
            using var json = JsonDocument.Parse(result[0]);
            var fields = json.RootElement;
            if (fields.ValueKind != JsonValueKind.Array || fields.GetArrayLength() != 2) return default;
            var recording = fields[0].ValueKind == JsonValueKind.True || result.Skip(1).Contains("true");
            double? ratio = fields[1].ValueKind == JsonValueKind.Number && fields[1].TryGetDouble(out var value) &&
                value > 0 && double.IsFinite(value) ? value : null;
            return (recording, ratio);
        }
        catch (Exception error) when (error is JsonException or TimeoutException or InvalidOperationException or
            ArgumentException or COMException or NotSupportedException) { return default; }
    }
}
