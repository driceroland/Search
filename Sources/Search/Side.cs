using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Interop;
using System.Windows.Media.Animation;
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
        if (closed || Welcoming) return;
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
        SetWindowMaterial(ground);
        sidebar.Background = Brushes.Transparent;
        AddSpaceWash();

        chrome.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        chrome.RowDefinitions.Add(new RowDefinition());
        FrameworkElement? headerStrip = null;
        if (renderTopBar)
        {
            headerStrip = MakeTopStrip();
            chrome.Children.Add(headerStrip);
        }

        Grid.SetRow(scene, 1);
        chrome.Children.Add(scene);
        scene.ColumnDefinitions.Clear();
        var sideWidth = LiveColumnWidth;
        if (OpeningIcons)
        {
            var space = new GridLength(Design.IconColumn);
            var rest = new GridLength(1, GridUnitType.Star);
            scene.ColumnDefinitions.Add(new ColumnDefinition { Width = Prefs.SidebarOnRight ? rest : space });
            scene.ColumnDefinitions.Add(new ColumnDefinition { Width = Prefs.SidebarOnRight ? space : rest });
            Grid.SetColumn(page, Prefs.SidebarOnRight ? 0 : 1);
        }
        else if (!top && !barHidden)
        {
            var left = !Prefs.SidebarOnRight;
            scene.ColumnDefinitions.Add(new ColumnDefinition { Width = left ? new GridLength(icons ? Design.IconColumn : sideWidth) : new GridLength(1, GridUnitType.Star) });
            // The resize hit area straddles the boundary. It consumes no page width.
            scene.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(0) });
            scene.ColumnDefinitions.Add(new ColumnDefinition { Width = left ? new GridLength(1, GridUnitType.Star) : new GridLength(icons ? Design.IconColumn : sideWidth) });
            Grid.SetColumn(sidebar, left ? 0 : 2);
            Grid.SetColumn(page, left ? 2 : 0);
            scene.Children.Add(sidebar);
            var grip = MakeColumnEdge(left, ground == "Frame");
            Panel.SetZIndex(grip, 2);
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
        PaintPageGround(stageCard);
        UpdateSplitCards(card);
        Design.Use(stageCard, Border.BorderBrushProperty, "PageEdgeInk");
        stageCard.AllowDrop = true;
        stageCard.Drop -= DropOnPage;
        stageCard.Drop += DropOnPage;
        ArrangeWebInspector();
        ArrangeDeveloperLite();
        page.Children.Add(stageCard);
        if (barHidden && !little && !browser.HidesPins) AddDownloadDoor(downloadEdge);
        if (little && !fullScreen)
        {
            headerStrip = MakeTopStrip();
            chrome.Children.Add(headerStrip);
        }
        PresentFold(wasVisible);
        PaintHomeChrome(headerStrip as Panel);
        if (!top && !barHidden && !GlassActive && (!card || sidebar.Background != Brushes.Transparent))
        {
            // The one-point seam lives on the column's side of the resize target.
            var seam = new Border
            {
                Width = 1, IsHitTestVisible = false,
                HorizontalAlignment = Prefs.SidebarOnRight ? HorizontalAlignment.Left : HorizontalAlignment.Right
            };
            AutomationProperties.SetAutomationId(seam, "ColumnHairline");
            Design.Use(seam, Border.BackgroundProperty, "Hairline");
            Grid.SetColumn(seam, Grid.GetColumn(sidebar));
            scene.Children.Add(seam);
        }
        RestoreHints();
        ApplySpacesSpreadLayout();
    }

    private Thumb MakeColumnEdge(bool left, bool cards)
    {
        // In card mode the last eight points of the column form the gutter.
        // Without the gutter the same hit area reaches eight points over the page.
        var start = cards ? 12 : 4;
        var grip = new Thumb
        {
            Width = 12, Margin = new Thickness(left ? -start : start - 12, 0, left ? start - 12 : -start, 0),
            Cursor = Cursors.SizeWE, Focusable = false
        };
        AutomationProperties.SetAutomationId(grip, "ColumnEdge");
        AutomationProperties.SetName(grip, "Resize sidebar");
        var surface = new FrameworkElementFactory(typeof(Border));
        surface.SetValue(Border.BackgroundProperty, Brushes.Transparent);
        var pill = new FrameworkElementFactory(typeof(Border), "Grip");
        pill.SetValue(WidthProperty, 4d);
        pill.SetValue(HeightProperty, 28d);
        pill.SetValue(OpacityProperty, 0d);
        pill.SetValue(Border.CornerRadiusProperty, new CornerRadius(2));
        pill.SetValue(IsHitTestVisibleProperty, false);
        pill.SetValue(RenderTransformProperty, new TranslateTransform((left ? 1 : -1) * (cards ? 1.5 : -2.5), 0));
        pill.SetResourceReference(Border.BackgroundProperty, "Muted");
        surface.AppendChild(pill);
        grip.Template = new ControlTemplate(typeof(Thumb)) { VisualTree = surface };
        grip.MouseEnter += (_, _) => Light(true);
        grip.MouseLeave += (_, _) => Light(grip.IsDragging);
        grip.DragStarted += (_, _) => Light(true);
        grip.DragCompleted += (_, _) => Light(grip.IsMouseOver);
        return grip;

        void Light(bool lit)
        {
            if (grip.Template.FindName("Grip", grip) is not Border mark) return;
            Set(HeightProperty, lit ? 40 : 28);
            Set(OpacityProperty, lit ? 1 : 0);

            void Set(DependencyProperty property, double value)
            {
                var old = (double)mark.GetValue(property);
                mark.BeginAnimation(property, null);
                mark.SetValue(property, value);
                if (old != value && AddressMotion.Animates(Prefs))
                    mark.BeginAnimation(property, new DoubleAnimation(old, value,
                        TimeSpan.FromMilliseconds(140))
                    {
                        EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
                        FillBehavior = FillBehavior.Stop
                    });
            }
        }
    }

    private FrameworkElement MakeTopStrip()
    {
        if (LittlePreview) return MakeLittleStrip();
        var strip = new DockPanel { Margin = new Thickness(8, 0, 12, 0), Height = Prefs.CompactTabStrip ? 36 : 52 };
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
        nav.VerticalAlignment = VerticalAlignment.Center;
        foreach (var door in nav.Children.OfType<Button>())
        {
            door.MinHeight = door.Width = door.Height = 26;
            door.Margin = new Thickness(0, 0, 2, 0);
            door.Padding = new Thickness(0);
        }
        DockPanel.SetDock(nav, Prefs.NavigationOnLeft ? Dock.Left : Dock.Right);
        strip.Children.Add(nav);
        if (!browser.HidesPins) AddDownloadDoor(strip, Dock.Right);
        if (!little)
        {
            void AtEnd(FrameworkElement item)
            {
                DockPanel.SetDock(item, Dock.Right);
                strip.Children.Add(item);
            }
            if (ShowProfileDoor) AtEnd(ToolButton("person.crop.circle", "Profiles", ShowProfiles));
            if (!browser.HidesPins && !Prefs.HideBookmarksButton) AtEnd(BookmarkDoor());
            if (ShowExtensionDoor) AtEnd(ExtensionButton());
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
        if (ShowsSpaceSwitcher)
        {
            var spaces = Prefs.SpaceButtons ? MakeAdaptiveSpaceButtons() : SpaceMenuButton();
            spaces.VerticalAlignment = VerticalAlignment.Center;
            spaces.Margin = new Thickness(Prefs.SpaceButtons ? 4 : 0, 0, Prefs.SpaceButtons ? 0 : Metrics.tabGap, 0);
            DockPanel.SetDock(spaces, Prefs.SpaceButtons ? Dock.Right : Dock.Left);
            strip.Children.Add(spaces);
        }
        var tabs = MakeTabList(horizontal: true, out var end);
        strip.Children.Add(tabs);
        // The tint and drag surface run edge to edge. Only the controls are inset.
        var band = new Grid();
        AutomationProperties.SetAutomationId(band, "TopTabBand");
        band.Children.Add(DragArea(inTabRow: point =>
        {
            // The empty end is part of the tab row across the full height of the strip.
            var x = TranslatePoint(point, end).X;
            return x >= 0 && x < end.ActualWidth;
        }));
        band.Children.Add(strip);
        return band;
    }

    private void MakeSidebar()
    {
        var iconHeader = icons || OpeningIcons;
        var lightsAway = fullScreen && !Prefs.LightsInFullScreen;
        sidebar.Margin = iconHeader ? new Thickness(5, 6, 5, 6) : new Thickness(10, 6, 10, 6);
        SetSidebarBrushes();

        var shortBand = iconHeader && lightsAway;
        var header = new DockPanel { Margin = new Thickness(0, 0, 0, iconHeader ? 0 : 6), MinHeight = iconHeader ? 0 : 40 };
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
            buttons.Margin = iconHeader ? new Thickness(0, 4.5, 0, 0) : new Thickness(4.5, 0, 0, 0);
        if (!iconHeader)
        {
            DockPanel.SetDock(buttons, Dock.Left);
            header.Children.Add(buttons);
        }
        const double controlWidth = 26;
        const double controlGap = 4;
        var navigation = MakeNav(iconHeader);
        var doors = Prefs.Toolbar ? 0 : navigation.Children.Count;
        var navWidth = doors * controlWidth + Math.Max(0, doors - 1) * controlGap;
        var puzzleWidth = !Prefs.Toolbar && ShowExtensionDoor && AddressInColumn &&
            Prefs.ExtensionsAtTop && !Prefs.ButtonsAtTop ? controlWidth : 0;
        var hasLights = buttons.Children.Count > 0;
        var available = LiveColumnWidth - 20;
        var fitsBesideLights = available - navWidth - puzzleWidth >= 70;
        var below = navWidth > 0 && (lightsAway
            ? puzzleWidth > 0 && available < navWidth + puzzleWidth
            : !fitsBesideLights);
        var free = available - (below ? 0 : navWidth) - puzzleWidth;
        var showFold = Prefs.ShowSidebarButton && !iconHeader &&
            free - controlWidth - controlGap >= (hasLights ? 72 : 0);
        var foldWidth = showFold ? controlWidth + controlGap : 0;
        var captionWidth = hasLights ? Math.Clamp(free - foldWidth, 0, 80) : 0;
        if (hasLights && !iconHeader)
        {
            var measured = buttons.Children.OfType<Button>()
                .Sum(button => button.Width + button.Margin.Left + button.Margin.Right) + buttons.Margin.Left;
            buttons.Margin = new Thickness(buttons.Margin.Left, 0, Math.Max(0, captionWidth - measured), 0);
        }
        var room = available - captionWidth - foldWidth - (below ? 0 : navWidth);
        var spacesAtTop = ShowsSpaceSwitcher && Prefs.ButtonsAtTop && !iconHeader && !below;
        var spaceButtons = spacesAtTop && Prefs.SpaceButtons ? SpacesForButtons() : [];
        var spaceRoom = spacesAtTop ? 28 * Math.Max(1, SpaceButtons.Slots(true, spaceButtons.Length, Prefs.SpacePlus)) : 0;
        PlaceToolbarButtons(iconHeader || below && Prefs.ButtonsAtTop ? 0 : room - spaceRoom, puzzleWidth);
        // Full screen keeps the navigation on the first row at widths that otherwise wrap it.
        var spreadUp = !iconHeader && Prefs.EvenNavigation && lightsAway && !below && !fitsBesideLights &&
            doors > 1 && !showFold && !buttonsUp;
        if (showFold)
        {
            var fold = Design.Button(Symbols.Draw(Prefs.SidebarOnRight ? "sidebar.right" : "sidebar.left", size: 14), "Fold or show tabs (Ctrl+S)", Fold);
            SizeControl(fold);
            fold.Margin = new Thickness(0, 0, controlGap, 0);
            DockPanel.SetDock(fold, Dock.Left);
            header.Children.Add(fold);
        }
        FrameworkElement? secondRow = null;
        for (int i = 0; i < doors; i++)
        {
            var button = (Button)navigation.Children[i];
            SizeControl(button);
            var gap = i == 0 ? 0 : controlGap;
            button.Margin = iconHeader ? new Thickness(0, gap, 0, 0) : new Thickness(gap, 0, 0, 0);
        }
        if (!iconHeader && !Prefs.Toolbar)
        {
            if (below)
            {
                Panel row = Prefs.EvenNavigation && doors > 1 ? SpreadNavigation() : navigation;
                secondRow = new Border { Height = 32, Child = row };
                row.VerticalAlignment = VerticalAlignment.Top;
            }
            else if (!spreadUp)
            {
                navigation.VerticalAlignment = VerticalAlignment.Center;
                DockPanel.SetDock(navigation, Dock.Left);
                header.Children.Add(navigation);
            }
        }
        if (buttonsUp && !browser.HidesPins)
        {
            AddDownloadDoor(header, Dock.Right);
            if (!Prefs.HideBookmarksButton)
            {
                var bookmarks = BookmarkDoor();
                DockPanel.SetDock(bookmarks, Dock.Right);
                header.Children.Add(bookmarks);
            }
            if (spacesAtTop)
            {
                FrameworkElement spaces = spaceButtons.Length > 0 ? MakeSpaceButtons(spaceButtons) : SpaceMenuButton();
                spaces.VerticalAlignment = VerticalAlignment.Center;
                DockPanel.SetDock(spaces, Dock.Right);
                header.Children.Add(spaces);
            }
        }
        if (puzzleAtTop && !ExtensionsInToolbar)
        {
            var puzzle = ExtensionButton();
            if (!buttonsUp) SizeControl(puzzle);
            DockPanel.SetDock(puzzle, Dock.Right);
            header.Children.Add(puzzle);
        }
        var grab = DragArea();
        if (iconHeader)
        {
            // The lights share the draggable band. Its first six points are the sidebar's inset.
            grab.MinHeight = grab.Height = (shortBand ? 8 : Metrics.iconLights) - sidebar.Margin.Top;
            buttons.VerticalAlignment = VerticalAlignment.Top;
            grab.Children.Add(buttons);
        }
        grab.MinWidth = spreadUp ? 0 : 6;
        if (spreadUp)
        {
            var spread = SpreadNavigation();
            spread.VerticalAlignment = VerticalAlignment.Center;
            grab.Children.Add(spread);
        }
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
            navigation.HorizontalAlignment = HorizontalAlignment.Center;
            navigation.Margin = new Thickness(0, 0, 0, 8);
            DockPanel.SetDock(navigation, Dock.Top);
            sidebar.Children.Add(navigation);
        }
        if (Prefs.AlwaysShowAddress && !Prefs.AddressAbovePage && !iconHeader)
        {
            var field = WithExtensionPins(MakeRestingAddress(inColumn: true, height: Prefs.RoomyTabs ? 36 : 28));
            field.Margin = new Thickness(1, 0, 1, 6);
            DockPanel.SetDock(field, Dock.Top);
            sidebar.Children.Add(field);
        }

        var footRoom = available;
        var foot = new Border { Child = MakeFoot(footRoom) };
        if (!iconHeader)
        {
            foot.SizeChanged += (_, args) =>
            {
                if (!args.WidthChanged || Math.Abs(args.NewSize.Width - footRoom) < .5) return;
                footRoom = args.NewSize.Width;
                foot.Child = MakeFoot(footRoom);
            };
        }
        DockPanel.SetDock(foot, Dock.Bottom);
        sidebar.Children.Add(foot);
        AddPlayerRows();
        sidebar.Children.Add(MakeTabList(horizontal: false, out _));

        Grid SpreadNavigation()
        {
            var spread = new Grid();
            var items = navigation.Children.OfType<Button>().ToArray();
            navigation.Children.Clear();
            foreach (var item in items)
            {
                if (spread.ColumnDefinitions.Count > 0)
                    spread.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(controlGap) });
                Grid.SetColumn(item, spread.ColumnDefinitions.Count);
                spread.ColumnDefinitions.Add(new ColumnDefinition());
                item.Margin = new Thickness(0);
                item.HorizontalAlignment = HorizontalAlignment.Center;
                spread.Children.Add(item);
            }
            return spread;
        }

        static void SizeControl(Button button)
        {
            button.Width = controlWidth;
            button.MinHeight = button.Height = controlWidth;
            button.Padding = new Thickness(0);
        }
    }

    private bool ArcColumn => Prefs.ArcSidebar && !top && !icons && !OpeningIcons;

    private void SetSidebarBrushes(FrameworkElement? scope = null)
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
        var ink = dark ? Design.DarkInk : (byte)0x17;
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
            (scope ?? sidebar).Resources[key] = SystemParameters.HighContrast ? FindResource(fallback ?? key) : value;
    }

    private Grid DragArea(bool newTab = false, Func<Point, bool>? inTabRow = null)
    {
        var area = new Grid { Background = Brushes.Transparent, MinHeight = 24 };
        Point pressed = default;
        var clicked = false;
        var doubleClick = false;
        var onTabRow = false;
        area.MouseLeftButtonDown += (_, args) =>
        {
            // Some variants put controls in the title area itself.
            for (var hit = args.OriginalSource as Visual; hit != null && hit != area;
                hit = VisualTreeHelper.GetParent(hit) as Visual)
            {
                if (hit is ButtonBase) return;
            }
            StopTracking();
            pressed = args.GetPosition(this);
            onTabRow = newTab || inTabRow?.Invoke(pressed) == true;
            doubleClick = clicked && args.ClickCount == 2;
            clicked = false;
            PreviewMouseMove += Move;
            PreviewMouseUp += Release;
            MouseLeave += Leave;
            if (IsActive) area.CaptureMouse();
            args.Handled = true;
        };
        area.Unloaded += (_, _) => StopTracking();
        area.LostMouseCapture += (_, _) => StopTracking();
        if (newTab && OffersPinless)
            area.ContextMenu = Design.Menu([(browser.PinlessTitle, TogglePinless)]);
        else
            area.MouseRightButtonUp += (_, _) => ShowMainMenu(area);
        return area;

        bool Moved(Point point) => Math.Abs(point.X - pressed.X) >= SystemParameters.MinimumHorizontalDragDistance ||
            Math.Abs(point.Y - pressed.Y) >= SystemParameters.MinimumVerticalDragDistance;

        void Move(object sender, MouseEventArgs args)
        {
            if (!Moved(args.GetPosition(this))) return;
            StopTracking();
            if (fullScreen || onTabRow && !top && Prefs.ColumnStill) return;
            args.Handled = true;
            // Start the Windows caption move after the drag threshold, including snap and restore.
            const int nonClientLeftDown = 0x00A1, caption = 2;
            var screen = PointToScreen(pressed);
            var coordinates = unchecked((int)((ushort)(int)screen.X | (uint)(ushort)(int)screen.Y << 16));
            _ = SendMessage(new WindowInteropHelper(this).Handle, nonClientLeftDown, caption, coordinates);
        }

        void Release(object sender, MouseButtonEventArgs args)
        {
            if (args.ChangedButton != MouseButton.Left) return;
            StopTracking();
            var released = args.GetPosition(this);
            if (Moved(released) || InputHitTest(released) is not Visual hit || hit != area && !area.IsAncestorOf(hit)) return;
            args.Handled = true;
            clicked = !doubleClick;
            if (!doubleClick) return;
            if (onTabRow && !Prefs.DoubleClickTitleBar) LaunchNewTab(); else ToggleMaximize();
        }

        void Leave(object sender, MouseEventArgs args) => StopTracking();

        void StopTracking()
        {
            PreviewMouseMove -= Move;
            PreviewMouseUp -= Release;
            MouseLeave -= Leave;
            if (area.IsMouseCaptured) area.ReleaseMouseCapture();
        }
    }

    [DllImport("user32.dll", EntryPoint = "SendMessageW")]
    private static extern nint SendMessage(nint handle, int message, nint value, nint coordinates);

    private StackPanel MakeNav(bool compact)
    {
        // Picking tabs redraws the sidebar without rebuilding the split toolbars.
        RefreshPaneNavigation();
        var nav = new StackPanel { Orientation = compact ? Orientation.Vertical : Orientation.Horizontal };
        var state = NavigationFor();
        var back = Design.Button(Symbols.Draw("chevron.left", size: 14), "Back (Ctrl+[)", () => _ = StepPage(true, peek ?? ActivePage));
        var forward = Design.Button(Symbols.Draw("chevron.right", size: 14), "Forward (Ctrl+])", () => _ = StepPage(false, peek ?? ActivePage));
        HookHistoryButton(back, back: true);
        HookHistoryButton(forward, back: false);
        var reload = Design.Button(Symbols.Draw(state.Loading ? "xmark" : "arrow.clockwise", size: 14),
            state.Loading ? "Stop loading" : "Reload (Ctrl+R)", () => PressReload());
        SetNavigationEnabled(back, state.Back);
        SetNavigationEnabled(forward, state.Forward);
        SetNavigationEnabled(reload, state.ReloadEnabled);
        ContextMenuService.SetShowOnDisabled(reload, true);
        reload.ContextMenu = MakeReloadMenu(state);
        if (Prefs.ShowBack) nav.Children.Add(back);
        if (Prefs.ShowForward) nav.Children.Add(forward);
        if (Prefs.ShowReload) nav.Children.Add(reload);
        return nav;
    }

    private FrameworkElement MakeKeepLine()
    {
        var separator = new Grid { Height = 18, Background = Brushes.Transparent, Margin = new Thickness(0, 0, 0, Metrics.tabGap) };
        var line = Design.Line();
        line.Margin = new Thickness(10, 0, 10, 0);
        line.SnapsToDevicePixels = true;
        line.Background = (Brush)FindResource(ArcColumn ? "Ink" : "Hairline");
        if (ArcColumn) line.Opacity = .08;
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

    private FrameworkElement MakeTabList(bool horizontal, out Grid grab)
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
            if (list.Children.Count > 0 && tabs.Any(tab => !tab.Pinned)) list.Children.Add(StripPinLine());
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
            title.FontFamily = Design.SmallText;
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
            add.Template = Design.SidebarRow.Value;
            add.Padding = new Thickness(icons ? 0 : 10, 0, 0, 0);
            ApplyHoverInk(add, quiet);
        }
        else SizeStripPin(add);
        AllowEndDrop(add);
        if (!browser.HidesPins)
            add.ContextMenu = Design.Menu([("New Folder", () => CreatePinFolder()), ("New Live Folder…", () => AskForFeed())]);
        if (!Prefs.HideNewTabButton)
        {
            if (newTabSlot < 0) list.Children.Add(add);
            else list.Children.Insert(newTabSlot, add);
        }
        grab = DragArea(newTab: true);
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
        if (horizontal)
        {
            SetSidebarBrushes(scroller);
            FitTabBar(scroller, list, addressAnchor);
        }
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
                    row.Margin = new Thickness(group.PinFolder ? (depth + 1) * PinFolderIndent : Math.Min(depth, 4) * 9, 0, 0, Metrics.tabGap);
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
        var live = tab == Active || tab.Pinned && Active is { } current && browser.PinUnit(tab).Contains(current);
        var picked = browser.Selection.Contains(tab.Id);
        var selected = live || picked;
        var row = new DockPanel { LastChildFill = true };
        var icon = MakeTabBadge(tab, pinned, listedTile);
        if (!pinned && tab.IsPin && (icons || OpeningIcons)) IconRaster.AddPlate(icon, Design.IsDark(Prefs.Look));
        var badge = WithUnreadBadge(tab, icon);
        var openedIcon = OpeningIcons && !splitMember;
        var sidebarRow = !compact && !openedIcon && !top && !splitMember;
        var titleActive = sidebarRow ? live : selected;
        var iconPill = openedIcon && Prefs.OpenedIconPills;
        var mark = iconPill ? badge : WithSpeaker(tab, badge, pinned || compact || openedIcon);
        var pageLoading = web.GetValueOrDefault(tab.Id)?.Loading == true;
        if (compact && icons && !pinned && pageLoading) mark = SidebarLoadingRing();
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
        TextBlock? titleText = null;
        FrameworkElement? titleContent = null;
        Button? stripCross = null;
        Button? sidebarCross = null;
        Button? sidebarPeek = null;
        System.Windows.Shapes.Path? loadingRing = null;
        var loading = sidebarRow && pageLoading;
        var peeking = !compact && !openedIcon && PeeksFor(tab).Count > 0;
        var trailing = sidebarRow && !loading && !peeking ? 10 : 7;
        if (!compact && !openedIcon)
        {
            var delete = tab.Pinned && Prefs.PinCrossDeletes;
            var glyph = tab.IsPin && !delete ? "minus" : "xmark";
            var closeName = (delete ? "Delete pin " : "Close ") + tab.Label;
            var canClose = PinIconHome.ShowsClose(tab.IsPin, !CanCloseTab(tab), delete);
            void Close() => CloseTab(tab, single: delete, deletePin: delete);
            if (sidebarRow)
            {
                if (canClose)
                {
                    sidebarCross = MakeSidebarCross(glyph, closeName, Close);
                    if (tab.IsPin && !delete) sidebarCross.ToolTip = "Put down pin";
                    var overlay = new Canvas { Width = 0 };
                    Canvas.SetRight(sidebarCross, -trailing);
                    overlay.Children.Add(sidebarCross);
                    Panel.SetZIndex(overlay, 1);
                    DockPanel.SetDock(overlay, Dock.Right);
                    row.Children.Add(overlay);
                }
                if (loading)
                {
                    loadingRing = SidebarLoadingRing();
                    loadingRing.Margin = new Thickness(8, 0, 0, 0);
                    DockPanel.SetDock(loadingRing, Dock.Right);
                    row.Children.Add(loadingRing);
                }
            }
            else
            {
                var close = Design.Button(Symbols.Draw(glyph, "Muted", 8), closeName, Close);
                close.Visibility = canClose ? Visibility.Visible : Visibility.Collapsed;
                close.Width = 20;
                close.MinHeight = 19;
                close.Padding = new Thickness(0);
                close.Opacity = 0;
                DockPanel.SetDock(close, Dock.Right);
                row.Children.Add(close);
                if (top && !splitMember) stripCross = close;
                else
                {
                    row.MouseEnter += (_, _) => close.Opacity = 1;
                    row.MouseLeave += (_, _) => { if (!close.IsKeyboardFocused) close.Opacity = 0; };
                    close.IsKeyboardFocusedChanged += (_, _) => close.Opacity = close.IsKeyboardFocused || row.IsMouseOver ? 1 : 0;
                }
            }
            if (peeking)
            {
                var peekBadge = Design.Button(Symbols.Draw("eye", "Muted", 11), "Peek on " + tab.Label, () =>
                {
                    if (peekFrom == tab.Id && Prefs.PeekOverview) ShowPeekOverview();
                    else if (PeeksFor(tab).LastOrDefault() is { } page) BringPeekToFront(tab, page);
                });
                peekBadge.Padding = new Thickness(3, 0, 3, 0);
                DockPanel.SetDock(peekBadge, Dock.Right);
                row.Children.Add(peekBadge);
                if (sidebarRow) sidebarPeek = peekBadge;
            }
            if (tab.Popups.Requests.Count > 0)
            {
                var sign = PopupSign(tab);
                DockPanel.SetDock(sign, Dock.Right);
                row.Children.Add(sign);
            }
            var rest = tab == Active && !Address.IsInternal(tab.Url)
                ? AtRest.Said(RestAddress(tab), Prefs.ShowAddressOnActiveTab) : null;
            var showAddress = rest != null;
            var brush = titleActive || Prefs.HighContrastTabs ? "Ink" : top ? "Muted" : "RowText";
            var label = Design.Text(tab.Label, brush, !top && Prefs.RoomyTabs ? 14 : 12.5);
            label.FontFamily = Design.SmallText;
            titleText = label;
            Action<bool>? updateAddress = null;
            if (rest != null)
            {
                var location = new AtRestLabel("TabRestAddress") { FontSize = label.FontSize };
                Design.Use(location, Control.ForegroundProperty, "Ink");
                location.SetText("", rest, compact: top && !splitMember);
                var inline = new System.Windows.Documents.InlineUIContainer(location) { BaselineAlignment = BaselineAlignment.Center };
                bool EditingAddress() => address != null && !launching && !switchMode;
                void UpdateLabel(bool hover)
                {
                    var showTitle = hover || EditingAddress();
                    if (row.Parent is Button tabButton)
                        System.Windows.Automation.AutomationProperties.SetHelpText(tabButton, showTitle ? "" : rest.Text);
                    if (showTitle)
                    {
                        label.TextTrimming = TextTrimming.CharacterEllipsis;
                        label.Text = tab.Label;
                        ApplyTidyGlint(label, tab);
                    }
                    else if (!ReferenceEquals(label.Inlines.FirstInline, inline))
                    {
                        label.TextTrimming = TextTrimming.None;
                        label.Inlines.Clear();
                        label.Inlines.Add(inline);
                    }
                }
                UpdateLabel(row.IsMouseOver);
                var wasEditing = EditingAddress();
                void EditingChanged(object sender, DependencyPropertyChangedEventArgs args)
                {
                    var editing = EditingAddress();
                    if (editing == wasEditing) return;
                    wasEditing = editing;
                    UpdateLabel(row.IsMouseOver);
                }
                row.Loaded += (_, _) =>
                {
                    wasEditing = EditingAddress();
                    overlay.IsVisibleChanged += EditingChanged;
                    UpdateLabel(row.IsMouseOver);
                };
                row.Unloaded += (_, _) => overlay.IsVisibleChanged -= EditingChanged;
                row.MouseEnter += (_, _) => UpdateLabel(true);
                updateAddress = UpdateLabel;
            }
            else ApplyTidyGlint(label, tab);
            label.Margin = new Thickness(plainNewTab || top && tab.Url == Address.Blank ? 0 : top ? 6 : ArcColumn ? 10 : 8,
                0, sidebarRow ? 0 : 2, 0);
            if (ArcColumn && live) label.FontWeight = FontWeights.Medium;
            titleContent = PullRequestTitle(tab, label, showAddress, row);
            row.Children.Add(titleContent);
            WatchTabMemory(row, label, tab);
            // Restore the address after the memory handler restores the original label text.
            if (updateAddress != null) row.MouseLeave += (_, _) => updateAddress(false);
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
                if (!titleActive && !Prefs.HighContrastTabs) ApplyHoverInk(button, "RowText");
            }
        }
        if (sidebarRow && picked)
        {
            if (!live) Design.Use(button, Control.BackgroundProperty, "Wash");
            var outline = ((Brush)FindResource("Ink")).Clone();
            outline.Opacity = .35;
            button.BorderBrush = outline;
            AutomationProperties.SetItemStatus(button, "Selected");
        }
        shortcutRows[tab.Id] = button;
        MarkKeptAwake(button, icon, tab, selected, pinned);
        if (!titleActive && tab.Url != Address.Blank && !Address.IsInternal(tab.Url) && PinLooksAsleep(tab))
        {
            if (pinned)
            {
                if (!PinSquareColours) icon.Opacity = .45;
            }
            else if (Prefs.DimSleepingTabs || (inGroup && !tab.IsPin))
            {
                void Dim(bool sleeping)
                {
                    AddressMotion.Fade(icon, sleeping ? .45 : 1, Prefs);
                    if (titleText != null) AddressMotion.Fade(titleText, sleeping ? .45 : 1, Prefs);
                }
                Dim(true);
                button.MouseEnter += (_, _) => Dim(false);
                button.MouseLeave += (_, _) => Dim(true);
            }
        }
        if (pinned && !selected && !Prefs.HighContrastTabs && icon.Child is TextBlock)
            ApplyHoverInk(button, "Muted");
        if (pinned && live && PinSquareColours) ColourPin(button, icon);
        if (titleActive && !listedTile && !top && !icons && !openedIcon && !SystemParameters.HighContrast &&
            (ArcColumn || !pinned && browser.Space.Strength == SpaceStrength.Bold &&
                (browser.Space.Gradient is { Drawn.Length: >= 2 } || Paint(browser.Space.Color) != null)))
        {
            var dark = Design.IsDark(Prefs.Look);
            var arc = ArcColumn;
            button.Loaded += (_, _) =>
            {
                if (button.Template.FindName("Surface", button) is Border fillLayer)
                    fillLayer.Effect = new System.Windows.Media.Effects.DropShadowEffect
                    {
                        BlurRadius = arc ? 4 : 2, ShadowDepth = 1, Direction = 270,
                        Opacity = !arc ? .12 : pinned ? dark ? .25 : .08 : dark ? .22 : .07
                    };
            };
            if (arc && (!sidebarRow || !picked) && (!pinned || !Prefs.PinColours))
                button.BorderBrush = new SolidColorBrush(pinned ?
                    Color.FromArgb(dark ? (byte)41 : (byte)20, 255, 255, 255) :
                    dark ? Color.FromArgb(31, 255, 255, 255) : Color.FromArgb(15, 0, 0, 0));
        }
        button.HorizontalContentAlignment = compact ? HorizontalAlignment.Center : HorizontalAlignment.Stretch;
        button.Padding = compact ? new Thickness(4) : top || openedIcon ? new Thickness(inGroup ? 14 : 8, 1, 2, 1) :
            new Thickness(inGroup && !tab.Pinned ? 24 : 10, 0, trailing, 0);
        if (compact)
        {
            if (!pinned || !Prefs.ArcSidebar || top || icons)
                button.Width = pinned && !icons ? Prefs.RoomyTabs ? 42 : 34 : Metrics.iconTile;
            button.Height = pinned && Prefs.RoomyTabs && !icons ? 38 : Metrics.iconTile;
        }
        else if (top) button.Width = StripPillWidth;
        else if (!openedIcon) button.MinHeight = SidebarRowHeight;
        button.Margin = new Thickness(0, 0, top || compact && !icons ? 4 : 0, compact ? 4 : Metrics.tabGap);
        if (sidebarRow && titleContent != null)
        {
            row.Height = SidebarRowHeight;
            ConfigureSidebarRowEnd(button, sidebarCross, sidebarPeek, loadingRing, titleContent);
        }
        if (top && pinned) SizeStripPin(button);
        else if (stripCross != null) ConfigureStripTab(button, row, mark, stripCross, tab, selected);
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

    private Button MakeSidebarCross(string glyph, string title, Action close)
    {
        var size = ArcColumn ? 18 : 15;
        var face = new Border
        {
            Width = size, Height = size, CornerRadius = new CornerRadius(ArcColumn ? 5 : 9),
            Child = Symbols.Draw(glyph, "Muted", ArcColumn ? 9 : 8),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
        };
        Design.Use(face, Border.BackgroundProperty, "Wash");
        var button = Design.Button(face, title, close);
        button.Template = OpenedIconButton.Value;
        button.DataContext = tileControl;
        button.Width = 30;
        button.MinHeight = button.Height = SidebarRowHeight;
        button.Padding = new Thickness(0);
        button.Visibility = Visibility.Hidden;
        button.MouseEnter += (_, _) => Design.Use(face, Border.BackgroundProperty, "PinHover");
        button.MouseLeave += (_, _) => Design.Use(face, Border.BackgroundProperty, "Wash");
        return button;
    }

    private static void ConfigureSidebarRowEnd(Button button, Button? cross, Button? peekBadge,
        FrameworkElement? ring, FrameworkElement title)
    {
        if (cross == null) return;
        const double fadeEnd = 26, fadeStart = fadeEnd + 16;
        var exposed = false;
        button.MouseEnter += (_, _) => Show(true);
        button.MouseLeave += (_, _) => Show(false);
        button.IsKeyboardFocusWithinChanged += (_, _) => Show(button.IsKeyboardFocusWithin || button.IsMouseOver);
        button.Loaded += (_, _) => Show(button.IsMouseOver || button.IsKeyboardFocusWithin);
        title.SizeChanged += (_, _) => FadeTitle();

        void Show(bool reveal)
        {
            exposed = reveal || cross.IsKeyboardFocused;
            cross.Visibility = exposed ? Visibility.Visible : Visibility.Hidden;
            if (ring != null) ring.Opacity = exposed ? 0 : 1;
            if (peekBadge != null && ring == null) peekBadge.Visibility = exposed ? Visibility.Hidden : Visibility.Visible;
            FadeTitle();
        }

        void FadeTitle()
        {
            if (!exposed || ring != null || title.ActualWidth <= 0 || SystemParameters.HighContrast)
            {
                title.ClearValue(OpacityMaskProperty);
                return;
            }
            var right = title.TranslatePoint(new Point(title.ActualWidth, 0), button).X;
            var gap = button.ActualWidth - right;
            var start = Math.Clamp(1 - (fadeStart - gap) / title.ActualWidth, 0, 1);
            var end = Math.Clamp(1 - (fadeEnd - gap) / title.ActualWidth, start, 1);
            title.OpacityMask = new LinearGradientBrush(Colors.Black, Colors.Transparent, 0)
            {
                GradientStops = [new GradientStop(Colors.Black, start), new GradientStop(Colors.Transparent, end)]
            };
        }
    }

    private System.Windows.Shapes.Path SidebarLoadingRing()
    {
        var turn = new RotateTransform();
        var ring = new System.Windows.Shapes.Path
        {
            Width = 15, Height = 15,
            Data = Geometry.Parse("M7.5,1.25 A6.25,6.25 0 1 1 1.25,7.5"),
            StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
            StrokeThickness = 1.25, VerticalAlignment = VerticalAlignment.Center, IsHitTestVisible = false,
            RenderTransform = turn, RenderTransformOrigin = new Point(.5, .5)
        };
        Design.Use(ring, System.Windows.Shapes.Shape.StrokeProperty, "Muted");
        AutomationProperties.SetName(ring, "Loading");
        if (AddressMotion.Animates(Prefs))
        {
            ring.Loaded += (_, _) => turn.BeginAnimation(RotateTransform.AngleProperty,
                new DoubleAnimation(0, 360, TimeSpan.FromSeconds(.8)) { RepeatBehavior = RepeatBehavior.Forever });
            ring.Unloaded += (_, _) => turn.BeginAnimation(RotateTransform.AngleProperty, null);
        }
        return ring;
    }

    private Border MakeTabBadge(Tab tab, bool tile = false, bool listed = false)
    {
        var square = tile && !top && !icons && !OpeningIcons;
        var scale = square ? PinDrop.Square(Prefs, listed) : 34;
        var size = tile ? ArcColumn && !listed ? Math.Min(21, scale * 19 / 34) : scale * 16 / 34 :
            top ? 15 : icons || OpeningIcons ? 16 : (Prefs.RoomyTabs ? 17 : 15) + (ArcColumn ? 1 : 0);
        var radius = size * .22;
        var badge = new Border
        {
            Width = size, Height = size, CornerRadius = new CornerRadius(radius),
            VerticalAlignment = VerticalAlignment.Center
        };
        if (!tile && (icons || OpeningIcons) && !tab.Private && tab.Url == Address.Blank)
        {
            badge.Child = BlankIconMark(tab == Active ? "Ink" : "Muted");
            return badge;
        }
        if (tab.PinLetter is null && Prefs.SiteIcons)
        {
            var symbol = tab.Url switch
            {
                Address.Settings => "gearshape", Address.Downloads => "arrow.down.circle",
                Address.History => "clock.arrow.circlepath", _ => null
            };
            if (symbol != null)
            {
                badge.Child = Symbols.Draw(symbol, "Ink", size * .88);
                badge.Child.Opacity = .75;
                return badge;
            }
            var icon = web.GetValueOrDefault(tab.Id)?.Favicon;
            if (icon == null && !tab.Private && !PrivateWindow &&
                Uri.TryCreate(tab.Url, UriKind.Absolute, out var url) && url.Scheme is "http" or "https")
                icon = app.TileIcons.Cached(CurrentProfile, url, Library);
            if (icon != null)
            {
                var image = new Image
                {
                    Source = icon, Width = size, Height = size,
                    Clip = new RectangleGeometry(new Rect(0, 0, size, size), radius, radius)
                };
                RenderOptions.SetBitmapScalingMode(image, BitmapScalingMode.HighQuality);
                badge.Child = image;
                if (tile) IconRaster.AddPlate(badge, Design.IsDark(Prefs.Look));
                return badge;
            }
        }
        if (!tile)
        {
            var ground = ((Brush)FindResource("Ink")).Clone();
            ground.Opacity = .06;
            badge.Background = ground;
        }
        var first = tab.PinLetter ?? tab.Label.EnumerateRunes().FirstOrDefault().ToString();
        var ink = Prefs.HighContrastTabs || tile && Active == tab ? "Ink" : "Muted";
        badge.Child = tab.Private ? Symbols.Draw("lock", ink, size * .6) :
            Design.Text(string.IsNullOrWhiteSpace(first) || first == "\0" ? "+" : first.ToUpperInvariant(), ink,
                tile ? scale * 12 / 34 : size * .56);
        if (badge.Child is TextBlock label)
        {
            label.FontWeight = FontWeights.Medium;
            label.HorizontalAlignment = HorizontalAlignment.Center;
        }
        return badge;
    }

    private bool ShowProfileDoor => !browser.HidesPins && !PrivateWindow && !Prefs.HideProfileButton &&
        app.LinkSpaces().Any(space => App.ProfileName(space.Profile) != CurrentProfile);

    private bool ShowExtensionDoor => ExtensionButtonsVisible && !Prefs.HideExtensionsButton &&
        Library.ExtensionPages.Count != 0;

    private Button BookmarkDoor()
    {
        var target = Library.BookmarkTarget(Active);
        var kept = target != null && Library.Bookmarks.Contains(target);
        ContextMenu? dropdown = null;
        var door = ToolButton("bookmark", "Bookmarks", anchor =>
        {
            if (Keyboard.Modifiers.HasFlag(ModifierKeys.Alt)) { Manage(); return; }
            if (dropdown?.IsOpen == true) { dropdown.IsOpen = false; return; }
            var tab = Active;
            var tree = Library.BookmarkTree();
            dropdown = BookmarkMenu(tree);
            if (tree.Count == 0)
            {
                dropdown.Items.Clear();
                dropdown.Items.Add(new MenuItem { Header = "No bookmarks yet", IsEnabled = false });
            }
            dropdown.Items.Add(new Separator());
            var page = new MenuItem
            {
                Header = kept ? "Edit This Bookmark…" : "Add This Page",
                Icon = BookmarkMark(kept), IsEnabled = target != null
            };
            page.Click += (_, _) => BookmarkTab(tab);
            dropdown.Items.Add(page);
            var manage = new MenuItem { Header = "Manage Bookmarks…" };
            manage.Click += (_, _) => Manage();
            dropdown.Items.Add(manage);
            if (!top && !buttonsUp)
            {
                dropdown.PlacementTarget = anchor;
                dropdown.Placement = Prefs.SidebarOnRight ? PlacementMode.Left : PlacementMode.Right;
                dropdown.MinWidth = 280;
                dropdown.IsOpen = true;
            }
            else ShowBookmarkMenu(anchor, dropdown);
        });
        door.MinHeight = door.Width = door.Height = 26;
        door.Padding = new Thickness(0);
        door.Content = BookmarkMark(kept);
        if (kept) AutomationProperties.SetItemStatus(door, "Bookmarked");
        door.MouseEnter += (_, _) => door.Content = BookmarkMark(kept, top ? "Ink" : "RowHoverText");
        door.MouseLeave += (_, _) => door.Content = BookmarkMark(kept);
        door.Unloaded += (_, _) => { if (dropdown != null) dropdown.IsOpen = false; };
        door.PreviewMouseRightButtonUp += (_, args) => { args.Handled = true; Manage(); };
        door.MouseDoubleClick += (_, args) =>
        {
            if (args.ChangedButton != MouseButton.Left) return;
            args.Handled = true;
            Manage();
        };
        door.MouseDown += (_, args) =>
        {
            if (args.ChangedButton != MouseButton.Middle) return;
            args.Handled = true;
            Manage();
        };
        return door;

        void Manage()
        {
            if (dropdown != null) dropdown.IsOpen = false;
            ShowLibrary(LibraryPage.Bookmarks);
        }
    }

    // Keep at least one tab and the space switcher reachable even with many
    // pinned extensions. Only the tools above the switcher scroll when crowded.
    private sealed class ColumnTools(double reserved) : ScrollViewer
    {
        protected override Size MeasureOverride(Size constraint)
        {
            constraint.Height = Math.Max(0, constraint.Height - reserved);
            return base.MeasureOverride(constraint);
        }
    }

    private FrameworkElement MakeFoot(double room)
    {
        var vertical = icons || OpeningIcons;
        var spread = !browser.HidesPins && !PrivateWindow && Prefs.ShowsSpacesSpread;
        var profile = ShowProfileDoor;
        var bookmarks = !browser.HidesPins && !Prefs.HideBookmarksButton && !buttonsUp;
        var extensions = ShowExtensionDoor && !puzzleAtTop && !ExtensionsInToolbar;
        var spaces = ShowsSpaceSwitcher && !buttonsUp;
        var downloads = !buttonsUp && !browser.HidesPins;

        if (vertical)
        {
            var column = new DockPanel { HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 0, 0, 2) };
            AutomationProperties.SetAutomationId(column, "SidebarFooter");
            var leading = new StackPanel();
            if (downloads) AddDownloadDoor(leading);
            if (!PinnedAtAddress && !ExtensionsInToolbar)
                foreach (var pin in PinnedExtensions()) Add(leading, pin);
            if (extensions) Add(leading, ExtensionButton());
            if (bookmarks) Add(leading, BookmarkDoor());
            var trailing = new StackPanel();
            if (profile) Add(trailing, Profile());
            if (spread) Add(trailing, Spread());
            var reserved = Metrics.iconTile + 8 + 28 * (trailing.Children.Count + (spaces ? 1 : 0));
            var tools = new ColumnTools(reserved)
            {
                Content = leading, Focusable = false, PanningMode = PanningMode.VerticalOnly,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                VerticalScrollBarVisibility = ScrollBarVisibility.Hidden
            };
            AutomationProperties.SetAutomationId(tools, "ColumnTools");
            DockPanel.SetDock(tools, Dock.Top);
            column.Children.Add(tools);
            DockPanel.SetDock(trailing, Dock.Bottom);
            column.Children.Add(trailing);
            if (spaces && Prefs.SpaceButtons) column.Children.Add(MakeAdaptiveSpaceButtons(vertical: true));
            else if (spaces) Add(column, SpaceMenuButton());
            else column.LastChildFill = false;
            return column;
        }

        var foot = new WrapPanel { Margin = new Thickness(0, 0, 0, 4) };
        AutomationProperties.SetAutomationId(foot, "SidebarFooter");
        var shown = spaces && Prefs.SpaceButtons ? SpacesForButtons() : [];
        var slots = SpaceButtons.Slots(Prefs.SpaceButtons, shown.Length, Prefs.SpacePlus);
        var downloadSlot = downloads && (Prefs.AlwaysShowDownloads || app.Fetches.Listed(CurrentProfile).Any() ||
            app.Fetches.Running(CurrentProfile).Any() || app.Fetches.JustCompleted(CurrentProfile) || HasFloatingDownloads);
        var doors = (spread ? 1 : 0) + (profile ? 1 : 0) + (bookmarks ? 1 : 0) + (extensions ? 1 : 0) + (downloadSlot ? 1 : 0);
        var separate = slots > 0 && doors * 28 + slots * 22 - 2 <= room;
        var dotSlot = spaces && !separate;
        if (spread) Add(foot, Spread());
        if (profile) Add(foot, Profile());
        if (dotSlot) Add(foot, SpaceMenuButton());
        if (!PinnedAtAddress && !ExtensionsInToolbar)
        {
            // The puzzle still exposes any pins that cannot fit beside the permanent buttons.
            var reserved = doors + (separate ? slots : dotSlot ? 1 : 0);
            var across = Math.Max(0, (int)((room + 2) / 28) - reserved);
            if (across > 0)
            {
                var pins = PinnedExtensions().Take(2 * across).ToArray();
                if (pins.Length > 0)
                {
                    var run = new WrapPanel { Width = 28 * Math.Min(across, pins.Length), VerticalAlignment = VerticalAlignment.Center };
                    foreach (var pin in pins) Add(run, pin);
                    foot.Children.Add(run);
                }
            }
        }
        if (extensions) Add(foot, ExtensionButton());
        if (bookmarks) Add(foot, BookmarkDoor());
        if (separate)
        {
            var end = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
            if (downloads) AddDownloadDoor(end);
            var buttonRoom = room - doors * 28;
            if (Prefs.SpacePlus)
            {
                var plusWidth = Math.Clamp(buttonRoom - shown.Length * 22, 20, 26);
                end.Children.Add(NewSpaceButton(plusWidth));
                buttonRoom -= plusWidth;
            }
            var middle = MakeSpaceButtons(shown, separatePlus: true, room: buttonRoom);
            var row = new Grid { Margin = new Thickness(0, 0, 0, 4) };
            AutomationProperties.SetAutomationId(foot, "");
            AutomationProperties.SetAutomationId(row, "SidebarFooter");
            foot.Margin = new Thickness(0);
            foot.VerticalAlignment = middle.VerticalAlignment = end.VerticalAlignment = VerticalAlignment.Center;
            var unconstrained = new Size(double.PositiveInfinity, double.PositiveInfinity);
            foot.Measure(unconstrained);
            end.Measure(unconstrained);
            middle.Measure(unconstrained);
            var remaining = room - middle.DesiredSize.Width;
            var sideRoom = Math.Max(0, Math.Min(remaining / 2, remaining - Math.Max(foot.DesiredSize.Width, end.DesiredSize.Width)));
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto, MinWidth = sideRoom });
            row.ColumnDefinitions.Add(new ColumnDefinition());
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto, MinWidth = sideRoom });
            Grid.SetColumn(middle, 1);
            Grid.SetColumn(end, 2);
            row.Children.Add(foot);
            row.Children.Add(middle);
            row.Children.Add(end);
            return row;
        }
        if (downloads) AddDownloadDoor(foot);
        return foot;

        void Add(Panel target, Button item)
        {
            item.MinHeight = item.Width = item.Height = 26;
            item.Padding = new Thickness(0);
            item.Margin = vertical ? new Thickness(0, 2, 0, 0) : new Thickness(0, 0, 2, 0);
            target.Children.Add(item);
        }
        Button Profile() => ToolButton("person.crop.circle", "Profiles", ShowProfiles);
        Button Spread() => Design.Button(Symbols.Draw("rectangle.split.3x1", size: 14), "Every space side by side", ShowSpacesSpread);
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
