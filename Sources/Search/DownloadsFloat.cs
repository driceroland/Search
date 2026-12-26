using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private FloatingDownloads? downloadsPopup;
    private FloatingDownloads? leavingDownloads;
    private DownloadsPanel? downloadsTabPanel;
    private Button? downloadDoor;
    private DownloadDial? downloadDial;
    private readonly DispatcherTimer downloadPulse = new() { Interval = TimeSpan.FromMilliseconds(250) };

    internal string CurrentProfile => App.ProfileName(browser.Space.Profile);
    internal bool HasFloatingDownloads => downloadsPopup != null;

    internal Guid SpaceFor(Tab tab) =>
        browser.Session.Spaces.FirstOrDefault(space => space.Tabs.Contains(tab))?.Id ?? browser.Space.Id;

    internal void ShowDownloads() => ShowDownloads(toggle: false);

    private void ShowDownloads(bool toggle)
    {
        if (TakeBySpacesSpread(SpreadPlace.Downloads)) return;
        if (HasFloatingDownloads)
        {
            if (toggle) CloseDownloadsPopup();
            return;
        }
        DismissOverlay();
        if (Prefs.DownloadsOpening == DownloadsOpening.Tab)
        {
            if (toggle && Active is { Url: Address.Downloads } active) CloseTab(active, single: true);
            else OpenDownloadsTab();
            return;
        }
        if (Prefs.DownloadsOpening == DownloadsOpening.SidePanel)
        {
            ShowDownloadsSidePanel(toggle);
            return;
        }

        OpenDownloadsPopup();
    }

    private void ShowDownloadsSidePanel(bool toggle)
    {
        if (libraryPanel == LibraryPage.Downloads)
        {
            if (toggle) CloseDownloadSidePanel();
            return;
        }
        CloseDownloadsPopup();
        ClosePeek();
        libraryPanel = LibraryPage.Downloads;
        CloseWebPanel();
        CloseExtensionPanel();
        accessory.Children.Clear();
        var card = DownloadsCard(new DownloadsPanel(app, this, CurrentProfile, CloseDownloadSidePanel));
        card.Margin = new Thickness(0, Design.CardGap, Design.CardGap, Design.CardGap);
        accessory.Children.Add(card);
        SizeDownloadsSidePanel();
    }

    private Tab OpenDownloadsTab()
    {
        if (PrivateWindow || WebsitePopup) return app.RegularWindow(CurrentProfile).OpenDownloadsTab();
        CloseDownloadsPopup();
        CloseDownloadSidePanel();
        ClosePeek();
        DismissOverlay();
        var tab = browser.Space.Tabs.Find(item => item.Url == Address.Downloads) ?? browser.Open(Address.Downloads);
        tab.Title = "Downloads";
        browser.Select(tab);
        Draw();
        return tab;
    }

    private Grid? downloadsTabPage;

    private Grid DownloadsTabView()
    {
        if (downloadsTabPanel?.Profile == CurrentProfile && downloadsTabPage != null) return downloadsTabPage;
        var column = new DownloadsPanel(app, this, CurrentProfile, () =>
        {
            if (Active is { Url: Address.Downloads } active) CloseTab(active, single: true);
        }, fullPage: true) { Margin = new Thickness(0, 35, 0, 0) };
        var page = new Grid();
        Design.Use(page, Panel.BackgroundProperty, "Ground");
        page.Children.Add(column);
        page.SizeChanged += (_, e) => column.MaxWidth = OwnPageMetrics.listWidth(600, e.NewSize.Width);
        downloadsTabPanel = column;
        return downloadsTabPage = page;
    }

    private void CloseDownloadSidePanel()
    {
        if (libraryPanel != LibraryPage.Downloads) return;
        libraryPanel = null;
        accessory.Children.Clear();
        accessory.Width = 0;
    }

    private void SizeDownloadsSidePanel()
    {
        if (libraryPanel == LibraryPage.Downloads)
            accessory.Width = WebPanelSites.VisibleWidth(Prefs.SidePanelWidth, page.ActualWidth) + Design.CardGap;
    }

    private static CardEdge DownloadsCard(DownloadsPanel list)
    {
        var card = new CardEdge { Child = list };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        card.SetCard(Design.CardRadius, softShadow: !SystemParameters.HighContrast);
        return card;
    }

    private void OpenDownloadsPopup()
    {
        RemoveLeavingDownloads();
        CloseDownloadSidePanel();
        if (!top && WatchEdge) ShowEdgeColumn(true);
        var list = new DownloadsPanel(app, this, CurrentProfile, CloseDownloadsPopup, floating: true);
        var card = DownloadsCard(list);
        if (!SystemParameters.HighContrast)
            card.Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 3, Direction = 270, Opacity = .12 };
        // The composition surface and its floating card share a window, so the page keeps its keyboard focus.
        var layer = new Canvas { ClipToBounds = true };
        layer.Children.Add(card);
        Panel.SetZIndex(layer, 110);
        var floating = new FloatingDownloads(layer, card, list);
        downloadsPopup = floating;
        UpdateDownloadDoor();
        if (OverPage) edgeTicket++;

        list.ListChanged += () =>
        {
            if (downloadsPopup == floating) PlaceDownloadsPopup(animate: true);
        };
        card.MouseEnter += (_, _) => { if (OverPage) edgeTicket++; };
        root.Children.Add(layer);
        root.UpdateLayout();
        PlaceDownloadsPopup();
        root.LayoutUpdated += KeepDownloadsPlaced;
        LocationChanged += FollowDownloadsWindow;
        AddHandler(Mouse.PreviewMouseDownEvent, new MouseButtonEventHandler(DownloadsOutsideClick), handledEventsToo: true);
        if (!ReducedDownloads) AnimateDownloadsPresence(card, showing: true);
    }

    private void KeepDownloadsPlaced(object? sender, EventArgs args) => PlaceDownloadsPopup();

    private void FollowDownloadsWindow(object? sender, EventArgs args) => PlaceDownloadsPopup();

    private void PlaceDownloadsPopup(bool animate = false)
    {
        if (downloadsPopup is not { } floating || PresentationSource.FromVisual(root) == null ||
            root.ActualWidth <= 0 || root.ActualHeight <= 0) return;
        if (floating.List.Profile != CurrentProfile)
        {
            CloseDownloadsPopup();
            return;
        }

        var window = new Rect(root.RenderSize);
        var button = Rect.Empty;
        if (downloadDoor is { IsVisible: true, ActualWidth: > 0, ActualHeight: > 0 } door && root.IsAncestorOf(door))
        {
            var bounds = door.TransformToAncestor(root).TransformBounds(new Rect(door.RenderSize));
            if (edgeColumn.RenderTransform is TranslateTransform slide && edgeColumn.IsAncestorOf(door))
                bounds.Offset(-slide.X, 0);
            if (bounds.IntersectsWith(window)) button = bounds;
        }
        var edge = top || little ? Dock.Bottom : Prefs.SidebarOnRight ? Dock.Left : Dock.Right;
        var anchorPoint = button.IsEmpty ? new Point(window.Width / 2, window.Height / 2)
            : new Point(button.X + button.Width / 2, button.Y + button.Height / 2);
        var screenPoint = root.PointToScreen(anchorPoint);
        var screen = System.Windows.Forms.Screen.FromPoint(new System.Drawing.Point((int)screenPoint.X, (int)screenPoint.Y));
        var work = screen.WorkingArea;
        var room = new Rect(root.PointFromScreen(new Point(work.Left, work.Top)), root.PointFromScreen(new Point(work.Right, work.Bottom)));
        room.Intersect(window);
        if (room.IsEmpty || room.Width <= 2 * Design.CardGap || room.Height <= 2 * Design.CardGap) room = window;
        room.Inflate(-Math.Min(Design.CardGap, room.Width / 2), -Math.Min(Design.CardGap, room.Height / 2));
        var asked = WebPanelSites.KeptWidth(Prefs.SidePanelWidth);
        var reduced = ReducedDownloads;
        var layout = (button, room, edge, asked, window.Height, reduced);
        if (!animate && floating.Layout == layout) return;
        floating.Layout = layout;

        var hanging = !button.IsEmpty && anchorPoint.Y < window.Height / 2;
        var largest = DownloadsPlacement.Card(edge, button, room, asked, window.Height, double.PositiveInfinity, hanging);
        floating.List.Measure(new Size(largest.Width, double.PositiveInfinity));
        var boundsToShow = DownloadsPlacement.Card(edge, button, room, asked, window.Height, floating.List.DesiredSize.Height, hanging);
        floating.Card.RenderTransformOrigin = button.IsEmpty ? new Point(.5, .5) : DownloadsPlacement.Corner(edge, hanging);
        if (reduced) ResetDownloadsPresence(floating.Card);
        floating.Place(boundsToShow, animate && !reduced ? LightDownloads ? .16 : .22 : 0);
    }

    private void DownloadsOutsideClick(object sender, MouseButtonEventArgs args)
    {
        if (downloadsPopup is not { } floating || args.ChangedButton is not (MouseButton.Left or MouseButton.Right))
            return;
        if (args.OriginalSource is DependencyObject source &&
            (source == floating.Card || floating.Card.IsAncestorOf(source) ||
             downloadDoor != null && (source == downloadDoor || downloadDoor.IsAncestorOf(source)))) return;
        CloseDownloadsPopup();
    }

    private void CloseDownloadsPopup()
    {
        RemoveLeavingDownloads();
        if (downloadsPopup is not { } floating) return;
        downloadsPopup = null;
        root.LayoutUpdated -= KeepDownloadsPlaced;
        LocationChanged -= FollowDownloadsWindow;
        RemoveHandler(Mouse.PreviewMouseDownEvent, new MouseButtonEventHandler(DownloadsOutsideClick));
        if (!closed) UpdateDownloadDoor();
        if (OverPage && IsActive && !edgeColumn.IsMouseOver) LeaveColumn(Search.Core.Fold.GraceMilliseconds);
        if (closed || !IsActive || !IsVisible || WindowState == WindowState.Minimized || ReducedDownloads)
        {
            root.Children.Remove(floating.Layer);
            return;
        }

        floating.Layer.IsHitTestVisible = false;
        leavingDownloads = floating;
        AnimateDownloadsPresence(floating.Card, showing: false, () =>
        {
            if (leavingDownloads == floating) RemoveLeavingDownloads();
        });
    }

    private void RemoveLeavingDownloads()
    {
        if (leavingDownloads is not { } floating) return;
        leavingDownloads = null;
        ResetDownloadsPresence(floating.Card);
        root.Children.Remove(floating.Layer);
    }

    private void AnimateDownloadsPresence(CardEdge card, bool showing, Action? done = null)
    {
        var opacity = showing ? 0 : card.Opacity;
        var start = showing ? .9 : (card.RenderTransform as ScaleTransform)?.ScaleX ?? 1;
        var duration = TimeSpan.FromSeconds(showing && !LightDownloads ? .30 : .16);
        var scale = new ScaleTransform();
        card.RenderTransform = scale;
        DoubleAnimation Move(double from, double to) => new(from, to, duration)
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut }
        };
        scale.BeginAnimation(ScaleTransform.ScaleXProperty, Move(start, showing ? 1 : .9));
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, Move(start, showing ? 1 : .9));
        var fade = Move(opacity, showing ? 1 : 0);
        fade.Completed += (_, _) =>
        {
            if (showing && downloadsPopup?.Card == card) ResetDownloadsPresence(card);
            done?.Invoke();
        };
        card.BeginAnimation(OpacityProperty, fade);
    }

    private static void ResetDownloadsPresence(CardEdge card)
    {
        card.BeginAnimation(OpacityProperty, null);
        card.RenderTransform = Transform.Identity;
    }

    private sealed class FloatingDownloads(Canvas layer, CardEdge card, DownloadsPanel list)
    {
        internal Canvas Layer { get; } = layer;
        internal CardEdge Card { get; } = card;
        internal DownloadsPanel List { get; } = list;
        internal (Rect Button, Rect Room, Dock Edge, double Width, double Height, bool Reduced)? Layout { get; set; }
        private Rect target = Rect.Empty;

        internal void Place(Rect bounds, double seconds)
        {
            if (target == bounds && seconds > 0) return;
            var resize = !target.IsEmpty && seconds > 0;
            Set(Canvas.LeftProperty, bounds.X);
            Set(Canvas.TopProperty, bounds.Y);
            Set(WidthProperty, bounds.Width);
            Set(HeightProperty, bounds.Height);
            target = bounds;

            void Set(DependencyProperty property, double value)
            {
                var previous = (double)Card.GetValue(property);
                Card.BeginAnimation(property, null);
                Card.SetValue(property, value);
                if (!resize || previous == value) return;
                Card.BeginAnimation(property, new DoubleAnimation(previous, value, TimeSpan.FromSeconds(seconds))
                {
                    EasingFunction = new CubicEase { EasingMode = EasingMode.EaseInOut },
                    FillBehavior = FillBehavior.Stop
                });
            }
        }
    }

    private void AddDownloadDoor(Panel panel, Dock? dock = null)
    {
        if (downloadDoor is null)
        {
            downloadDial = new DownloadDial();
            downloadDoor = Design.Button(downloadDial, "Downloads (Ctrl+Shift+J)", () => ShowDownloads(toggle: true));
            downloadDoor.MouseEnter += (_, _) => downloadDial.Hover(true);
            downloadDoor.MouseLeave += (_, _) => downloadDial.Hover(false);
            downloadDoor.PreviewMouseLeftButtonDown += (_, _) =>
            {
                if (Prefs.DownloadsOpening != DownloadsOpening.Floating ||
                    !downloadDoor.Focusable || downloadDoor.IsKeyboardFocused) return;
                // ButtonBase focuses on mouse-down. Keep that click from taking the page's keys.
                downloadDoor.Focusable = false;
                _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () => downloadDoor.Focusable = downloadDoor.Parent != downloadEdge);
            };
        }
        if (downloadDoor.Parent is Panel old) old.Children.Remove(downloadDoor);
        if (dock is { } place) DockPanel.SetDock(downloadDoor, place);
        PlaceDownloadDoor(panel == downloadEdge);
        panel.Children.Add(downloadDoor);
        UpdateDownloadDoor();
    }

    private void DownloadsChanged(string profile)
    {
        if (closed || profile != CurrentProfile) return;
        UpdateDownloadDoor();
    }

    private void UpdateDownloadDoor()
    {
        if (downloadDoor is null || downloadDial is null || closed) return;
        var active = app.Fetches.Running(CurrentProfile).ToList();
        var flash = active.Count == 0 && app.Fetches.JustCompleted(CurrentProfile);
        var wasVisible = downloadDoor.Visibility == Visibility.Visible;
        var durable = Prefs.AlwaysShowDownloads || app.Fetches.Listed(CurrentProfile).Any();
        downloadDoor.Visibility = durable || active.Count > 0 || flash || HasFloatingDownloads
            ? Visibility.Visible : Visibility.Collapsed;
        var reduced = ReducedDownloads || !IsVisible || WindowState == WindowState.Minimized;
        if (reduced)
        {
            downloadDoor.BeginAnimation(OpacityProperty, null);
            downloadDoor.RenderTransform = Transform.Identity;
            downloadDial.RenderTransform = Transform.Identity;
        }
        else if (!wasVisible && downloadDoor.IsVisible && active.Count > 0 && downloadDoor.Parent != downloadEdge)
            BringInDownloadDoor();
        var fraction = DownloadMeter.Fraction(active.Select(item => (item.Received, item.Total)));
        downloadDial.Show(active.Count > 0, flash, fraction, reduced);
        UpdateDownloadMotion(active.Count > 0, flash);
        if (active.Count > 0 || flash) downloadPulse.Start();
        else downloadPulse.Stop();
    }

    internal void PulseDownload()
    {
        if (downloadDoor?.IsVisible != true || downloadDial == null || downloadDoor.HasAnimatedProperties ||
            WindowState == WindowState.Minimized) return;
        var pulse = DownloadMeter.Pulse(ReducedDownloads, LightDownloads);
        if (pulse.Peak == 1) return;
        var animation = new DoubleAnimationUsingKeyFrames();
        animation.KeyFrames.Add(new SplineDoubleKeyFrame(pulse.Peak, TimeSpan.FromSeconds(pulse.Up), new KeySpline(0, 0, .58, 1)));
        animation.KeyFrames.Add(new SplineDoubleKeyFrame(1, TimeSpan.FromSeconds(pulse.Up + pulse.Down), new KeySpline(.42, 0, .58, 1)));
        var previous = (downloadDial.RenderTransform as ScaleTransform)?.ScaleX ?? 1;
        animation.KeyFrames.Insert(0, new LinearDoubleKeyFrame(previous, TimeSpan.Zero));
        animation.FillBehavior = FillBehavior.Stop;
        var scale = new ScaleTransform();
        downloadDial.RenderTransformOrigin = new Point(.5, .5);
        downloadDial.RenderTransform = scale;
        scale.BeginAnimation(ScaleTransform.ScaleXProperty, animation);
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, animation);
    }

    private void BringInDownloadDoor()
    {
        if (downloadDoor is not { } door) return;
        var scale = new ScaleTransform();
        door.RenderTransformOrigin = new Point(.5, .5);
        door.RenderTransform = scale;
        DoubleAnimation Move(double from) => new(from, 1, TimeSpan.FromSeconds(.14))
        {
            EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
            FillBehavior = FillBehavior.Stop
        };
        var fade = Move(0);
        fade.Completed += (_, _) =>
        {
            if (door.RenderTransform != scale) return;
            door.BeginAnimation(OpacityProperty, null);
            door.RenderTransform = Transform.Identity;
            PlaceDownloadsPopup();
        };
        door.BeginAnimation(OpacityProperty, fade);
        scale.BeginAnimation(ScaleTransform.ScaleXProperty, Move(.6));
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, Move(.6));
    }

    internal DownloadRepeat AskDownloadAgain(Download file)
    {
        var content = new StackPanel { Margin = new Thickness(18) };
        var prompt = Design.Text($"Download “{file.Name}” again?", "Ink", 16);
        prompt.TextWrapping = TextWrapping.Wrap;
        content.Children.Add(prompt);
        var folder = Path.GetFileName(Path.GetDirectoryName(file.Path));
        var location = Design.Text($"A copy is already in {folder}.", "Muted");
        location.Margin = new Thickness(0, 7, 0, 15);
        content.Children.Add(location);
        var actions = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right };
        content.Children.Add(actions);
        var dialog = new Window
        {
            Owner = this, ShowInTaskbar = false, Content = content, Title = "Search",
            WindowStartupLocation = WindowStartupLocation.CenterOwner, SizeToContent = SizeToContent.Height,
            ResizeMode = ResizeMode.NoResize, Width = 450, FontFamily = FontFamily
        };
        Design.Apply(dialog, Prefs.Look);
        Design.Use(dialog, BackgroundProperty, "Ground");
        var answer = DownloadRepeat.Cancel;
        void Offer(string label, DownloadRepeat choice)
        {
            var button = Design.Button(label, label, () => { answer = choice; dialog.Close(); }, "Tile");
            button.Margin = new Thickness(5, 0, 0, 0);
            button.IsCancel = choice == DownloadRepeat.Cancel;
            actions.Children.Add(button);
        }
        Offer("Download Again", DownloadRepeat.Again);
        Offer("Show in File Explorer", DownloadRepeat.Reveal);
        Offer("Cancel", DownloadRepeat.Cancel);
        dialog.ShowDialog();
        return answer;
    }

    internal void CopyDownloadAddress(string address) => CopyAddress(address);

    internal static DataObject? DownloadDragData(Download record) => record.Status == "Completed" && File.Exists(record.Path)
        ? new DataObject(DataFormats.FileDrop, new[] { record.Path }) : null;

    private IEnumerable<TabPage> DownloadDropPages() =>
        browser.Space.Panes.Select(id => web.GetValueOrDefault(id)).Append(peek).OfType<TabPage>()
            .Where(target => target.View.IsVisible);

    internal void DragDownload(DependencyObject source, Download record)
    {
        if (DownloadDragData(record) is not { } data) return;
        var pages = app.DownloadDropWindows().SelectMany(window => window.DownloadDropPages()).ToArray();
        try
        {
            foreach (var target in pages) target.AcceptFileDrop(true);
            DragDrop.DoDragDrop(source, data, DragDropEffects.Copy);
        }
        finally
        {
            foreach (var target in pages) target.AcceptFileDrop(false);
        }
    }
}

