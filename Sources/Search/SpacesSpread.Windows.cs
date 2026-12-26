using System.Windows.Automation;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private const string SpreadDragFormat = "Search.SpacesSpread";
    private Grid? spreadSurface;
    private Border? spreadOwnPage;
    private WpfSettings? spreadSettings;
    private SpreadPlace spreadPlace;
    private string? spreadProfile;
    private ScrollViewer? spreadScroller;
    private readonly Dictionary<Guid, double> spreadVerticalOffsets = [];
    private double spreadHorizontalOffset;
    private readonly ScaleTransform spreadZoom = new();
    private SpreadDrag? spreadDrag;

    private sealed record SpreadDrag(Workspace Space, Tab? Tab = null, TabGroup? Group = null);

    internal bool CanShowSpacesSpread => Prefs.ShowsSpacesSpread && Prefs.Layout == TabLayout.Sidebar && !PrivateWindow && !Transient &&
        !little && !closed && fullScreenPage == null;

    internal void ShowSpacesSpread()
    {
        if (CloseSpacesSpread()) return;
        if (!CanShowSpacesSpread) return;
        DismissOverlay();
        CloseDownloadsPopup();
        spreadSurface = new Grid { ClipToBounds = true };
        AutomationProperties.SetName(spreadSurface, "Spaces spread");
        spreadSurface.SizeChanged += (_, _) => ResizeSpacesSpread();
        scene.SizeChanged += ResizeSpacesSpread;
        spreadPlace = SpreadPlace.Spaces;
        DrawChrome();
        if (spreadSurface is { } surface && !Prefs.InstantMotion && SystemParameters.ClientAreaAnimation)
            surface.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(140)));
        spreadSurface?.MoveFocus(new TraversalRequest(FocusNavigationDirection.First));
    }

    internal bool CloseSpacesSpread()
    {
        if (spreadSurface == null) return false;
        ReleaseSpacesSpread();
        DrawChrome();
        return true;
    }

    private void ReleaseSpacesSpread()
    {
        scene.SizeChanged -= ResizeSpacesSpread;
        spreadSurface = null;
        spreadPlace = SpreadPlace.Spaces;
        spreadProfile = null;
        spreadScroller = null;
        spreadHorizontalOffset = 0;
        spreadVerticalOffsets.Clear();
        spreadOwnPage = null;
        spreadSettings = null;
        spreadDrag = null;
    }

    private bool TakeBySpacesSpread(SpreadPlace place)
    {
        if (spreadSurface == null || !CanShowSpacesSpread || !Prefs.SpacesSpreadPages) return false;
        ShowSpreadPlace(place);
        return true;
    }

    private bool LeaveSpacesSpread(SpreadPlace place)
    {
        if (spreadSurface == null || spreadPlace != place) return false;
        ShowSpreadPlace(SpreadPlace.Spaces);
        return true;
    }

    private void ShowSpreadPlace(SpreadPlace place)
    {
        if (spreadSurface == null || place == spreadPlace) return;
        DismissOverlay();
        spreadPlace = place;
        DrawChrome();
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (spreadSurface != null && place == spreadPlace)
                spreadSurface.MoveFocus(new TraversalRequest(FocusNavigationDirection.First));
        });
    }

    private void OpenSpreadPlace(SpreadPlace place, Button anchor)
    {
        if (TakeBySpacesSpread(place)) return;
        if (place == SpreadPlace.Spaces) { ShowSpaces(anchor); return; }
        CloseSpacesSpread();
        switch (place)
        {
            case SpreadPlace.Bookmarks: ShowLibrary(LibraryPage.Bookmarks); break;
            case SpreadPlace.Downloads: ShowDownloads(); break;
            case SpreadPlace.Settings: OpenSettings(); break;
            case SpreadPlace.History: ShowLibrary(LibraryPage.History); break;
            case SpreadPlace.Archive: ShowArchive(); break;
        }
    }

    private void ResizeSpacesSpread(object sender, SizeChangedEventArgs args) => ResizeSpacesSpread();

    private void ResizeSpacesSpread()
    {
        if (spreadSurface == null || scene.ColumnDefinitions.Count != 2) return;
        var across = scene.ActualWidth > 0 ? scene.ActualWidth : ActualWidth;
        if (across <= 0) across = Width;
        var least = top || barHidden ? SpreadLayout.TrayWidth : LiveColumnWidth;
        var width = SpreadLayout.Width(browser.Session.Spaces.Count, least, across, spreadPlace);
        // The narrowest WPF window still keeps a usable web pane beside the tray.
        width = Math.Min(width, Math.Max(SpreadLayout.TrayWidth, across - 160));
        var column = scene.ColumnDefinitions[Prefs.SidebarOnRight ? 1 : 0];
        if (Math.Abs(column.Width.Value - width) > .5 || !column.Width.IsAbsolute)
            column.Width = new GridLength(width);
    }

    private void ApplySpacesSpreadLayout()
    {
        if (spreadSurface == null) return;
        if (!CanShowSpacesSpread) { ReleaseSpacesSpread(); return; }
        if (!Prefs.SpacesSpreadPages) spreadPlace = SpreadPlace.Spaces;

        var right = Prefs.SidebarOnRight;
        scene.Children.Clear();
        scene.ColumnDefinitions.Clear();
        scene.ColumnDefinitions.Add(new ColumnDefinition());
        scene.ColumnDefinitions.Add(new ColumnDefinition());
        Grid.SetColumn(page, right ? 0 : 1);
        Grid.SetColumn(spreadSurface, right ? 1 : 0);
        scene.Children.Add(page);
        scene.Children.Add(spreadSurface);
        ResizeSpacesSpread();

        spreadSurface.Children.Clear();
        spreadSurface.ColumnDefinitions.Clear();
        var trayWidth = new GridLength(SpreadLayout.TrayWidth);
        var fill = new GridLength(1, GridUnitType.Star);
        spreadSurface.ColumnDefinitions.Add(new ColumnDefinition { Width = right ? fill : trayWidth });
        spreadSurface.ColumnDefinitions.Add(new ColumnDefinition { Width = right ? trayWidth : fill });
        var tray = MakeSpreadTray();
        Grid.SetColumn(tray, right ? 1 : 0);
        spreadSurface.Children.Add(tray);
        if (spreadPlace == SpreadPlace.Spaces || spreadProfile != CurrentProfile || spreadOwnPage?.Tag is not SpreadPlace shown || shown != spreadPlace)
        {
            spreadOwnPage = null;
            spreadSettings = null;
            spreadProfile = CurrentProfile;
        }
        FrameworkElement room = spreadPlace == SpreadPlace.Spaces ? MakeSpreadPanels(right) : spreadOwnPage ??= MakeSpreadOwnPage();
        if (room == spreadOwnPage)
            room.Margin = right ? new Thickness(SpreadLayout.Gap, 6, 0, 6) : new Thickness(0, 6, SpreadLayout.Gap, 6);
        Grid.SetColumn(room, right ? 0 : 1);
        spreadSurface.Children.Add(room);
    }

    private DockPanel MakeSpreadTray()
    {
        var tray = new DockPanel { Margin = new Thickness(5, 6, 5, 6) };
        AutomationProperties.SetName(tray, "Spaces tray");
        var close = Design.Button(Design.Icon("\uECA5", size: 15), "Put the spaces away", () =>
        {
            CloseSpacesSpread();
            ActivePage?.FocusPage();
        }, "Wash");
        close.HorizontalAlignment = Prefs.SidebarOnRight ? HorizontalAlignment.Right : HorizontalAlignment.Left;
        DockPanel.SetDock(close, Dock.Bottom);
        tray.Children.Add(close);

        var buttons = new StackPanel();
        Add(SpreadPlace.Spaces, "Spaces", "\uE7C3");
        Add(SpreadPlace.Bookmarks, "Bookmarks", "\uE728");
        Add(SpreadPlace.Downloads, "Downloads", "\uE896");
        Add(SpreadPlace.Settings, "Settings", "\uE713");
        Add(SpreadPlace.History, "History", "\uE81C");
        Add(SpreadPlace.Archive, "Archive", "\uE7B8");
        tray.Children.Add(new ScrollViewer
        {
            Content = buttons, VerticalScrollBarVisibility = ScrollBarVisibility.Hidden,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled
        });
        return tray;

        void Add(SpreadPlace place, string name, string glyph)
        {
            var label = new StackPanel();
            label.Children.Add(Design.Icon(glyph, "Ink", 17));
            var caption = Design.Text(name, "Ink", 10);
            caption.HorizontalAlignment = HorizontalAlignment.Center;
            label.Children.Add(caption);
            Button? button = null;
            button = Design.Button(label, name, () => OpenSpreadPlace(place, button!), spreadPlace == place ? "Wash" : null);
            button.Height = 40;
            button.Margin = new Thickness(0, 0, 0, 3);
            if (spreadPlace == place) AutomationProperties.SetItemStatus(button, "Selected");
            buttons.Children.Add(button);
        }
    }

    private Border MakeSpreadOwnPage()
    {
        Action back = () => ShowSpreadPlace(SpreadPlace.Spaces);
        FrameworkElement content = spreadPlace switch
        {
            SpreadPlace.Bookmarks => BuildLibraryPanel(LibraryPage.Bookmarks, back),
            SpreadPlace.Downloads => new DownloadsPanel(app, this, CurrentProfile, back),
            SpreadPlace.Settings => spreadSettings = new WpfSettings(this, app),
            SpreadPlace.History => BuildLibraryPanel(LibraryPage.History, back),
            SpreadPlace.Archive => BuildArchivePanel(back, () => CloseSpacesSpread()),
            _ => throw new InvalidOperationException("Spaces uses the space panels.")
        };
        // Scale the page inside the fixed ten-point frame. The unscaled
        // wrapper keeps the clipping path in the same coordinates as the rim.
        content.LayoutTransform = spreadZoom;
        var viewport = new Grid { Children = { content } };
        var panel = new CardEdge { Child = viewport, Tag = spreadPlace, UseHairline = true };
        panel.SetCard(10);
        Design.Use(panel, Border.BackgroundProperty, "Ground");
        Design.Use(panel, Border.BorderBrushProperty, "Hairline");
        AutomationProperties.SetName(panel, spreadPlace == SpreadPlace.Archive ? "Archived Tabs page" : $"{spreadPlace} page");
        panel.PreviewMouseWheel += (_, args) =>
        {
            if (WheelFactor(args.Delta, Keyboard.Modifiers, args.StylusDevice != null, Prefs.WheelZoom) is not { } factor) return;
            args.Handled = ZoomSpacesSpread(factor);
        };
        return panel;
    }

    private bool ZoomSpacesSpread(double? factor)
    {
        if (spreadSurface == null || spreadPlace == SpreadPlace.Spaces || spreadOwnPage == null) return false;
        var wanted = factor == null ? 1 : PageZoom.Limit(spreadZoom.ScaleX * factor.Value);
        if (Math.Abs(spreadZoom.ScaleX - wanted) <= PageZoom.Epsilon) return true;
        spreadZoom.ScaleX = spreadZoom.ScaleY = wanted;
        Status("Zoom " + PageZoom.Percent(wanted));
        return true;
    }

    private ScrollViewer MakeSpreadPanels(bool right)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        var spaces = browser.Session.Spaces;
        foreach (var space in right ? spaces.AsEnumerable().Reverse() : spaces)
        {
            var panel = MakeSpreadPanel(space);
            panel.Margin = right ? new Thickness(SpreadLayout.Gap, 0, 0, 0) : new Thickness(0, 0, SpreadLayout.Gap, 0);
            row.Children.Add(panel);
        }
        var scroller = new ScrollViewer
        {
            Content = row, Margin = new Thickness(0, 6, 0, 6), ClipToBounds = true,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            VerticalScrollBarVisibility = ScrollBarVisibility.Disabled
        };
        AutomationProperties.SetName(scroller, "Space panels");
        var offset = spreadHorizontalOffset;
        scroller.Loaded += (_, _) => scroller.ScrollToHorizontalOffset(right ? scroller.ScrollableWidth - offset : offset);
        scroller.ScrollChanged += (_, args) =>
        {
            if (spreadScroller == scroller && args.OriginalSource == scroller)
                spreadHorizontalOffset = right ? scroller.ScrollableWidth - scroller.HorizontalOffset : scroller.HorizontalOffset;
        };
        scroller.PreviewMouseWheel += (_, args) =>
        {
            if (scroller.ScrollableWidth <= 0 || !Keyboard.Modifiers.HasFlag(ModifierKeys.Shift) &&
                FindSpreadScroller(args.OriginalSource as DependencyObject, scroller)) return;
            scroller.ScrollToHorizontalOffset(scroller.HorizontalOffset - args.Delta / 2d * (right ? -1 : 1));
            args.Handled = true;
        };
        spreadScroller = scroller;
        return scroller;
    }

    private static bool FindSpreadScroller(DependencyObject? source, ScrollViewer outer)
    {
        for (var item = source; item != null && item != outer; item = item is Visual ? VisualTreeHelper.GetParent(item) : LogicalTreeHelper.GetParent(item))
            if (item is ScrollViewer { ScrollableHeight: > 0 }) return true;
        return false;
    }

    private Border MakeSpreadPanel(Workspace space)
    {
        var layout = new DockPanel { Margin = new Thickness(6) };
        var panel = new Border
        {
            Width = SpreadLayout.PanelWidth, Child = layout, ClipToBounds = true,
            CornerRadius = new CornerRadius(10), BorderThickness = new Thickness(1)
        };
        AutomationProperties.SetName(panel, $"{space.Name} space");
        Design.Use(panel, Border.BackgroundProperty, "Ground");
        Design.Use(panel, Border.BorderBrushProperty, space == browser.Space ? "Muted" : "Hairline");
        if (!SystemParameters.HighContrast)
        {
            var dark = Design.IsDark(Prefs.Look);
            if (space.Gradient is { Drawn.Length: >= 2 } gradient) panel.Background = GradientBrush(gradient, space.Strength, dark);
            else if (OKLab.Parse(space.Color) is { } color)
                panel.Background = new SolidColorBrush(Rgb(space.Strength.Tone(color, dark)));
        }

        var heading = new DockPanel { LastChildFill = true };
        var icon = SpaceSymbol(space, false);
        icon.Margin = new Thickness(0, 0, 6, 0);
        DockPanel.SetDock(icon, Dock.Left);
        heading.Children.Add(icon);
        if (space == browser.Space)
        {
            var here = Design.Text("Here", "Muted", 10);
            DockPanel.SetDock(here, Dock.Right);
            heading.Children.Add(here);
        }
        var name = Design.Text(space.Name, "Ink", 13);
        name.FontWeight = FontWeights.SemiBold;
        name.TextTrimming = TextTrimming.CharacterEllipsis;
        heading.Children.Add(name);
        var go = Design.Button(heading, $"Go to {space.Name}", () => OpenFromSpread(space));
        go.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        go.Margin = new Thickness(0, 0, 0, 5);
        go.ContextMenu = Design.Menu([
            ("Rename space…", () => RenameSpreadSpace(space)),
            ("Change space icon…", () => { if (IsSpreadSpace(space)) PickSpreadIcon(space, go); })
        ]);
        BeginSpreadDrag(go, new SpreadDrag(space));
        DockPanel.SetDock(go, Dock.Top);
        layout.Children.Add(go);

        var rows = new StackPanel();
        var tabs = space.Tabs.Where(tab => tab.Url != Address.Blank).ToArray();
        foreach (var pin in app.Library(space.Profile).SharedPins)
        {
            var tab = browser.SharedTabInSpread(space, pin.Url);
            var button = SpreadTabButton(tab, tab?.Label ?? pin.Title,
                space.Active?.SharedPinUrl == pin.Url, () => OpenFromSpread(space, pin: pin));
            rows.Children.Add(button);
        }
        foreach (var tab in tabs.Where(tab => tab.Pinned)) rows.Children.Add(MakeSpreadTab(space, tab));
        var groups = space.Groups.Where(group => !group.PinFolder).ToArray();
        foreach (var group in groups) AddSpreadGroup(space, group, tabs, rows);
        foreach (var tab in tabs.Where(tab => !tab.IsPin && !groups.Any(group => group.Id == tab.GroupId)))
            rows.Children.Add(MakeSpreadTab(space, tab));
        var add = Design.Button("+  Add new Group", $"Add new Group in {space.Name}", () =>
        {
            if (browser.NewGroupInSpread(space) is { } group)
            {
                group.Name = AskText("New group", group.Name)?.Trim() is { Length: > 0 } typed ? typed : group.Name;
                SpreadChanged();
            }
        });
        add.HorizontalAlignment = HorizontalAlignment.Left;
        rows.Children.Add(add);
        var scroller = new ScrollViewer
        {
            Content = rows, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto
        };
        var offset = spreadVerticalOffsets.GetValueOrDefault(space.Id);
        scroller.Loaded += (_, _) => scroller.ScrollToVerticalOffset(offset);
        scroller.ScrollChanged += (_, _) =>
        {
            if (scroller.IsLoaded) spreadVerticalOffsets[space.Id] = scroller.VerticalOffset;
        };
        layout.Children.Add(scroller);
        AcceptSpreadDrop(panel, space);
        return panel;
    }

    private void AddSpreadGroup(Workspace space, TabGroup group, Tab[] tabs, Panel rows)
    {
        var members = tabs.Where(tab => !tab.IsPin && tab.GroupId == group.Id).ToArray();
        var title = (group.Collapsed ? "▸  " : "▾  ") + group.Name;
        if (group.Collapsed && members.Length > 0) title += $" ({members.Length})";
        var header = Design.Button(title, group.Name, () =>
        {
            if (!IsSpreadSpace(space) || !space.Groups.Contains(group)) return;
            group.Collapsed = !group.Collapsed;
            SpreadChanged();
        });
        header.HorizontalContentAlignment = HorizontalAlignment.Left;
        if (group.FolderColour is int color && ParseColor(SpacePalette.Colour(color)) is { } tint)
        {
            header.BorderBrush = new SolidColorBrush(tint);
            header.BorderThickness = new Thickness(3, 0, 0, 0);
        }
        header.ContextMenu = Design.Menu([("Rename group…", () =>
        {
            if (!IsSpreadSpace(space) || !space.Groups.Contains(group) ||
                AskText("Rename group", group.Name)?.Trim() is not { Length: > 0 } name) return;
            group.Name = name;
            SpreadChanged();
        })]);
        AutomationProperties.SetItemStatus(header, group.Collapsed ? "Folded" : "Open");
        BeginSpreadDrag(header, new SpreadDrag(space, Group: group));
        AcceptSpreadDrop(header, space, group: group);
        rows.Children.Add(header);
        if (group.Collapsed) return;
        foreach (var tab in members)
        {
            var row = MakeSpreadTab(space, tab);
            row.Margin = new Thickness(8, 0, 0, 0);
            rows.Children.Add(row);
        }
    }

    private static TextBlock SpreadLabel(string title)
    {
        var label = Design.Text(title, "Ink", 12);
        label.TextTrimming = TextTrimming.CharacterEllipsis;
        label.VerticalAlignment = VerticalAlignment.Center;
        return label;
    }

    private Button SpreadTabButton(Tab? tab, string title, bool selected, Action open)
    {
        var content = new DockPanel();
        FrameworkElement badge = tab == null ? Design.Icon("\uE718", "Muted", 13) : MakeTabBadge(tab);
        badge.Margin = new Thickness(0, 0, 6, 0);
        DockPanel.SetDock(badge, Dock.Left);
        content.Children.Add(badge);
        content.Children.Add(SpreadLabel(title));
        var button = Design.Button(content, title, open, selected ? "Wash" : null);
        button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        button.Padding = new Thickness(5, 2, 4, 2);
        button.Height = 28;
        if (selected) AutomationProperties.SetItemStatus(button, "Selected");
        return button;
    }

    private FrameworkElement MakeSpreadTab(Workspace space, Tab tab)
    {
        var open = SpreadTabButton(tab, tab.Label, space.Active == tab, () => OpenFromSpread(space, tab));
        var row = new DockPanel { ContextMenu = SpreadTabMenu(space, tab) };
        if (!tab.IsPin)
        {
            var close = Design.Button(Design.Icon("\uE711", "Muted", 9), $"Close {tab.Label}", () => CloseFromSpread(space, tab));
            close.Width = 25;
            close.Height = 26;
            close.Padding = new Thickness(0);
            close.Opacity = 0;
            row.MouseEnter += (_, _) => close.Opacity = 1;
            row.MouseLeave += (_, _) => close.Opacity = close.IsKeyboardFocusWithin ? 1 : 0;
            close.IsKeyboardFocusWithinChanged += (_, _) => close.Opacity = row.IsMouseOver || close.IsKeyboardFocusWithin ? 1 : 0;
            DockPanel.SetDock(close, Dock.Right);
            row.Children.Add(close);
            BeginSpreadDrag(open, new SpreadDrag(space, tab));
            var group = space.Groups.Find(item => item.Id == tab.GroupId && !item.PinFolder);
            AcceptSpreadDrop(open, space, tab, group);
            open.PreviewMouseDown += (_, args) =>
            {
                if (args.ChangedButton != MouseButton.Middle) return;
                args.Handled = true;
                CloseFromSpread(space, tab);
            };
        }
        row.Children.Add(open);
        return row;
    }

    private ContextMenu SpreadTabMenu(Workspace space, Tab tab)
    {
        var choices = new List<(string, Action?)>
        {
            ("Rename tab…", () =>
            {
                if (!IsSpreadSpace(space) || !space.Tabs.Contains(tab) || AskText("Rename tab", tab.Label) is not { } typed) return;
                var name = typed.Trim();
                if (name == tab.Label && tab.Name == null) return;
                tab.Name = name.Length == 0 ? null : name;
                TidyTitleSaw(tab);
                SpreadChanged();
            })
        };
        if (!tab.IsPin) choices.Add(("Close tab", () => CloseFromSpread(space, tab)));
        if (Address.IsBookmark(tab.Url))
        {
            choices.Add(("Copy address", () => CopyAddress(tab.Url)));
            if (ShareAddress(tab) != null) choices.Add(("Share…", () => ShareTabs([tab])));
            choices.Add(("Copy clean address", () => CopyAddress(tab.Url, true)));
            choices.Add(("Duplicate tab", () => { if (OpenFromSpread(space, tab)) OpenTab(tab.Url, tab.Private); }));
            if (!tab.IsPin && !tab.Private)
            {
                choices.Add(("Pin tab", () => PinFromSpread(space, tab, false)));
                if (Prefs.ShowsPinRows) choices.Add(("Pin as row", () => PinFromSpread(space, tab, true)));
            }
        }
        choices.Add((tab.Muted ? "Unmute tab" : "Mute tab", () =>
        {
            if (!IsSpreadSpace(space) || !space.Tabs.Contains(tab)) return;
            if (space == browser.Space) ToggleMute(tab);
            else
            {
                tab.Muted = !tab.Muted;
                if (web.GetValueOrDefault(tab.Id)?.Core is { } core) core.IsMuted = tab.Muted;
                app.Dirty();
            }
            DrawChrome();
        }));
        var menu = Design.Menu(choices);
        if (!tab.IsPin)
        {
            var spaces = new MenuItem { Header = "Move to Space" };
            foreach (var target in browser.Session.Spaces.Where(target => target != space && browser.CanMoveTabInSpread(space, tab, target)))
                spaces.Items.Add(Command(target.Name, () => MoveFromSpread(new SpreadDrag(space, tab), target, null, null)));
            if (spaces.HasItems) menu.Items.Insert(0, spaces);
            var groups = new MenuItem { Header = "Move to Group" };
            foreach (var group in space.Groups.Where(group => !group.PinFolder && group.Id != tab.GroupId))
                groups.Items.Add(Command(group.Name, () => MoveFromSpread(new SpreadDrag(space, tab), space, null, group)));
            groups.Items.Add(Command("New Group", () =>
            {
                if (browser.NewGroupInSpread(space) is { } group) MoveFromSpread(new SpreadDrag(space, tab), space, null, group);
            }));
            if (tab.GroupId != null)
                groups.Items.Add(Command("Remove from Group", () => MoveFromSpread(new SpreadDrag(space, tab), space, null, null)));
            menu.Items.Insert(0, groups);
        }
        return menu;

        static MenuItem Command(string label, Action run)
        {
            var item = new MenuItem { Header = label };
            item.Click += (_, _) => run();
            return item;
        }
    }

    private bool IsSpreadSpace(Workspace space) => spreadSurface != null && browser.Session.Spaces.Contains(space);

    private bool OpenFromSpread(Workspace space, Tab? tab = null, SpacesExport.Pin? pin = null)
    {
        if (!IsSpreadSpace(space) || tab != null && !space.Tabs.Contains(tab) ||
            pin != null && !app.Library(space.Profile).SharedPins.Contains(pin)) return false;
        CloseSpacesSpread();
        var switched = space != browser.Space;
        if (switched) ChangeSpace(space, taking: tab);
        if (pin != null) OpenSharedPin(pin);
        else if (!switched && tab != null) Select(tab);
        (peek ?? ActivePage)?.FocusPage();
        return true;
    }

    private void RenameSpreadSpace(Workspace space)
    {
        if (!IsSpreadSpace(space) || AskText("Rename space", space.Name)?.Trim() is not { Length: > 0 } name || name == space.Name) return;
        space.Name = name;
        SpreadChanged();
    }

    private void PickSpreadIcon(Workspace space, Button anchor)
    {
        var icons = SpaceIcons.Select<(string Symbol, string Name, string Glyph), (string, Action?)>(icon => (icon.Name, () =>
        {
            if (!IsSpreadSpace(space)) return;
            space.Icon = icon.Symbol;
            SpreadChanged();
        }));
        Design.ShowMenu(anchor, Design.Menu(icons));
    }

    private void PinFromSpread(Workspace space, Tab tab, bool listed)
    {
        if (!IsSpreadSpace(space) || !space.Tabs.Contains(tab) || tab.IsPin || tab.Private) return;
        if (space != browser.Space && !OpenFromSpread(space, tab)) return;
        tab.SetPin(true, listed);
        SpreadChanged();
    }

    private void CloseFromSpread(Workspace space, Tab tab)
    {
        if (!IsSpreadSpace(space) || !space.Tabs.Contains(tab) || tab.IsPin) return;
        if (space == browser.Space) { CloseTab(tab, single: true); return; }
        if (!CanCloseDocument(tab) || !browser.CloseInSpread(space, tab)) return;
        ReleasePage(tab);
        SpreadChanged();
    }

    private void SpreadChanged()
    {
        if (Active == null) browser.Open();
        Draw();
        app.Dirty();
    }

    private void BeginSpreadDrag(Button button, SpreadDrag drag)
    {
        Point? start = null;
        button.PreviewMouseLeftButtonDown += (_, args) => start = args.GetPosition(button);
        button.PreviewMouseLeftButtonUp += (_, _) => start = null;
        button.PreviewMouseMove += (_, args) =>
        {
            if (start is not { } origin || args.LeftButton != MouseButtonState.Pressed || !IsSpreadSpace(drag.Space)) return;
            var delta = args.GetPosition(button) - origin;
            if (Math.Abs(delta.X) < SystemParameters.MinimumHorizontalDragDistance &&
                Math.Abs(delta.Y) < SystemParameters.MinimumVerticalDragDistance) return;
            start = null;
            spreadDrag = drag;
            try { DragDrop.DoDragDrop(button, new DataObject(SpreadDragFormat, drag.Space.Id), DragDropEffects.Move); }
            finally { spreadDrag = null; }
        };
    }

    private void AcceptSpreadDrop(FrameworkElement element, Workspace target, Tab? onto = null, TabGroup? group = null)
    {
        element.AllowDrop = true;
        element.DragOver += (_, args) =>
        {
            if (!Accepts(args)) return;
            args.Effects = DragDropEffects.Move;
            args.Handled = true;
        };
        element.Drop += (_, args) =>
        {
            if (!Accepts(args) || spreadDrag == null) return;
            args.Handled = true;
            MoveFromSpread(spreadDrag, target, onto, group);
        };

        bool Accepts(DragEventArgs args)
        {
            if (spreadDrag is not { } drag || !IsSpreadSpace(drag.Space) || !IsSpreadSpace(target) ||
                !args.Data.GetDataPresent(SpreadDragFormat, autoConvert: false)) return false;
            if (drag.Tab is { } tab)
                return tab != onto && (target != drag.Space || onto != null || group != null) &&
                    browser.CanMoveTabInSpread(drag.Space, tab, target);
            if (drag.Group is { } carried) return drag.Space != target || group != null && carried != group;
            return drag.Space != target && drag.Space.Profile == target.Profile;
        }
    }

    private void MoveFromSpread(SpreadDrag drag, Workspace target, Tab? onto, TabGroup? group)
    {
        var source = drag.Space;
        if (!IsSpreadSpace(source) || !IsSpreadSpace(target)) return;
        var crossing = source != target;
        var tabs = drag.Tab is { } tab ? [tab] : drag.Group is { } carried
            ? source.Tabs.Where(item => item.GroupId == carried.Id).ToArray() : [];
        if (crossing && tabs.Any(item => !browser.CanMoveTabInSpread(source, item, target))) return;
        var newProfile = crossing && !source.SharesStore(target);
        if (newProfile && (!tabs.All(CanCloseDocument) || tabs.Any(HasLivePage) && MessageBox.Show(this,
            $"Moved pages reopen with the sign-ins of {target.Name}. Unsaved form entries may be lost. Move these pages?",
            "Move to Space", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) != MessageBoxResult.Yes)) return;

        var moved = drag.Tab != null ? browser.MoveTabInSpread(source, drag.Tab, target, group, onto) : drag.Group != null
            ? browser.MoveGroupInSpread(source, drag.Group, target, group) : browser.MoveSpaceInSpread(source, target);
        if (!moved) return;
        if (crossing)
        {
            foreach (var item in tabs)
            {
                if (newProfile)
                {
                    ReleasePage(item);
                    item.Waiting = true;
                    item.Zoom = null;
                    item.ScrollX = item.ScrollY = 0;
                }
                else CloseStack(item.Id);
            }
        }
        SpreadChanged();
    }
}
