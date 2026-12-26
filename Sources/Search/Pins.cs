namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private async void SleepDisplacedSharedPin(Tab tab)
    {
        // A space exchange finishes before any controller is hidden.
        await System.Windows.Threading.Dispatcher.Yield();
        if (closed || !tab.Waiting || !web.TryGetValue(tab.Id, out var page)) return;
        ForgetFloatingVideo(page);
        await page.SleepDisplacedPin();
    }

    internal void SharePin(Tab tab)
    {
        if (tab.Private || !browser.Space.Tabs.Contains(tab) ||
            ImportArc.Page(tab.PinHome ?? tab.Url) is not { } address)
        {
            Status("Only regular web pages can be pinned in every space.");
            return;
        }
        var home = address.AbsoluteUri;
        if (!Library.SharedPins.Any(pin => pin.Url == home))
            Library.SharedPins.Add(new(tab.Name ?? tab.PinTitle ?? tab.Label, home));
        if (!browser.Space.Tabs.Any(other => other.SharedPinUrl == home))
        {
            tab.SetPin(false);
            tab.SharedPinUrl = home;
        }
        app.SpacesChanged();
    }

    internal void RemoveSharedPin(SpacesExport.Pin pin)
    {
        if (!Library.SharedPins.Remove(pin)) return;
        foreach (var space in SpaceRows.Concat(app.OtherSpaces(this)).Where(space => space.Profile == browser.Space.Profile))
        {
            foreach (var tab in space.Tabs.Where(tab => tab.SharedPinUrl == pin.Url).ToArray())
            {
                tab.SharedPinUrl = null;
                if (tab.LastUsed == DateTimeOffset.MinValue && space.ActiveId != tab.Id &&
                    !space.Splits.Any(split => split.Contains(tab.Id))) space.Tabs.Remove(tab);
            }
        }
        app.SpacesChanged();
    }

    internal void ShowSharedPins()
    {
        if (Library.SharedPins.Count == 0)
        {
            Status("Right-click a web tab and choose Pin in every space.");
            return;
        }
        var menu = Design.Menu(Library.SharedPins.Select<SpacesExport.Pin, (string, Action?)>(
            pin => ("Unpin " + pin.Title, () => RemoveSharedPin(pin))));
        Design.ShowMenu(settings ?? (FrameworkElement)sidebar, menu);
    }

    private Tab? SharedPage(SpacesExport.Pin pin) =>
        browser.Space.Tabs.Find(tab => !tab.Private && tab.SharedPinUrl == pin.Url);

    internal Tab OpenSharedPin(SpacesExport.Pin pin)
    {
        if (!Library.SharedPins.Contains(pin) || ImportArc.Page(pin.Url) is null)
            throw new ArgumentException("This pin is not in the current profile.", nameof(pin));
        if (SharedPage(pin) is { } existing)
        {
            Select(existing);
            return existing;
        }
        var tab = browser.Open(pin.Url);
        tab.Title = pin.Title;
        tab.SharedPinUrl = pin.Url;
        TakeLiveTwin(tab);
        Draw();
        app.Dirty();
        return tab;
    }

    private Button SharedPinButton(SpacesExport.Pin pin)
    {
        var live = SharedPage(pin);
        var shown = live ?? new Tab { Title = pin.Title, Url = pin.Url, SharedPinUrl = pin.Url };
        var mark = MakeTabBadge(shown, tile: true);
        var selected = live != null && (live == Active || browser.Selection.Contains(live.Id));
        if (!selected && !PinSquareColours && PinLooksAsleep(shown)) mark.Opacity = .45;
        var badge = WithUnreadBadge(shown, mark);
        var icon = OpeningIcons && Prefs.OpenedIconPills ? badge : WithSpeaker(shown, badge, true);
        var button = Design.Button(icon, pin.Title, () =>
        {
            if (Prefs.PinControlNewTab && Keyboard.Modifiers.HasFlag(Ctrl))
            {
                if (live is not null) ControlClickPin(live);
                else OpenTab(pin.Url, foreground: false);
            }
            else OpenSharedPin(pin);
        }, live is not null && live == Active ? "Wash" : "Tile");
        if (!top && !OpeningIcons)
        {
            var active = live != null && live == Active;
            Design.Use(button, Control.BackgroundProperty, active ? "PinLive" : "PinRest");
            button.Template = (active ? Design.SidebarSelection : Design.SidebarPin).Value;
        }
        shortcutRows[pin.Url] = button;
        AttachPreview(button, shown);
        button.Margin = new Thickness(1);
        button.Padding = new Thickness(4);
        button.Height = Prefs.RoomyTabs && !icons ? 38 : 32;
        if (!Prefs.ArcSidebar || top || icons) button.Width = icons ? 32 : Prefs.RoomyTabs ? 42 : 34;
        MarkKeptAwake(button, mark, shown, selected, square: true);
        if (live != null && live == Active && PinSquareColours) ColourPin(button, mark);
        if (top) SizeStripPin(button);
        if (OpeningIcons) ConfigureOpenedIconRow(button, shown, icon, live != null && live == Active, true);
        button.PreviewMouseLeftButtonDown += (_, args) =>
        {
            if (live is not null && !OnTileControl(args.OriginalSource)) PinPress(live, args);
        };
        button.ContextMenu = Design.Menu([
            ("Open in new tab", () => OpenTab(pin.Url)),
            ("Rename pin", () =>
            {
                if (AskText("Rename pin", pin.Title) is not { Length: > 0 } name) return;
                var index = Library.SharedPins.IndexOf(pin);
                if (index < 0) return;
                Library.SharedPins[index] = pin with { Title = name };
                app.SpacesChanged();
            }),
            ("Unpin from every space", () => RemoveSharedPin(pin)),
            ("Close page", () => { if (SharedPage(pin) is { } page) CloseTab(page, single: true); })
        ]);
        return button;
    }

    private IEnumerable<Tab> LocalTabs()
    {
        if (browser.HidesPins) return browser.DrawnTabs;
        var shared = Library.SharedPins.Select(pin => pin.Url).ToHashSet(StringComparer.Ordinal);
        return browser.Space.Tabs.Where(tab => tab.SharedPinUrl is null || !shared.Contains(tab.SharedPinUrl));
    }

    private bool SelectNumberedTab(int index)
    {
        var targets = TabTargets();
        var sharedCount = CountSharedTargets;
        var slot = Browser.NumberIndex(index + 1, sharedCount + targets.Count);
        if (slot < 0) return false;
        if (slot < sharedCount)
        {
            var pin = Library.SharedPins[slot];
            if (SharedPage(pin) is { } live && browser.PreviousForNumber(live) is { } prior) Select(prior);
            else OpenSharedPin(pin);
        }
        else
        {
            var target = targets[slot - sharedCount];
            if (browser.PreviousForNumber(target.Page) is { } previous) Select(previous);
            else Select(target.Page, keepFolded: target.Folded);
        }
        return true;
    }

    private Guid? pinOpenedOnPress;

    private void PinPress(Tab tab, MouseButtonEventArgs args)
    {
        if (args.ClickCount == 1) pinOpenedOnPress = tab != Active ? tab.Id : null;
        if (Keyboard.Modifiers != ModifierKeys.None || args.ClickCount != 2) return;
        args.Handled = true;
        if (!PinIconHome.GoesHome(args.ClickCount, tab == Active, pinOpenedOnPress == tab.Id, PinIconHome.Away(tab))) return;
        if (PinIconHome.Away(tab)) GoToPinHome(tab);
        else EditPinLetter(tab);
    }

    private void GoToPinHome(Tab tab)
    {
        if ((tab.SharedPinUrl ?? tab.PinHome) is not { } home) return;
        Select(tab);
        Navigate(home);
    }

    private void EditPinLetter(Tab tab)
    {
        if (AskText("Change pin letter", tab.PinLetter ?? "") is not { } value) return;
        tab.PinLetter = value.Length == 0 ? null : System.Globalization.StringInfo.GetNextTextElement(value);
        DrawChrome();
        app.Dirty();
    }

    internal void ControlClickPin(Tab tab)
    {
        browser.Selection.Clear();
        if (browser.ControlClickPin(tab) is null) return;
        Draw();
        app.Dirty();
    }

    private void PickTab(Tab tab)
    {
        var modifiers = Keyboard.Modifiers;
        if (tab.IsPin && Prefs.PinControlNewTab && modifiers == Ctrl) ControlClickPin(tab);
        else if (modifiers is Ctrl or Shift || modifiers == (Ctrl | Shift))
        {
            browser.ExtendSelection(tab, modifiers.HasFlag(Shift), modifiers.HasFlag(Ctrl));
            DrawChrome();
        }
        else if (tab == Active && browser.Selection.Count == 0 && !tab.IsPin) ClickCurrentTab(tab);
        else Select(tab);
    }

    private FrameworkElement PinGrid(IReadOnlyList<Button> buttons, bool listed)
    {
        var grid = new Canvas
        {
            Margin = new Thickness(0, 0, 0, listed ? Metrics.tabGap : ArcColumn ? 12 : 10), HorizontalAlignment = HorizontalAlignment.Stretch,
            AllowDrop = true, Background = Brushes.Transparent
        };
        var ghost = new Border { IsHitTestVisible = false, Opacity = .65, Visibility = Visibility.Collapsed };
        Design.Use(ghost, Border.BackgroundProperty, "Hover");
        Design.Use(ghost, Border.BorderBrushProperty, "Muted");
        ghost.BorderThickness = new Thickness(1);
        foreach (var button in buttons)
        {
            button.Margin = new Thickness(0);
            button.MinHeight = 0;
            grid.Children.Add(button);
        }
        grid.Children.Add(ghost);
        void Arrange(double width)
        {
            var cells = PinDrop.Cells(buttons.Count, Math.Max(20, width), Prefs, listed);
            for (var i = 0; i < buttons.Count; i++)
            {
                var button = buttons[i];
                var cell = cells[i];
                Canvas.SetLeft(button, cell.X);
                Canvas.SetTop(button, cell.Y);
                button.Width = cell.Width;
                button.Height = cell.Height;
                button.Tag = new CornerRadius(ArcColumn && !listed ? 12 : PinDrop.Radius(Prefs.PinCorner, Math.Min(cell.Width, cell.Height)));
            }
            grid.Height = cells[^1].Y + cells[^1].Height;
        }
        Arrange(LiveColumnWidth - sidebar.Margin.Left - sidebar.Margin.Right);
        grid.SizeChanged += (_, args) => { if (args.WidthChanged) Arrange(args.NewSize.Width); };
        grid.PreviewDragOver += (_, args) => Locate(args, drop: false);
        grid.PreviewDrop += (_, args) => Locate(args, drop: true);
        grid.DragLeave += (_, _) => ghost.Visibility = Visibility.Collapsed;
        return grid;

        void Locate(DragEventArgs args, bool drop)
        {
            if (DraggedTab(args) is not { } moved || moved.Private || Address.IsInternal(moved.Url)) return;
            var here = moved.Pinned && (listed ? moved.PinnedAsRow && moved.GroupId is null :
                !Prefs.ShowsPinRows || !moved.PinnedAsRow);
            var cells = PinDrop.Cells(buttons.Count + (here ? 0 : 1), grid.ActualWidth, Prefs, listed);
            var point = args.GetPosition(grid);
            var sharedCount = listed ? 0 : Library.SharedPins.Count;
            var slot = PinDrop.LocalSlot(PinDrop.GridSlot(point.X, point.Y, cells), cells.Length, sharedCount);
            if (slot >= cells.Length) return;
            args.Handled = true;
            args.Effects = DragDropEffects.Move;
            if (drop)
            {
                ghost.Visibility = Visibility.Collapsed;
                if (browser.DropTab(moved, listed ? DropZone.Listed : DropZone.Squares, slot - sharedCount))
                {
                    Draw();
                    app.Dirty();
                }
                return;
            }
            var cell = cells[slot];
            Canvas.SetLeft(ghost, cell.X);
            Canvas.SetTop(ghost, cell.Y);
            ghost.Width = cell.Width;
            ghost.Height = cell.Height;
            ghost.CornerRadius = new CornerRadius(ArcColumn && !listed ? 12 : PinDrop.Radius(Prefs.PinCorner, Math.Min(cell.Width, cell.Height)));
            if (ghost.Visibility != Visibility.Visible) ghost.Child = MakeTabBadge(moved);
            ghost.Visibility = Visibility.Visible;
        }
    }

    private bool PinLooksAsleep(Tab tab)
    {
        var asleep = tab.PutDown || tab.Waiting || web.GetValueOrDefault(tab.Id)?.Core?.IsSuspended == true;
        return PinIconHome.LooksAsleep(asleep, tab.IsPin, tab.Waiting, Prefs.DimWaitingPins);
    }

    private void ClearLooseTabs() => CloseSet(TabCloseAction.Clear);
}

internal sealed partial class TabPage
{
    internal async Task SleepDisplacedPin()
    {
        await StartAsync();
        if (disposed || visible || !Tab.Waiting || Core is not { IsSuspended: false } core) return;
        SetVisible(false);
        if (InPicture)
            await Execute("document.exitPictureInPicture?.().catch(() => {})");
        if (disposed || visible || !Tab.Waiting || await SuspendPage(core, SleepState, check: null)) return;
        // A playing document can refuse native suspension. Pause its media
        // before retrying so the parked page can keep its Back history.
        if (disposed || visible || !Tab.Waiting) return;
        await RunOnMediaFrames("document.querySelectorAll('audio,video').forEach(media => media.pause())");
        if (!disposed && !visible && Tab.Waiting)
            await SuspendPage(core, SleepState, check: null);
    }
}