internal sealed partial class App
{
    internal IEnumerable<BrowserWindow> DownloadDropWindows() => windows.Where(window => window.IsVisible && !window.IsClosed);
}

internal static class DownloadsPlacement
{
    internal const double Gap = 18;

    internal static Point Corner(Dock edge, bool hanging) => edge switch
    {
        Dock.Left => new Point(1, hanging ? 0 : 1),
        Dock.Right => new Point(0, hanging ? 0 : 1),
        Dock.Top => new Point(1, 1),
        _ => new Point(1, 0)
    };

    internal static Rect Card(Dock edge, Rect button, Rect room, double width, double windowHeight, double content, bool hanging)
    {
        width = Math.Min(width, room.Width);
        var height = Math.Min(Math.Min(Math.Ceiling(content), Math.Max(170, windowHeight / 2)), room.Height);
        if (button.IsEmpty)
            return new Rect(room.X + (room.Width - width) / 2, room.Y + (room.Height - height) / 2, width, height);

        if (edge is Dock.Top or Dock.Bottom)
        {
            var near = edge == Dock.Bottom ? Math.Max(room.Top, button.Bottom + Gap) : Math.Min(room.Bottom, button.Top - Gap);
            var available = edge == Dock.Bottom ? room.Bottom - near : near - room.Top;
            height = Math.Min(Math.Max(120, height), Math.Max(0, available));
            return new Rect(Math.Clamp(button.Right - width, room.Left, room.Right - width),
                edge == Dock.Bottom ? Math.Min(near, room.Bottom) : Math.Max(room.Top, near - height), width, height);
        }

        var side = edge == Dock.Right ? Math.Max(room.Left, button.Right + Gap) : Math.Min(room.Right, button.Left - Gap);
        width = Math.Min(width, Math.Max(0, edge == Dock.Right ? room.Right - side : side - room.Left));
        return new Rect(edge == Dock.Right ? Math.Min(side, room.Right) : Math.Max(room.Left, side - width),
            Math.Clamp(hanging ? button.Top : button.Bottom - height, room.Top, room.Bottom - height), width, height);
    }
}
