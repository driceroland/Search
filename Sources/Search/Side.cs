using System.Windows.Controls.Primitives;
using System.Windows.Interop;
using FoldGesture = Search.Core.Fold;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private FrameworkElement? addressAnchor;
    private double? draggingWidth;
    private double LiveColumnWidth => draggingWidth ?? Prefs.ColumnWidth;
    private bool DraggedStrip => draggingWidth == null ? Prefs.NarrowStrip : draggingWidth == Metrics.iconColumn;
    private Point dragOrigin;
    private ScrollViewer? tabScroller;
    private double tabScroll;
    private bool icons;
    private bool top;
    private bool barHidden;
    private bool renderTopBar;
    private FoldGesture.Pointer? lastFoldPoint;
    private bool WatchFoldEdge => FoldGesture.EdgeWatched(!top, Prefs.HideSidebarUntilHover, Prefs.FoldStaysPut, hiddenRevealed);

    private void TrackFoldPointer(Point location)
    {
        if (closed || !WatchEdge || !IsActive || !FoldGesture.EdgeBrings(Mouse.LeftButton == MouseButtonState.Pressed ? 1 : 0))
        {
            lastFoldPoint = null;
            return;
        }
        var current = new FoldGesture.Pointer(location.X, location.Y);
        var previous = lastFoldPoint;
        lastFoldPoint = current;
        if (top)
        {
            if (location.Y < 0 || location.Y >= FoldGesture.Edge) return;
            if (previous == null || previous.Value.Y >= FoldGesture.Edge ||
                FoldGesture.Rising(new(previous.Value.X, -previous.Value.Y), new(current.X, -current.Y)))
                ReachEdge(false);
            return;
        }
        var right = Prefs.SidebarOnRight;
        var distance = right ? ActualWidth - current.X : current.X;
        if (IconsAtEdge)
        {
            if (FoldGesture.IconsOpen(false, current.Y >= 0 && current.Y < ActualHeight, distance, 0, 0, false))
                ReachEdge(false);
            return;
        }
        if (Prefs.HideSidebarUntilHover && current.Y >= 0 && current.Y < ActualHeight &&
            distance is >= 0 and < FoldGesture.HiddenEdge)
        {
            ReachEdge(false);
            return;
        }
        if (distance >= FoldGesture.Edge) return;
        var screen = System.Windows.Forms.Screen.FromHandle(new WindowInteropHelper(this).Handle).Bounds;
        var edge = FoldGesture.AgainstScreenEdge(PointToScreen(new Point()).X, PointToScreen(new Point(ActualWidth, 0)).X,
            screen.Left, screen.Right, right);
        if (!FoldGesture.Reveal(previous, current, new(ActualWidth, ActualHeight), right, edge)) return;
        ReachEdge(right ? location.X > ActualWidth : location.X < 0);
    }

    private void DrawChrome()
    {
        if (closed) return;
        var wasVisible = wasColumnVisible == true;
        edgeColumn.Child = null;
        if (tabScroller is not null) tabScroll = top ? tabScroller.HorizontalOffset : tabScroller.VerticalOffset;
        ResetShortcutRows();
        chrome.Children.Clear();
        chrome.RowDefinitions.Clear();
        chrome.ColumnDefinitions.Clear();
        sidebar.Children.Clear();
        page.Children.Clear();
        // Keep the live page in place when only the header or bookmarks change.
        if (cardBody.Children.Count > 1) cardBody.Children.RemoveRange(0, cardBody.Children.Count - 1);
        scene.Children.Clear();
        addressAnchor = null;
        maximizeButton = null;
        top = Prefs.Layout == TabLayout.AcrossTop;
        if (!Prefs.HideSidebarUntilHover || top || Prefs.Sidebar == SidebarState.Hidden) dockedOverride = false;
        if (!WantsEdgeColumn) hiddenRevealed = false;
        icons = !top && !OpeningIcons && (draggingWidth == null ? Prefs.IconColumn : DraggedStrip);
        barHidden = little || RestingFolded;
        UpdateFoldCorners();
        renderTopBar = top && !barHidden;
        var ground = Prefs.DrawPageCard(top, barHidden, fullScreen) ? "Frame" : "Ground";
        Design.Use(chrome, Panel.BackgroundProperty, ground);
        sidebar.Background = Brushes.Transparent;
        AddSpaceWash();

        chrome.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        chrome.RowDefinitions.Add(new RowDefinition());
        if (renderTopBar)
        {
            var strip = MakeTopStrip();
            chrome.Children.Add(strip);
        }

        Grid.SetRow(scene, 1);
        chrome.Children.Add(scene);
        scene.ColumnDefinitions.Clear();
        var sideWidth = LiveColumnWidth;
        if (OpeningIcons)
        {
            var space = new GridLength(Design.IconColumn + 4);
            var rest = new GridLength(1, GridUnitType.Star);
            scene.ColumnDefinitions.Add(new ColumnDefinition { Width = Prefs.SidebarOnRight ? rest : space });
            scene.ColumnDefinitions.Add(new ColumnDefinition { Width = Prefs.SidebarOnRight ? space : rest });
            Grid.SetColumn(page, Prefs.SidebarOnRight ? 0 : 1);
        }
        else if (!top && !barHidden)
        {
            var left = !Prefs.SidebarOnRight;
            scene.ColumnDefinitions.Add(new ColumnDefinition { Width = left ? new GridLength(icons ? Design.IconColumn : sideWidth) : new GridLength(1, GridUnitType.Star) });
            scene.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(4) });
            scene.ColumnDefinitions.Add(new ColumnDefinition { Width = left ? new GridLength(1, GridUnitType.Star) : new GridLength(icons ? Design.IconColumn : sideWidth) });
            Grid.SetColumn(sidebar, left ? 0 : 2);
            Grid.SetColumn(page, left ? 2 : 0);
            scene.Children.Add(sidebar);
            var grip = new Thumb { Width = 4, Cursor = Cursors.SizeWE, Background = Brushes.Transparent };
            var gripSurface = new FrameworkElementFactory(typeof(Border));
            gripSurface.SetValue(Border.BackgroundProperty, Brushes.Transparent);
            grip.Template = new ControlTemplate(typeof(Thumb)) { VisualTree = gripSurface };
            double grabbed = 0, pointer = 0;
            grip.PreviewMouseDoubleClick += (_, args) =>
            {
                args.Handled = true;
                Prefs.HoldSidebar(Metrics.side);
                app.PreferencesChanged();
            };
            grip.DragStarted += (_, _) =>
            {
                grabbed = icons ? Metrics.narrowLine - SideBar.stripPull : sideWidth;
                pointer = Mouse.GetPosition(this).X;
                Mouse.OverrideCursor = Cursors.SizeWE;
            };
            grip.DragDelta += (_, _) =>
            {
                var wanted = grabbed + (Mouse.GetPosition(this).X - pointer) * (left ? 1 : -1);
                var held = SideBar.held(wanted, Prefs.NarrowsToIcons);
                var current = held.width ?? Metrics.iconColumn;
                if (current == LiveColumnWidth) return;
                var crossed = held.narrow != icons;
                draggingWidth = current;
                scene.ColumnDefinitions[left ? 0 : 2].Width = new GridLength(current);
                if (!crossed) return;
                // Keep the thumb in the tree so mouse capture survives the change of orientation.
                icons = held.narrow;
                tabScroll = tabScroller?.VerticalOffset ?? 0;
                addressAnchor = null;
                sidebar.Children.Clear();
                MakeSidebar();
            };
            grip.DragCompleted += (_, args) =>
            {
                Mouse.OverrideCursor = null;
                if (!args.Canceled && draggingWidth.HasValue) Prefs.HoldSidebar(draggingWidth.Value);
                draggingWidth = null;
                app.PreferencesChanged();
            };
            Grid.SetColumn(grip, 1);
            scene.Children.Add(grip);
            MakeSidebar();
        }
        else
        {
            scene.ColumnDefinitions.Add(new ColumnDefinition());
            Grid.SetColumn(page, 0);
        }
        scene.Children.Add(page);
        if (WatchEdge && !IconsAtEdge)
        {
            var reveal = new Border { Background = Brushes.Transparent, ToolTip = "Show tabs" };
            if (top) { reveal.Height = 5; reveal.VerticalAlignment = VerticalAlignment.Top; }
            else
            {
                reveal.Width = Prefs.HideSidebarUntilHover ? FoldGesture.ScreenEdge : FoldGesture.Edge;
                reveal.HorizontalAlignment = Prefs.SidebarOnRight ? HorizontalAlignment.Right : HorizontalAlignment.Left;
            }
            reveal.MouseEnter += (_, _) => ReachEdge(false);
            Grid.SetColumnSpan(reveal, Math.Max(1, scene.ColumnDefinitions.Count));
            scene.Children.Add(reveal);
        }

        DockWebPanel(beforeToolbar: true);
        if (!little && Prefs.Toolbar && !PaneToolbarsShown)
        {
            var field = MakePageToolbar();
            DockPanel.SetDock(field, Dock.Top);
            cardBody.Children.Insert(cardBody.Children.Count - 1, field);
        }
        if (!little && !browser.HidesPins && Prefs.BookmarksBarForTab(barHidden, Active?.Url is null or Address.Blank) &&
            (Library.Bookmarks.Count > 0 || Library.BookmarkFolders.Count > 0))
        {
            var bar = MakeBookmarksBar();
            DockPanel.SetDock(bar, Dock.Top);
            cardBody.Children.Insert(cardBody.Children.Count - 1, bar);
        }
        DockPanel.SetDock(accessory, Dock.Right);
        DockWebPanel(beforeToolbar: false);
        page.Children.Add(accessory);
        var card = Prefs.DrawPageCard(top, barHidden, fullScreen);
        stageCard.Margin = card ? new Thickness(0, Design.CardGap, Design.CardGap, Design.CardGap) : new Thickness(0);
        if (card && Prefs.SidebarOnRight)
            stageCard.Margin = new Thickness(Design.CardGap, Design.CardGap, 0, Design.CardGap);
        stageCard.SetCard(card ? Design.CardRadius : 0);
        Design.Use(stageCard, Border.BackgroundProperty, "Ground");
        stageCard.AllowDrop = true;
        stageCard.Drop -= DropOnPage;
        stageCard.Drop += DropOnPage;
        ArrangeWebInspector();
        ArrangeDeveloperLite();
        page.Children.Add(stageCard);
        if (barHidden && !little && !browser.HidesPins) AddDownloadDoor(downloadEdge);
        if (little && !fullScreen)
        {
            var littleHeader = MakeTopStrip();
            chrome.Children.Add(littleHeader);
        }
        PresentFold(wasVisible);
        if (Active is { } homeTab && UsesSpaceHome(homeTab)) PaintSpaceHome();
        else PaintHomeChrome();
        RestoreHints();
        ApplySpacesSpreadLayout();
    }

    private FrameworkElement MakeTopStrip()
    {
        if (LittlePreview) return MakeLittleStrip();
        var strip = new DockPanel { Margin = new Thickness(8, 0, 8, 0), Height = Prefs.CompactTabStrip ? 36 : 52 };
        var controls = MakeWindowControls(false);
        if (controls.Children.Count != 0) controls.Margin = new Thickness(6.5, 0, 16.5, 0);
        DockPanel.SetDock(controls, Dock.Left);
        strip.Children.Add(controls);
        if (WebsitePopup)
        {
            var title = DragArea();
            var site = ActivePage?.Source;
            title.Children.Add(Design.Text(site is { Scheme: "http" or "https" } ?
                Address.WithoutCredentials(site).GetLeftPart(UriPartial.Authority) : "Search", "Muted"));
            strip.Children.Add(title);
            return strip;
        }
        var nav = MakeNav(false);
        DockPanel.SetDock(nav, Prefs.NavigationOnLeft ? Dock.Left : Dock.Right);
        strip.Children.Add(nav);
        var tools = ToolButton("gearshape", "Search menu", ShowMainMenu);
        DockPanel.SetDock(tools, Dock.Right);
        strip.Children.Add(tools);
        if (!browser.HidesPins) AddDownloadDoor(strip, Dock.Right);
        if (!little)
        {
            void AtEnd(FrameworkElement item)
            {
                DockPanel.SetDock(item, Dock.Right);
                strip.Children.Add(item);
            }
            if (!browser.HidesPins && !Prefs.HideProfileButton && !PrivateWindow) AtEnd(ToolButton("person.crop.circle", "Profiles", ShowProfiles));
            if (!browser.HidesPins && !Prefs.HideBookmarksButton) AtEnd(ToolButton("bookmark", "Bookmarks", _ => ShowLibrary(LibraryPage.Bookmarks)));
            if (ExtensionButtonsVisible && !Prefs.HideExtensionsButton) AtEnd(ExtensionButton());
            foreach (var button in PinnedExtensions()) AtEnd(button);
        }
        if (little)
        {
            var label = DragArea();
            label.Children.Add(Design.Text(Active?.Label ?? "Search", "Muted"));
            strip.Children.Add(label);
            return strip;
        }
        if (Prefs.AlwaysShowAddress)
        {
            var field = MakeRestingAddress();
            field.Margin = new Thickness(0, 0, AddressLine.After, 0);
            field.Width = Prefs.AddressLineWidth;
            DockPanel.SetDock(field, Dock.Left);
            strip.Children.Add(field);
        }
        var tabs = MakeTabList(horizontal: true);
        strip.Children.Add(tabs);
        return strip;
    }

    private void MakeSidebar()
    {
        var iconHeader = icons || OpeningIcons;
        sidebar.Margin = iconHeader ? new Thickness(5, 6, 5, 6) : new Thickness(9, 6, 5, 6);
        SetSidebarBrushes();

        var header = new DockPanel { Margin = new Thickness(0, 0, 0, 6), MinHeight = iconHeader ? 0 : 40 };
        header.AllowDrop = true;
        header.Background = Brushes.Transparent;
        header.Drop += (_, args) =>
        {
            if (browser.HidesPins || DraggedTab(args) is not { } tab || !browser.DropTab(tab, DropZone.Squares, 0)) return;
            args.Handled = true;
            Draw();
            app.Dirty();
        };
        var buttons = MakeWindowControls(iconHeader);
        if (buttons.Children.Count != 0)
            buttons.Margin = iconHeader ? new Thickness(0, 4.5, 0, 0) : new Thickness(5.5, 0, 0, 0);
        DockPanel.SetDock(buttons, iconHeader ? Dock.Top : Dock.Left);
        header.Children.Add(buttons);
        const double controlWidth = 26;
        const double controlGap = 4;
        var navigation = MakeNav(false);
        var doors = Prefs.Toolbar ? 0 : navigation.Children.Count;
        var navWidth = doors * controlWidth + Math.Max(0, doors - 1) * controlGap;
        var puzzleWidth = ExtensionButtonsVisible && !Prefs.HideExtensionsButton && AddressInColumn &&
            Prefs.ExtensionsAtTop && !Prefs.ButtonsAtTop ? controlWidth : 0;
        var hasLights = buttons.Children.Count > 0;
        var available = LiveColumnWidth - 20;
        var below = navWidth > 0 && available - navWidth - puzzleWidth < (hasLights ? 70 : 0);
        var free = available - (below ? 0 : navWidth) - puzzleWidth;
        var showFold = Prefs.ShowSidebarButton && !iconHeader &&
            free - controlWidth - controlGap >= (hasLights ? 72 : 0);
        var foldWidth = showFold ? controlWidth + controlGap : 0;
        var captionWidth = hasLights ? Math.Clamp(free - foldWidth, 0, 80) : 0;
        if (hasLights && !iconHeader)
        {
            var measured = buttons.Children.OfType<Button>()
                .Sum(button => button.Width + button.Margin.Left + button.Margin.Right) + buttons.Margin.Left;
            buttons.Margin = new Thickness(buttons.Margin.Left, 0, Math.Max(0, captionWidth + 1 - measured), 0);
        }
        var room = available - captionWidth - foldWidth;
        if (showFold)
        {
            var fold = Design.Button(Symbols.Draw(Prefs.SidebarOnRight ? "sidebar.right" : "sidebar.left", size: 14), "Fold or show tabs (Ctrl+S)", Fold);
            SizeControl(fold);
            fold.Margin = new Thickness(0, 0, controlGap, 0);
            DockPanel.SetDock(fold, Dock.Left);
            header.Children.Add(fold);
        }
        Panel? secondRow = null;
        if (!iconHeader && !Prefs.Toolbar)
        {
            for (int i = 0; i < navigation.Children.Count; i++)
            {
                var button = (Button)navigation.Children[i];
                SizeControl(button);
                button.Margin = new Thickness(i == 0 ? 0 : controlGap, 0, 0, 0);
            }
            if (!below)
            {
                navigation.VerticalAlignment = VerticalAlignment.Center;
                DockPanel.SetDock(navigation, Dock.Left);
                header.Children.Add(navigation);
                room -= navWidth;
            }
            else if (Prefs.EvenNavigation && navigation.Children.Count > 1)
            {
                var evenly = new UniformGrid { Rows = 1, Margin = new Thickness(-2, 0, -2, 3) };
                var items = navigation.Children.Cast<FrameworkElement>().ToArray();
                navigation.Children.Clear();
                foreach (var item in items)
                {
                    item.Width = double.NaN;
                    item.Margin = new Thickness(2, 0, 2, 0);
                    evenly.Children.Add(item);
                }
                secondRow = evenly;
            }
            else secondRow = navigation;
        }
        PlaceToolbarButtons(secondRow == null && !iconHeader ? room : 0);
        if (buttonsUp && !browser.HidesPins)
        {
            AddDownloadDoor(header, Dock.Right);
            if (!Prefs.HideBookmarksButton)
            {
                var bookmarks = ToolButton("bookmark", "Bookmarks", _ => ShowLibrary(LibraryPage.Bookmarks));
                DockPanel.SetDock(bookmarks, Dock.Right);
                header.Children.Add(bookmarks);
            }
        }
        if (puzzleAtTop && !ExtensionsInToolbar)
        {
            var puzzle = ExtensionButton();
            DockPanel.SetDock(puzzle, Dock.Right);
            header.Children.Add(puzzle);
        }
        var grab = DragArea();
        grab.MinWidth = 6;
        header.Children.Add(grab);
        DockPanel.SetDock(header, Dock.Top);
        sidebar.Children.Add(header);
        if (secondRow != null)
        {
            DockPanel.SetDock(secondRow, Dock.Top);
            sidebar.Children.Add(secondRow);
        }
        if (iconHeader && !Prefs.Toolbar && (!DraggedStrip || Prefs.StripNavigation))
        {
            var nav = MakeNav(true);
            nav.Margin = new Thickness(0, 0, 0, 4);
            DockPanel.SetDock(nav, Dock.Top);
            sidebar.Children.Add(nav);
        }
        if (Prefs.AlwaysShowAddress && !Prefs.AddressAbovePage && !iconHeader)
        {
            var field = WithExtensionPins(MakeRestingAddress(inColumn: true, height: Prefs.RoomyTabs ? 36 : 28));
            field.Margin = new Thickness(1, 0, 1, 6);
            DockPanel.SetDock(field, Dock.Top);
            sidebar.Children.Add(field);
        }

        var foot = MakeFoot();
        DockPanel.SetDock(foot, Dock.Bottom);
        sidebar.Children.Add(foot);
        AddPlayerRows();
        sidebar.Children.Add(MakeTabList(horizontal: false));

        static void SizeControl(Button button)
        {
            button.Width = controlWidth;
            button.MinHeight = button.Height = controlWidth;
            button.Padding = new Thickness(0);
        }
    }

    private bool ArcColumn => Prefs.ArcSidebar && !top && !icons && !OpeningIcons;

    private void SetSidebarBrushes()
    {
        var dark = Design.IsDark(Prefs.Look);
        var space = browser.Space;
        var bold = space.Strength == SpaceStrength.Bold &&
            (space.Gradient is { Drawn.Length: >= 2 } || Paint(space.Color) != null);
        var frame = Prefs.DrawPageCard(top, barHidden, fullScreen) && !hiddenRevealed;
        var arc = ArcColumn;
        // Design.swift's Greys retain the underlying space colour, including
        // beneath an icon column. The frame and the page have different bases.
        var wash = Shade(.063, .073, .0628, .0865, .10, .28);
        var hover = Shade(.035, .045, .0419, .0595, .06, .16);
        var tile = Shade(.063 * .55, .073 * .55, .0314, .0432, .07, .20);
        var live = Shade(.10, .112, .0995, .1243, .16, .42);
        var muted = Shade(.45, .5281, .4241, .5459, .66, .82);
        var faint = Shade(.17, .236, .1309, .2649, .42, .62);
        var ink = dark ? (byte)0xed : (byte)0x17;
        Set("Tile", tile);
        Set("Wash", wash);
        Set("Hover", hover);
        Set("Muted", muted);
        Set("Faint", faint);
        Set("Hairline", Shade(.09, .10, .09, .10, .14, .24));
        Set("RowLive", arc ? Tint(dark ? .16 : .92, 255) : bold ? (Brush)FindResource("Ground") : wash, "Wash");
        Set("RowHover", arc ? Tint(dark ? .07 : .045) : hover, "Hover");
        Set("RowText", arc ? Tint(.76, ink) : muted, "Muted");
        Set("QuietText", arc ? Tint(.68, ink) : faint, "Faint");
        Set("RowHoverText", Tint(arc ? .92 : .70, ink), "Ink");
        Set("PinRest", arc ? Tint(dark ? .08 : .45, 255) : tile, "Tile");
        Set("PinLive", arc ? Tint(dark ? .18 : .92, 255) : live, "Wash");
        Set("PinHover", arc ? Tint(dark ? .14 : .72, 255) : wash, "Hover");

        Brush Shade(double light, double dim, double lightFrame, double darkFrame, double lightBold, double darkBold) =>
            Tint(bold ? dark ? darkBold : lightBold : frame ? dark ? darkFrame : lightFrame : dark ? dim : light);

        SolidColorBrush Tint(double opacity, byte? grey = null)
        {
            var channel = grey ?? (dark ? (byte)255 : (byte)0);
            var brush = new SolidColorBrush(Color.FromArgb((byte)Math.Round(255 * opacity), channel, channel, channel));
            brush.Freeze();
            return brush;
        }

        void Set(string key, Brush value, string? fallback = null) =>
            sidebar.Resources[key] = SystemParameters.HighContrast ? FindResource(fallback ?? key) : value;
    }

    private Grid DragArea(bool newTab = false)
    {
        var area = new Grid { Background = Brushes.Transparent, MinHeight = 24 };
        area.MouseLeftButtonDown += (_, args) =>
        {
            if (args.ClickCount == 2)
            {
                if (newTab && !Prefs.DoubleClickTitleBar) LaunchNewTab(); else ToggleMaximize();
                args.Handled = true;
            }
            else if (args.LeftButton == MouseButtonState.Pressed && (!newTab || top || !Prefs.ColumnStill))
            {
                try { if (!fullScreen) DragMove(); }
                catch (InvalidOperationException) { }
            }
        };
        if (newTab && OffersPinless)
            area.ContextMenu = Design.Menu([(browser.PinlessTitle, TogglePinless)]);
        else
            area.MouseRightButtonUp += (_, _) => SystemCommands.ShowSystemMenu(this, PointToScreen(Mouse.GetPosition(this)));
        return area;
    }

    private StackPanel MakeNav(bool compact)
    {
        var nav = new StackPanel { Orientation = compact ? Orientation.Vertical : Orientation.Horizontal };
        var back = Design.Button(Symbols.Draw("chevron.left", size: 14), "Back (Ctrl+[)", () => _ = StepPage(true, peek ?? ActivePage));
        var forward = Design.Button(Symbols.Draw("chevron.right", size: 14), "Forward (Ctrl+])", () => _ = StepPage(false, peek ?? ActivePage));
        back.IsEnabled = CanStep(true);
        forward.IsEnabled = CanStep(false);
        var busy = peek?.Loading ?? (ActivePage?.Loading == true || MarkdownOpening);
        var reload = Design.Button(Symbols.Draw(busy ? "xmark" : "arrow.clockwise", size: 14), busy ? "Stop loading" : "Reload (Ctrl+R)",
            () => { if (busy) StopLoading(); else ExecuteCommand("reload"); });
        reload.ContextMenu = Design.Menu([("Reload from origin", () => ExecuteCommand("reloadOrigin"))]);
        if (Prefs.ShowBack) nav.Children.Add(back);
        if (Prefs.ShowForward) nav.Children.Add(forward);
        if (Prefs.ShowReload) nav.Children.Add(reload);
        return nav;
    }

    private FrameworkElement MakeKeepLine()
    {
        var separator = new Grid { Height = 18, Background = Brushes.Transparent };
        var line = Design.Line();
        line.Margin = new Thickness(10, 0, 10, 0);
        line.VerticalAlignment = VerticalAlignment.Center;
        if (browser.Closing(TabCloseAction.Clear).Length > 0)
        {
            var label = new StackPanel { Orientation = Orientation.Horizontal };
            if (!ArcColumn)
            {
                var arrow = Symbols.Draw("arrow.right", "Muted", 8);
                arrow.RenderTransformOrigin = new Point(.5, .5);
                arrow.RenderTransform = new RotateTransform(90);
                arrow.Margin = new Thickness(0, 0, 3, 0);
                label.Children.Add(arrow);
            }
            label.Children.Add(Design.Text("Clear", "Muted", 11));
            var clear = Design.Button(label, "Clear loose tabs", ClearLooseTabs, ArcColumn ? "Tile" : null);
            clear.Tag = new CornerRadius(5);
            clear.MinHeight = 0;
            clear.Padding = ArcColumn ? new Thickness(6, 0, 6, 0) : new Thickness(0);
            clear.Margin = new Thickness(0, 0, 10, 0);
            clear.Opacity = 0;
            clear.IsHitTestVisible = false;
            void Reveal()
            {
                var shown = separator.IsMouseOver || clear.IsKeyboardFocused;
                clear.IsHitTestVisible = shown;
                AddressMotion.Fade(clear, shown ? 1 : 0, Prefs);
                line.Margin = new Thickness(10, 0, shown ? clear.ActualWidth + 16 : 10, 0);
            }
            separator.MouseEnter += (_, _) => Reveal();
            separator.MouseLeave += (_, _) => Reveal();
            clear.IsKeyboardFocusedChanged += (_, _) => Reveal();
            clear.SizeChanged += (_, _) => Reveal();
            clear.HorizontalAlignment = HorizontalAlignment.Right;
            separator.Children.Add(clear);
        }
        separator.Children.Add(line);
        return separator;
    }

    private static void ApplyHoverInk(Button button, string key)
    {
        // Only the quiet text changes. A close button inside the row keeps its own ink.
        button.MouseEnter += (_, _) => button.Resources[key] = button.FindResource("RowHoverText");
        button.MouseLeave += (_, _) => button.Resources.Remove(key);
    }

    private FrameworkElement MakeTabList(bool horizontal)
    {
        var list = new StackPanel { Orientation = horizontal ? Orientation.Horizontal : Orientation.Vertical };
        var tabs = LocalTabs().Where(item => !item.Pinned || browser.PinUnit(item)[0] == item).ToArray();
        var pinned = tabs.Where(tab => tab.Pinned && (!Prefs.ShowsPinRows || !tab.PinnedAsRow)).ToArray();
        var listed = tabs.Where(tab => tab.Pinned && tab.PinnedAsRow && Prefs.ShowsListedPinTiles &&
            (!Prefs.PinFolders || tab.GroupId is null)).ToArray();
        if (horizontal)
        {
            if (!PrivateWindow && !browser.HidesPins) foreach (var pin in Library.SharedPins) list.Children.Add(SharedPinButton(pin));
            foreach (var tab in pinned) list.Children.Add(MakeTabRow(tab, compact: true, pinned: true));
        }
        else if (!PrivateWindow)
        {
            if (!browser.HidesPins)
            {
                if (Prefs.SideBookmarks) AddSideBookmarks(list);
                var pins = Library.SharedPins.Select(SharedPinButton).Concat(pinned.Select(tab => MakeTabRow(tab, true, true))).ToList();
                if (pins.Count > 0) AddSquares(pins, false);
            }
            if (Prefs.UsesSpaces && Prefs.SpaceHeading && !icons && !OpeningIcons) list.Children.Add(SpaceHeading());
            if (listed.Length > 0) AddSquares(listed.Select(tab => MakeTabRow(tab, true, true, listedTile: true)).ToList(), true);
        }

        void AddSquares(List<Button> buttons, bool bare)
        {
            if (!icons && !OpeningIcons) list.Children.Add(PinGrid(buttons, bare));
            else foreach (var button in buttons) list.Children.Add(button);
        }

        var renderedGroups = new HashSet<Guid>();
        var addAtTop = !horizontal && Prefs.NewTabPosition == NewTabPlacement.Top;
        var newTabSlot = -1;
        var rows = tabs.Except(pinned).Except(listed).OrderByDescending(tab => tab.Pinned)
            .ThenByDescending(tab => addAtTop && !tab.Pinned && tab.GroupId != null).ToArray();
        var groups = browser.Space.Groups.DistinctBy(group => group.Id).ToDictionary(group => group.Id);
        var childrenByGroup = groups.Values.ToLookup(group => group.ParentId);
        var tabsByGroup = rows.ToLookup(tab => tab.GroupId);
        var showingPinned = !PrivateWindow && !browser.HidesPins && (pinned.Length != 0 || Library.SharedPins.Count != 0 || Prefs.ShowsPinRows);
        if (!PrivateWindow && !browser.HidesPins && Prefs.ShowsPinRows && Prefs.PinFolders)
            foreach (var group in childrenByGroup[null].Where(item => item.PinFolder)) AddGroup(group, 0);
        foreach (var tab in rows)
        {
            if (!tab.Pinned && showingPinned && !horizontal && !icons && !OpeningIcons)
            {
                if (Prefs.ShowsPinRows)
                {
                    list.Children.Add(MakeKeepLine());
                }
                else list.Children.Add(Design.Line());
                showingPinned = false;
            }
            else if (tab.Pinned) showingPinned = true;
            if ((!tab.Pinned || Prefs.PinFolders) && tab.GroupId is Guid id && groups.TryGetValue(id, out var group))
            {
                var parents = new HashSet<Guid> { group.Id };
                while (group.ParentId is Guid parentId && parents.Add(parentId) && groups.TryGetValue(parentId, out var parent))
                    group = parent;
                AddGroup(group, 0);
                continue;
            }
            if (addAtTop && !tab.Pinned && newTabSlot < 0) newTabSlot = list.Children.Count;
            if (!AddSplitRow(list, tab)) list.Children.Add(MakeTabRow(tab, compact: icons, pinned: false));
        }
        var addLine = new StackPanel { Orientation = Orientation.Horizontal };
        var quiet = horizontal ? "Faint" : "QuietText";
        var plus = Symbols.Draw("plus", quiet, ArcColumn ? 11.5 : 10);
        addLine.Children.Add(new Border { Width = 15, Child = plus });
        if (!icons && !horizontal)
        {
            var title = Design.Text("New tab", quiet, Prefs.RoomyTabs ? 14 : 12.5);
            title.Margin = new Thickness(ArcColumn ? 10 : 8, 0, 0, 0);
            addLine.Children.Add(title);
        }
        var add = Design.Button(addLine, "New tab (Ctrl+T)", LaunchNewTab);
        add.HorizontalContentAlignment = icons || horizontal ? HorizontalAlignment.Center : HorizontalAlignment.Left;
        if (icons) add.Width = 33;
        if (!horizontal)
        {
            add.Height = icons || OpeningIcons ? Metrics.iconTile : SidebarRowHeight;
            add.Tag = new CornerRadius(ArcColumn ? 10 : 9);
            add.Padding = new Thickness(icons ? 0 : 9, 0, 0, 0);
            ApplyHoverInk(add, quiet);
        }
        AllowEndDrop(add);
        if (!browser.HidesPins)
            add.ContextMenu = Design.Menu([("New Folder", () => CreatePinFolder()), ("New Live Folder…", () => AskForFeed())]);
        if (!Prefs.HideNewTabButton)
        {
            if (newTabSlot < 0) list.Children.Add(add);
            else list.Children.Insert(newTabSlot, add);
        }
        var grab = DragArea(newTab: true);
        AllowEndDrop(grab);
        if (horizontal) grab.MinWidth = Metrics.tabRowHold; else grab.MinHeight = 36;
        var run = new DockPanel();
        DockPanel.SetDock(list, horizontal ? Dock.Left : Dock.Top);
        run.Children.Add(list);
        run.Children.Add(grab);

        var scroller = new ScrollViewer
        {
            Content = run, HorizontalScrollBarVisibility = horizontal ? ScrollBarVisibility.Hidden : ScrollBarVisibility.Disabled,
            VerticalScrollBarVisibility = horizontal ? ScrollBarVisibility.Disabled : ScrollBarVisibility.Auto,
            PanningMode = horizontal ? PanningMode.HorizontalOnly : PanningMode.VerticalOnly
        };
        if (!horizontal) ScrollbarAdorner.UseColumnRail(scroller);
        scroller.Loaded += (_, _) =>
        {
            if (horizontal) scroller.ScrollToHorizontalOffset(tabScroll);
            else scroller.ScrollToVerticalOffset(tabScroll);
        };
        AttachTabGestures(scroller, horizontal);
        System.Windows.Automation.AutomationProperties.SetName(scroller, "Tab list");
        tabScroller = scroller;
        return scroller;

        void AllowEndDrop(FrameworkElement target, TabGroup? group = null)
        {
            target.AllowDrop = true;
            target.Drop += (_, args) =>
            {
                if (group is null && DraggedFolder(args) is { } folder)
                {
                    if (PinTree.Move(browser.Space, folder.Id, null)) FolderChanged();
                    args.Handled = true;
                    return;
                }
                if (DraggedTab(args) is not { } moved) return;
                var zone = group?.PinFolder == true ? DropZone.Listed : DropZone.Loose;
                if (!browser.DropTab(moved, zone, int.MaxValue, group?.Id)) return;
                args.Handled = true;
                Draw();
                app.Dirty();
            };
        }

        void AddGroup(TabGroup group, int depth)
        {
            if (depth >= 64 || !renderedGroups.Add(group.Id)) return;
            var groupRow = MakeSectionHeading(group, depth, horizontal, icons, tabsByGroup[group.Id].FirstOrDefault());
            shortcutRows[group.Id] = groupRow;
            AllowEndDrop(groupRow, group);
            list.Children.Add(groupRow);
            if (group.IsLive)
            {
                if (!group.Collapsed)
                    foreach (var post in group.Items ?? [])
                    {
                        if (Feed.Address(post.Link) is not { } link) continue;
                        list.Children.Add(MakeFeedFolderRow(post, link, depth + 1, horizontal, icons));
                    }
                return;
            }
            if (group.Collapsed)
            {
                if (group.PinFolder)
                {
                    foreach (var member in rows.Where(row => browser.ShowInFoldedFolder(row, group, item =>
                                 web.GetValueOrDefault(item.Id)?.Core is { IsSuspended: false })))
                        list.Children.Add(MakeTabRow(member, compact: icons, pinned: false, inGroup: true));
                }
                return;
            }
            foreach (var child in childrenByGroup[group.Id]) AddGroup(child, depth + 1);
            foreach (var member in tabsByGroup[group.Id])
            {
                if (AddSplitRow(list, member, group, depth)) continue;
                var row = MakeTabRow(member, compact: icons, pinned: false, inGroup: true);
                if (!horizontal && !icons)
                    row.Margin = new Thickness(group.PinFolder ? (depth + 1) * PinFolderIndent : Math.Min(depth, 4) * 9, 0, 0, 1);
                if (!horizontal && !group.PinFolder && ParseColor(SpacePalette.Colour(group.FolderColour ?? 1)) is { } accent)
                {
                    row.BorderBrush = new SolidColorBrush(accent);
                    row.BorderThickness = new Thickness(3, 0, 0, 0);
                }
                list.Children.Add(row);
            }
            if (!horizontal && !icons && !group.PinFolder && Prefs.ShowGroupColourBelowTabs &&
                group.FolderColour is > 0 && tabsByGroup[group.Id].Any() &&
                ParseColor(SpacePalette.Colour(group.FolderColour.Value)) is { } colour)
            {
                var inset = new Border
                {
                    Background = new SolidColorBrush(colour), Opacity = .38, Height = 4,
                    CornerRadius = new CornerRadius(0, 0, 4, 4), IsHitTestVisible = false
                };
                System.Windows.Automation.AutomationProperties.SetAutomationId(inset, "GroupInset-" + group.Id);
                list.Children.Add(inset);
            }
        }
    }

    private Button MakeTabRow(Tab tab, bool compact, bool pinned, bool inGroup = false, bool listedTile = false, bool splitMember = false)
    {
        var selected = tab == Active || browser.Selection.Contains(tab.Id) ||
            tab.Pinned && Active is { } current && browser.PinUnit(tab).Contains(current);
        var row = new DockPanel { LastChildFill = true };
        var badge = WithUnreadBadge(tab, PinnedIconPlate(MakeTabBadge(tab, tile: pinned), pinned));
        var openedIcon = OpeningIcons && !splitMember;
        var iconPill = openedIcon && Prefs.OpenedIconPills;
        var mark = iconPill ? badge : WithSpeaker(tab, badge, pinned || compact || openedIcon);
        if ((compact || openedIcon) && tab.Popups.Requests.Count > 0)
        {
            var tile = new Grid();
            tile.Children.Add(mark);
            var sign = PopupSign(tab);
            sign.HorizontalAlignment = HorizontalAlignment.Right;
            sign.VerticalAlignment = VerticalAlignment.Bottom;
            sign.Margin = new Thickness(0, 0, -4, -4);
            tile.Children.Add(sign);
            mark = tile;
        }
        var plainNewTab = !compact && !openedIcon && !pinned && !top && !tab.Private && tab.Url == Address.Blank;
        if (!plainNewTab)
        {
            DockPanel.SetDock(mark, Dock.Left);
            row.Children.Add(mark);
        }
        if (!pinned && PinIconHome.Wandered(tab))
        {
            badge.ToolTip = "Back to pinned page";
            var original = badge.Child;
            badge.MouseEnter += (_, _) => badge.Child = Symbols.Draw("arrow.uturn.backward", "Muted", 11);
            badge.MouseLeave += (_, _) => badge.Child = original;
            badge.PreviewMouseLeftButtonDown += (_, args) =>
            {
                if (Keyboard.Modifiers != ModifierKeys.None) return;
                args.Handled = true;
                GoToPinHome(tab);
            };
            if (Prefs.PinSlash && !compact && !openedIcon)
            {
                var slash = Design.Text(" /", "Muted");
                DockPanel.SetDock(slash, Dock.Left);
                row.Children.Add(slash);
            }
        }
        if (!compact && !openedIcon)
        {
            var delete = tab.Pinned && Prefs.PinCrossDeletes;
            var close = Design.Button(Symbols.Draw(tab.Pinned && !delete ? "minus" : "xmark", "Muted", 8),
                (delete ? "Delete pin " : "Close ") + tab.Label, () => CloseTab(tab, single: delete, deletePin: delete));
            if (!PinIconHome.ShowsClose(tab.Pinned, !CanCloseTab(tab), delete))
                close.Visibility = Visibility.Collapsed;
            close.Width = 20;
            close.MinHeight = 19;
            close.Padding = new Thickness(0);
            close.Opacity = 0;
            DockPanel.SetDock(close, Dock.Right);
            row.Children.Add(close);
            if (PeeksFor(tab).Count > 0)
            {
                var peekBadge = Design.Button(Symbols.Draw("eye", "Muted", 11), "Peek on " + tab.Label, () =>
                {
                    if (peekFrom == tab.Id && Prefs.PeekOverview) ShowPeekOverview();
                    else if (PeeksFor(tab).LastOrDefault() is { } page) BringPeekToFront(tab, page);
                });
                peekBadge.Padding = new Thickness(3, 0, 3, 0);
                DockPanel.SetDock(peekBadge, Dock.Right);
                row.Children.Add(peekBadge);
            }
            if (tab.Popups.Requests.Count > 0)
            {
                var sign = PopupSign(tab);
                DockPanel.SetDock(sign, Dock.Right);
                row.Children.Add(sign);
            }
            row.MouseEnter += (_, _) => close.Opacity = 1;
            row.MouseLeave += (_, _) => { if (!close.IsKeyboardFocused) close.Opacity = 0; };
            close.IsKeyboardFocusedChanged += (_, _) => close.Opacity = close.IsKeyboardFocused || row.IsMouseOver ? 1 : 0;
            var showAddress = selected && Prefs.ShowAddressOnActiveTab && Address.IsBookmark(tab.Url);
            var brush = selected || Prefs.HighContrastTabs ? "Ink" : top ? "Muted" : "RowText";
            var sleeping = tab.Pinned ? PinLooksAsleep(tab) : tab.PutDown ||
                web.TryGetValue(tab.Id, out var target) && target.Core?.IsSuspended == true;
            if (Prefs.DimSleepingTabs && sleeping && !selected && top) brush = "Faint";
            var label = Design.Text(showAddress ? Address.Display(tab.Url, Prefs.ShowFullAddress) : tab.Label,
                brush, Prefs.RoomyTabs ? 14 : 12.5);
            if (!top && Prefs.DimSleepingTabs && sleeping && !selected) label.Opacity = .45;
            ApplyTidyGlint(label, tab);
            if (showAddress)
            {
                row.MouseEnter += (_, _) => { label.Text = tab.Label; ApplyTidyGlint(label, tab); };
                row.MouseLeave += (_, _) => label.Text = Address.Display(tab.Url, Prefs.ShowFullAddress);
            }
            label.Margin = new Thickness(plainNewTab ? 1 : top ? 7 : 8, 0, 2, 0);
            row.Children.Add(PullRequestTitle(tab, label, showAddress, row));
            WatchTabMemory(row, label, tab);
        }
        var pinTile = pinned && !listedTile;
        var fill = (top || openedIcon, pinTile, selected) switch
        {
            (true, _, true) => "Wash",
            (true, true, false) => "Tile",
            (false, true, true) => "PinLive",
            (false, true, false) => "PinRest",
            (false, false, true) => "RowLive",
            _ => null
        };
        var button = Design.Button(row, tab.Label, () => PickTab(tab), fill);
        if (!top && !openedIcon)
        {
            button.Template = (selected ? Design.SidebarSelection : pinTile ? Design.SidebarPin : Design.SidebarRow).Value;
            if (!compact)
            {
                button.Tag = new CornerRadius(ArcColumn ? 10 : 9);
                if (!selected && !Prefs.HighContrastTabs) ApplyHoverInk(button, "RowText");
            }
        }
        shortcutRows[tab.Id] = button;
        MarkKeptAwake(button, tab, selected);
        if (pinned && !selected && PinLooksAsleep(tab)) button.Opacity = .55;
        if (pinned && !listedTile) ColourPin(button, tab);
        if (pinned && selected && !listedTile && Prefs.ArcSidebar && !top && !icons && !openedIcon &&
            !SystemParameters.HighContrast)
        {
            var dark = Design.IsDark(Prefs.Look);
            button.Effect = new System.Windows.Media.Effects.DropShadowEffect
            {
                BlurRadius = 4, ShadowDepth = 1, Direction = 270, Opacity = dark ? .25 : .08
            };
            if (!Prefs.PinColours)
                button.BorderBrush = new SolidColorBrush(Color.FromArgb(dark ? (byte)41 : (byte)20, 255, 255, 255));
        }
        button.HorizontalContentAlignment = compact ? HorizontalAlignment.Center : HorizontalAlignment.Stretch;
        button.Padding = compact ? new Thickness(4) : new Thickness(inGroup ? 14 : 8, 1, 2, 1);
        if (compact)
        {
            if (!pinned || !Prefs.ArcSidebar || top || icons)
                button.Width = pinned && !icons ? Prefs.RoomyTabs ? 42 : 34 : Metrics.iconTile;
            button.Height = pinned && Prefs.RoomyTabs && !icons ? 38 : Metrics.iconTile;
        }
        else if (top) button.Width = 145;
        else if (!openedIcon) button.MinHeight = SidebarRowHeight;
        button.Margin = new Thickness(0, 0, top || compact && !icons ? 4 : 0, compact ? 4 : Metrics.tabGap);
        if (openedIcon) ConfigureOpenedIconRow(button, tab, mark, selected, pinned && !listedTile);
        if (icons && Prefs.HasIconClose(tab, Active) && CanCloseTab(tab))
            AttachIconClose(button, row, tab, Prefs.IconCloseInMiddle && tab == Active);
        button.ContextMenu = TabMenu(tab);
        AttachPreview(button, tab);
        if (selected && addressAnchor is null) addressAnchor = button;
        button.PreviewMouseDoubleClick += (_, args) =>
        {
            if (pinned || nameEditor != null || OnTileControl(args.OriginalSource)) return;
            if (Prefs.ClickRenames && !icons) RenameInRow(button, tab);
            else
            {
                if (tab != Active) Select(tab, false);
                if (!Prefs.ClickKeepsName || !Prefs.AlwaysShowAddress || icons) FocusAddress(false);
            }
            args.Handled = true;
        };
        button.PreviewMouseDown += (_, args) =>
        {
            if (OnTileControl(args.OriginalSource)) return;
            if (pinned && args.ChangedButton == MouseButton.Left) PinPress(tab, args);
            if (args.ChangedButton == MouseButton.Middle) { CloseTab(tab); args.Handled = true; }
            if (args.ChangedButton == MouseButton.Left) dragOrigin = args.GetPosition(button);
        };
        button.PreviewMouseMove += (_, args) =>
        {
            if (nameEditor != null || args.LeftButton != MouseButtonState.Pressed || OnTileControl(args.OriginalSource) || OnTileControl(Mouse.Captured ?? button)) return;
            var delta = args.GetPosition(button) - dragOrigin;
            if (Math.Abs(delta.X) < SystemParameters.MinimumHorizontalDragDistance &&
                Math.Abs(delta.Y) < SystemParameters.MinimumVerticalDragDistance) return;
            DragTab(button, tab);
        };
        button.AllowDrop = true;
        if (!pinned && !tab.Pinned) AttachSplitDrop(button, tab);
        button.Drop += (_, args) =>
        {
            if (tab.PinnedAsRow && DraggedFolder(args) is { } carry)
            {
                if (PinTree.Move(browser.Space, carry.Id, tab.GroupId)) FolderChanged();
                args.Handled = true;
                return;
            }
            if (DraggedTab(args) is not { } moved || moved == tab) return;
            var zone = !tab.Pinned ? DropZone.Loose : tab.PinnedAsRow ? DropZone.Listed : DropZone.Squares;
            var candidates = browser.Space.Tabs.Where(item => item != moved && item.SharedPinUrl is null &&
                item.Pinned == tab.Pinned && item.PinnedAsRow == tab.PinnedAsRow && item.GroupId == tab.GroupId &&
                (!item.Pinned || browser.PinUnit(item)[0] == item)).ToList();
            var position = args.GetPosition(button);
            var after = top ? position.X > button.ActualWidth / 2 : position.Y > button.ActualHeight / 2;
            if (!browser.DropTab(moved, zone, candidates.IndexOf(tab) + (after ? 1 : 0), tab.GroupId)) return;
            args.Handled = true;
            Draw();
            app.Dirty();
        };
        return button;
    }

    private double SidebarRowHeight => Prefs.RoomyTabs ? 36 : 28;

    private Border MakeTabBadge(Tab tab, bool tile = false)
    {
        var badge = new Border { Width = 16, Height = 16, CornerRadius = new CornerRadius(4) };
        if (tab.Url == Address.Settings)
        {
            badge.Child = Symbols.Draw("gearshape", "Muted", 14);
            return badge;
        }
        if (tab.Url == Address.Downloads)
        {
            badge.Child = Symbols.Draw("arrow.down.circle", "Muted", 14);
            return badge;
        }
        if (tab.PinLetter is null && Prefs.SiteIcons)
        {
            var icon = web.GetValueOrDefault(tab.Id)?.Favicon;
            if (icon == null && !tab.Private && !PrivateWindow &&
                Uri.TryCreate(tab.Url, UriKind.Absolute, out var url) && url.Scheme is "http" or "https")
                icon = app.TileIcons.Cached(CurrentProfile, url, Library);
            if (icon != null)
            {
                var size = tile ? Prefs.RoomyTabs && Prefs.RoomySquares && !icons && !top ? 20 : 16 :
                    top || icons || OpeningIcons ? 15 : (Prefs.RoomyTabs ? 17 : 15) + (ArcColumn ? 1 : 0);
                badge.Width = badge.Height = Math.Max(16, size);
                badge.Child = new Image { Source = icon, Width = size, Height = size };
                return badge;
            }
        }
        if (!tile) Design.Use(badge, Border.BackgroundProperty, "Tile");
        var first = tab.PinLetter ?? tab.Label.EnumerateRunes().FirstOrDefault().ToString();
        badge.Child = tab.Private ? Symbols.Draw("lock", "Muted", 9) :
            Design.Text(string.IsNullOrWhiteSpace(first) || first == "\0" ? "+" : first.ToUpperInvariant(), "Muted", tile ? 13 : 10);
        if (badge.Child is TextBlock label)
            label.HorizontalAlignment = HorizontalAlignment.Center;
        return badge;
    }

    private FrameworkElement MakeFoot()
    {
        var foot = new WrapPanel { Orientation = icons ? Orientation.Vertical : Orientation.Horizontal };
        FrameworkElement? spaceRow = null;
        if (!browser.HidesPins && !PrivateWindow && !top && Prefs.ShowsSpacesSpread)
            foot.Children.Add(Design.Button(Symbols.Draw("rectangle.split.3x1", size: 14), "Every space side by side", ShowSpacesSpread));
        if (!browser.HidesPins && !PrivateWindow && Prefs.UsesSpaces && Prefs.SpaceButtons)
        {
            var spaces = MakeSpaceButtons();
            if (icons || top || OpeningIcons) foot.Children.Add(spaces);
            else spaceRow = spaces;
        }
        else if (!browser.HidesPins && Prefs.UsesSpaces && browser.Session.Spaces.Count > 1)
        {
            var spaces = ToolButton("\uECA5", browser.Space.Name, ShowSpaces);
            spaces.Content = SpaceSymbol(browser.Space, false);
            if (icons || top || OpeningIcons) foot.Children.Add(spaces);
            else spaceRow = spaces;
        }
        foot.Children.Add(ToolButton("gearshape", "Search menu", ShowMainMenu));
        if (!buttonsUp && !browser.HidesPins) AddDownloadDoor(foot);
        if (!browser.HidesPins && !icons && !Prefs.HideBookmarksButton && !buttonsUp)
            foot.Children.Add(Design.Button(Symbols.Draw("bookmark", size: 14), "Bookmarks", () => ShowLibrary(LibraryPage.Bookmarks)));
        if (ExtensionButtonsVisible && !puzzleAtTop && !ExtensionsInToolbar && !Prefs.HideExtensionsButton) foot.Children.Add(ExtensionButton());
        if (!browser.HidesPins && !PrivateWindow && !Prefs.HideProfileButton) foot.Children.Add(ToolButton("person.crop.circle", "Profiles", ShowProfiles));
        if (!PinnedAtAddress && !ExtensionsInToolbar)
            foreach (var pin in PinnedExtensions()) foot.Children.Add(pin);
        if (spaceRow == null) return foot;
        spaceRow.HorizontalAlignment = HorizontalAlignment.Center;
        spaceRow.Margin = new Thickness(0, 2, 0, 0);
        return new StackPanel { Children = { foot, spaceRow } };
    }

    private Button ToolButton(string glyph, string title, Action<FrameworkElement> action)
    {
        Button? button = null;
        button = Design.Button(Symbols.Draw(glyph, size: 14), title, () => action(button!));
        return button;
    }

    private const string TabDragFormat = "Search.Windows.Tab";

    internal static Brush? Paint(string source)
    {
        var colors = source.Split(',', StringSplitOptions.TrimEntries);
        if (colors.Length == 1 && ParseColor(colors[0]) is { } single)
            return new SolidColorBrush(single);
        if (colors.Length == 2 && ParseColor(colors[0]) is { } first && ParseColor(colors[1]) is { } second)
            return new LinearGradientBrush(first, second, 45);
        return null;
    }

    private Tab? DraggedTab(DragEventArgs args) =>
        args.Data.GetDataPresent(TabDragFormat) && Guid.TryParse(args.Data.GetData(TabDragFormat) as string, out var id)
            ? browser.Space.Tabs.Find(tab => tab.Id == id) : null;

    private void DropOnPage(object sender, DragEventArgs args)
    {
        var pane = stage.InputHitTest(args.GetPosition(stage)) as FrameworkElement;
        while (pane is not null && pane.Tag is not Guid)
            pane = pane.Parent as FrameworkElement;
        var anchor = pane?.Tag is Guid id ? browser.Space.Tabs.Find(tab => tab.Id == id) : Active;
        if (anchor is not null && DraggedTab(args) is { } dragged && browser.PairTabs(anchor, dragged))
        {
            args.Handled = true;
            Draw();
            app.Dirty();
        }
    }
}
