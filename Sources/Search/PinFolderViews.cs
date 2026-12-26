using System.Globalization;
using System.Net.Http;
using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private const string PinFolderFormat = "Search.Windows.PinFolder";
    private const double PinFolderIndent = 14;
    private const double SectionRowGap = 2;
    private TabGroup? animatingSection;
    private bool restoreSectionFocus;
    private readonly CancellationTokenSource feedRequests = new();
    private readonly DispatcherTimer feedTimer = new() { Interval = TimeSpan.FromSeconds(5) };
    private readonly SemaphoreSlim feedSlots = new(4);

    private void StartFeedRefresh()
    {
        if (feedTimer.IsEnabled) return;
        feedTimer.Tick += (_, _) =>
        {
            feedTimer.Interval = TimeSpan.FromMinutes(30);
            if (!Prefs.ShowsPinRows || !Prefs.PinFolders) return;
            foreach (var group in SpaceRows.SelectMany(space => space.Groups).Where(group => group.IsLive).ToArray())
                _ = RefreshFeed(group);
        };
        feedTimer.Start();
    }

    internal async void AskForFeed(TabGroup? parent = null)
    {
        if (AskText("New Live Folder", "https://") is not { } address) return;
        if (Feed.Address(address) is not { } url) { Status("Enter a website or feed address."); return; }
        await AddFeed(url, parent);
    }

    internal async Task<TabGroup?> AddFeed(Uri url, TabGroup? parent = null)
    {
        var space = browser.Space;
        try
        {
            var read = await Feed.Load(url, feedRequests.Token);
            if (closed || !SpaceRows.Contains(space)) return null;
            var group = new TabGroup
            {
                Name = string.Concat(read.Title.EnumerateRunes().Take(200)), PinFolder = true, FeedUrl = read.Feed.AbsoluteUri,
                Items = read.Items, ParentId = PinTree.CanMake(space, parent?.Id) ? parent?.Id : null
            };
            space.Groups.Add(group);
            if (parent != null && group.ParentId == parent.Id) parent.Collapsed = false;
            Prefs.ListPins = Prefs.PinFolders = true;
            FolderChanged();
            return group;
        }
        catch (Exception error) when (error is HttpRequestException or IOException or InvalidDataException or OperationCanceledException)
        {
            if (!closed) Status(error is InvalidDataException ? error.Message : "Could not load a feed from " + url.Host + ".");
            return null;
        }
    }

    internal async Task RefreshFeed(TabGroup folder)
    {
        if (closed || folder.Fetching || !Prefs.ShowsPinRows || !Prefs.PinFolders || Feed.Address(folder.FeedUrl) is not { } url) return;
        folder.Fetching = true;
        try
        {
            var token = feedRequests.Token;
            await feedSlots.WaitAsync(token);
            try
            {
                if (!StillHere()) return;
                var read = await Feed.Load(url, token);
                if (!StillHere()) return;
                var items = Feed.KeepingIds(read.Items, folder.Items ?? []);
                var changed = folder.Items is null || !items.SequenceEqual(folder.Items);
                if (changed) { folder.Items = items; app.Dirty(); }
                var failed = folder.FeedFailed;
                folder.FeedFailed = false;
                if ((changed || failed) && browser.Space.Groups.Contains(folder)) DrawChrome();
            }
            finally { feedSlots.Release(); }
        }
        catch (Exception error) when (error is HttpRequestException or IOException or InvalidDataException or OperationCanceledException)
        {
            if (!StillHere()) return;
            folder.FeedFailed = true;
            if (browser.Space.Groups.Contains(folder)) DrawChrome();
        }
        finally { folder.Fetching = false; }

        bool StillHere() => !closed && Prefs.PinFolders && Prefs.ShowsPinRows && Feed.Address(folder.FeedUrl) == url &&
            SpaceRows.Any(space => space.Groups.Contains(folder));
    }

    internal void CreatePinFolder(TabGroup? parent = null)
    {
        if (PrivateWindow) return;
        if (!PinTree.CanMake(browser.Space, parent?.Id)) return;
        if (AskText("New Folder", "New Folder") is not { } name) return;
        if (browser.NewPinFolder(name, parent?.Id) != null) FolderChanged();
    }

    private void FolderChanged()
    {
        Draw();
        app.Dirty();
    }

    private Button MakeSectionHeading(TabGroup group, int depth, bool horizontal, bool compact, Tab? member)
    {
        var folder = group.PinFolder;
        var arc = folder && !horizontal && Prefs.ArcSidebar;
        var mark = Prefs.RoomyTabs ? 17 : 15;
        var titleSize = compact ? 9.5 : folder && Prefs.RoomyTabs ? 14 : 12.5;
        var title = new Grid();
        var line = new DockPanel();
        var surface = new Grid();
        var label = Design.Text("", "Muted", titleSize);
        var kind = folder ? "Folder" : "Group";
        label.FontWeight = FontWeights.Medium;
        title.Children.Add(label);
        surface.Children.Add(line);
        var heading = Design.Button(surface, group.Name, () => { }, compact ? "Tile" : null);
        heading.Tag = new CornerRadius(compact ? 6 : arc ? 10 : 9);
        if (!SystemParameters.HighContrast && group.FolderColour is > 0 &&
            ParseColor(SpacePalette.Colour(group.FolderColour.Value)) is { } tint)
            heading.Background = new SolidColorBrush(tint) { Opacity = Design.IsDark(Prefs.Look) ? .11 : .07 };
        heading.Height = compact ? 18 : horizontal ? 28 : !folder ? 24 : Prefs.RoomyTabs ? 36 : 28;
        heading.MinHeight = 0;
        heading.Margin = horizontal ? new Thickness(0, 0, SectionRowGap, 0) : new Thickness(0, 0, 0, SectionRowGap);
        heading.Padding = compact ? new Thickness(0) : new Thickness(folder && !horizontal ? 10 : 9, 0, 9, 0);
        heading.HorizontalContentAlignment = compact ? HorizontalAlignment.Center : HorizontalAlignment.Stretch;
        if (folder && !horizontal && !compact)
            line.Margin = new Thickness(depth * PinFolderIndent, 0, 0, 0);

        var showArrow = compact || !horizontal && (!folder || !arc);
        var hoverArrow = showArrow && !compact && !folder;
        var arrow = showArrow ? Symbols.Draw("chevron.down", Prefs.HighContrastTabs ? "Ink" : "Muted",
            compact ? 6.5 : folder ? 10 : 9) : null;
        if (arrow is not null)
        {
            var rotation = new RotateTransform(group.Collapsed ? -90 : 0);
            arrow.RenderTransform = rotation;
            arrow.RenderTransformOrigin = new Point(.5, .5);
            arrow.IsHitTestVisible = false;
            AutomationProperties.SetAutomationId(arrow, "SectionDisclosure");
            arrow.Margin = compact ? new Thickness(2, 0, 0, 0) : folder ? new Thickness(0, 0, 6, 0) : new Thickness(8, 0, 0, 0);
            DockPanel.SetDock(arrow, !compact && folder ? Dock.Left : Dock.Right);
            line.Children.Add(arrow);
            if (ReferenceEquals(animatingSection, group) && SystemParameters.ClientAreaAnimation)
                heading.Loaded += AnimateDisclosure;

            void AnimateDisclosure(object sender, RoutedEventArgs args)
            {
                heading.Loaded -= AnimateDisclosure;
                rotation.BeginAnimation(RotateTransform.AngleProperty, new DoubleAnimation(group.Collapsed ? 0 : -90,
                    rotation.Angle, TimeSpan.FromMilliseconds(150))
                {
                    FillBehavior = FillBehavior.Stop,
                    EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }
                });
            }
        }

        FrameworkElement? markIcon = null;
        if (folder && !compact)
        {
            markIcon = DrawFolderMark(group, mark * (group.Collapsed && !group.IsLive ? 1 : arc ? .85 : .8));
            var cell = new Grid { Width = mark, Margin = new Thickness(0, 0, arc ? 10 : 8, 0) };
            cell.Children.Add(markIcon);
            line.Children.Add(cell);
            if (arc) AddFolderGuides(surface, depth, mark);
        }
        line.Children.Add(title);
        if (compact) label.FontWeight = FontWeights.SemiBold;

        var click = new DispatcherTimer(DispatcherPriority.Input)
        {
            Interval = TimeSpan.FromMilliseconds(System.Windows.Forms.SystemInformation.DoubleClickTime)
        };
        heading.Click += (_, args) => { if (args.OriginalSource == heading) Fold(); };
        click.Tick += (_, _) => { click.Stop(); Fold(); };
        heading.PreviewMouseLeftButtonUp += (_, args) =>
        {
            if (!heading.IsMouseCaptured || !heading.IsPressed) return;
            // Keep the row attached through the entire native double-click interval.
            args.Handled = true;
            heading.ReleaseMouseCapture();
            click.Start();
        };
        heading.PreviewMouseDoubleClick += (_, args) =>
        {
            if (args.ChangedButton != MouseButton.Left || nameEditor?.IsKeyboardFocusWithin == true) return;
            args.Handled = true;
            Rename();
        };
        heading.PreviewKeyDown += (_, args) =>
        {
            if (Keyboard.Modifiers != ModifierKeys.None ||
                (nameEditor != null && (args.OriginalSource == nameEditor || nameEditor.IsKeyboardFocusWithin))) return;
            switch (args.Key)
            {
                case Key.F2: Rename(); break;
                case Key.Enter: Fold(); break;
                case Key.Left when !group.Collapsed: Fold(); break;
                case Key.Right when group.Collapsed: Fold(); break;
                default: return;
            }
            args.Handled = true;
        };
        heading.MouseEnter += (_, _) => UpdateInk();
        heading.MouseLeave += (_, _) => UpdateInk();
        heading.IsKeyboardFocusWithinChanged += (_, _) => UpdateInk();
        heading.Unloaded += (_, _) => click.Stop();
        heading.ContextMenu = new ContextMenu();
        heading.ContextMenuOpening += (_, args) =>
        {
            click.Stop();
            args.Handled = true;
            Design.ShowMenu(heading, folder ? FolderMenu(group, Rename, Fold) : GroupMenu(group, member, Rename, Fold));
        };

        UpdateName();
        UpdateInk();
        AttachFolderPeek(heading, group);
        if (folder) FolderDrag(heading, group, click.Stop);
        if (ReferenceEquals(animatingSection, group) && restoreSectionFocus)
            heading.Loaded += (_, _) => { if (IsActive) heading.Focus(); };
        return heading;

        void Fold()
        {
            click.Stop();
            if (closed || !heading.IsLoaded || !browser.Space.Groups.Contains(group) ||
                nameEditor?.IsKeyboardFocusWithin == true) return;
            HideHoverCards();
            group.Collapsed = !group.Collapsed;
            animatingSection = group;
            restoreSectionFocus = heading.IsKeyboardFocusWithin;
            try { DrawChrome(); }
            finally { animatingSection = null; restoreSectionFocus = false; }
            app.Dirty();
        }

        void Rename()
        {
            click.Stop();
            if (closed || !heading.IsLoaded || nameEditor is not null || !browser.Space.Groups.Contains(group)) return;
            HideHoverCards();
            EditSectionName(heading, title, group, compact, horizontal, kind, titleSize, UpdateName, UpdateInk);
        }

        void UpdateName()
        {
            label.Text = compact ? group.Name.Length == 0 ? "•" : StringInfo.GetNextTextElement(group.Name).ToUpperInvariant() : group.Name;
            AutomationProperties.SetName(heading, group.Name);
            AutomationProperties.SetItemStatus(heading, (group.Collapsed ? "Collapsed " : "Expanded ") + kind.ToLowerInvariant());
            AutomationProperties.SetHelpText(heading, "Press F2 to rename.");
            AutomationProperties.SetAutomationId(heading, "SectionHeading-" + group.Id);
            if (folder && group.IsLive)
            {
                var tip = group.FeedFailed ? "Couldn’t refresh" : Feed.Address(group.FeedUrl)?.Host ?? group.FeedUrl;
                heading.ToolTip = !compact ? tip : group.Name + (group.Collapsed ? " — folded" : " — " + tip);
            }
            else if (heading.ToolTip != null)
                heading.ToolTip = compact && group.Collapsed ? group.Name + " — folded" : group.Name;
        }

        void UpdateInk()
        {
            var highlighted = heading.IsMouseOver || heading.IsKeyboardFocusWithin;
            var editing = nameEditor is not null && title.Children.Contains(nameEditor);
            var ink = Prefs.HighContrastTabs || arc || compact && highlighted;
            Design.Use(label, TextBlock.ForegroundProperty, ink ? "Ink" : "Muted");
            label.Opacity = Prefs.HighContrastTabs || SystemParameters.HighContrast || !arc || compact ? 1 : highlighted ? .92 : .76;
            if (markIcon != null && arc && (SystemParameters.HighContrast || group.FolderColour is not > 0))
                markIcon.Opacity = label.Opacity;
            if (arrow != null && hoverArrow) arrow.Visibility = editing || !highlighted ? Visibility.Hidden : Visibility.Visible;
        }
    }

    private void EditSectionName(Button heading, Grid title, TabGroup group, bool compact, bool horizontal,
        string kind, double titleSize, Action updateName, Action updateInk)
    {
        var field = Design.Entry(kind + " name", group.Name);
        field.FontSize = compact ? group.PinFolder && Prefs.RoomyTabs ? 14 : 12.5 : titleSize;
        field.FontWeight = FontWeights.Medium;
        field.MinHeight = 0;
        field.Padding = new Thickness(0);
        field.BorderThickness = new Thickness(0);
        field.Background = Brushes.Transparent;
        nameEditor = field;
        Popup? popup = null;
        var label = title.Children[0];
        field.PreviewKeyDown += (_, args) =>
        {
            if (args.Key is not (Key.Enter or Key.Escape)) return;
            args.Handled = true;
            Finish(args.Key == Key.Enter, focusHeading: true);
        };
        field.Loaded += (_, _) =>
        {
            _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
            {
                if (field != nameEditor || !field.IsLoaded) return;
                field.Focus();
                field.SelectAll();
            });
        };
        heading.Unloaded += OnHeadingUnloaded;

        if (compact)
        {
            var panel = new Border { Child = field, Padding = new Thickness(10), Width = 180, CornerRadius = new(8), BorderThickness = new(1) };
            Design.Use(panel, Border.BackgroundProperty, "Ground");
            Design.Use(panel, Border.BorderBrushProperty, "Hairline");
            popup = new Popup
            {
                Child = panel, PlacementTarget = heading, StaysOpen = false, AllowsTransparency = true,
                Placement = Prefs.SidebarOnRight ? PlacementMode.Left : PlacementMode.Right
            };
            popup.Closed += (_, _) => Finish(true);
            title.Children.Add(popup);
            popup.IsOpen = true;
        }
        else
        {
            if (horizontal) field.MinWidth = Math.Max(60, title.ActualWidth);
            label.Visibility = Visibility.Collapsed;
            title.Children.Add(field);
            field.LostKeyboardFocus += (_, _) => Finish(true);
        }
        updateInk();

        void OnHeadingUnloaded(object sender, RoutedEventArgs args) => Finish(false);

        void Finish(bool commit, bool focusHeading = false)
        {
            if (nameEditor != field) return;
            nameEditor = null;
            heading.Unloaded -= OnHeadingUnloaded;
            var name = field.Text.Trim();
            if (commit && name.Length > 0 && browser.Space.Groups.Contains(group))
            {
                if (group.PinFolder && StringInfo.ParseCombiningCharacters(name) is { Length: > 200 } letters)
                    name = name[..letters[200]];
                if (name != group.Name)
                {
                    group.Name = name;
                    updateName();
                    app.Dirty();
                }
            }
            if (popup is null)
            {
                title.Children.Remove(field);
                label.Visibility = Visibility.Visible;
            }
            else
            {
                popup.IsOpen = false;
                title.Children.Remove(popup);
            }
            updateInk();
            if (focusHeading && heading.IsLoaded) heading.Focus();
        }
    }

    private static readonly Geometry OpenFolderMark = Geometry.Parse("M.9,3.1 Q.9,2.1 1.9,2.1 H4.35 L5.55,3.05 H10.1 Q11.1,3.05 11.1,4.05 V8.7 Q11.1,9.7 10.1,9.7 H1.9 Q.9,9.7 .9,8.7 Z");
    private static readonly Geometry FeedFolderMark = Geometry.Parse("M2,9.5 A1,1 0 1 1 4,9.5 A1,1 0 1 1 2,9.5 M2,6 A4,4 0 0 1 6,10 M2,2 A8,8 0 0 1 10,10");

    private FrameworkElement DrawFolderMark(TabGroup group, double size)
    {
        var tint = group.FolderColour is > 0 && !SystemParameters.HighContrast ?
            ParseColor(SpacePalette.Colour(group.FolderColour.Value)) : null;
        var brush = tint.HasValue ? "SectionMark" : Prefs.HighContrastTabs || Prefs.ArcSidebar ? "Ink" : "Muted";

        FrameworkElement icon;
        if (group.IsLive || !group.Collapsed)
        {
            var shape = new System.Windows.Shapes.Path
            {
                Data = group.IsLive ? FeedFolderMark : OpenFolderMark, Stretch = Stretch.Uniform,
                Width = size, Height = size, HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center, IsHitTestVisible = false,
                StrokeThickness = 1.2, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round
            };
            Design.Use(shape, group.IsLive ? Shape.StrokeProperty : Shape.FillProperty, brush);
            icon = shape;
        }
        else icon = Symbols.Draw("folder", brush, size);
        if (tint is { } color) icon.Resources[brush] = new SolidColorBrush(color);
        return icon;
    }

    private static void AddFolderGuides(Grid surface, int depth, double mark)
    {
        for (var level = 0; level < depth; level++)
        {
            var guide = new Border { Width = 1, Margin = new Thickness(mark / 2 + level * PinFolderIndent, 0, 0, 0),
                HorizontalAlignment = HorizontalAlignment.Left, Opacity = .7, IsHitTestVisible = false };
            Design.Use(guide, Border.BackgroundProperty, "Hairline");
            surface.Children.Insert(0, guide);
        }
    }

    private Button MakeFeedFolderRow(FeedItem post, Uri link, int depth, bool horizontal, bool compact)
    {
        var icon = Symbols.Draw("doc", "Ink", compact ? 11 : 10);
        FrameworkElement content = icon;
        if (!compact)
        {
            var line = new DockPanel { Margin = new Thickness(horizontal ? 0 : depth * PinFolderIndent, 0, 0, 0) };
            line.Children.Add(new Grid { Width = 15, Margin = new Thickness(0, 0, 8, 0), Children = { icon } });
            line.Children.Add(Design.Text(post.Title, "Ink", Prefs.RoomyTabs ? 14 : 12.5));
            var surface = new Grid { Children = { line } };
            if (!horizontal && Prefs.ArcSidebar) AddFolderGuides(surface, depth, Prefs.RoomyTabs ? 17 : 15);
            content = surface;
        }
        var row = Design.Button(content, post.Title, () => OpenTab(link.AbsoluteUri));
        row.ToolTip = compact ? post.Title : link.AbsoluteUri;
        row.Tag = new CornerRadius(9);
        row.MinHeight = 0;
        row.Height = compact ? Metrics.iconTile : horizontal ? 28 : Prefs.RoomyTabs ? 36 : 28;
        row.Margin = horizontal ? new Thickness(0, 0, SectionRowGap, 0) : new Thickness(0, 0, 0, SectionRowGap);
        row.Padding = compact ? new Thickness(0) : new Thickness(9, 0, 9, 0);
        row.HorizontalContentAlignment = compact ? HorizontalAlignment.Center : HorizontalAlignment.Stretch;
        return row;
    }

    private ContextMenu GroupMenu(TabGroup group, Tab? member, Action rename, Action fold)
    {
        var menu = Design.Menu([
            ("Rename Group", rename),
            (group.Collapsed ? "Expand Group" : "Collapse Group", fold)
        ]);
        menu.Items.Add(SectionColors(group));
        menu.Items.Add(new Separator());
        menu.Items.Add(SectionMenuItem("Ungroup Tabs", () => { PinTree.Remove(browser.Space, group); FolderChanged(); }));
        menu.Items.Add(SectionMenuItem("Close Group", () => { if (member != null) CloseSet(TabCloseAction.Group, member); }));
        return menu;
    }

    private ContextMenu FolderMenu(TabGroup folder, Action rename, Action fold)
    {
        var space = browser.Space;
        var menu = Design.Menu([
            ("Rename Folder", rename),
            (folder.Collapsed ? "Expand Folder" : "Collapse Folder", fold)
        ]);
        menu.Items.Add(SectionColors(folder));
        if (folder.IsLive) menu.Items.Add(SectionMenuItem("Refresh", () => _ = RefreshFeed(folder)));
        else if (PinTree.CanMake(space, folder.Id))
        {
            menu.Items.Add(SectionMenuItem("New Folder Inside", () => CreatePinFolder(folder)));
            menu.Items.Add(SectionMenuItem("New Live Folder Inside…", () => AskForFeed(folder)));
        }
        var move = new MenuItem { Header = "Move Folder To" };
        move.Items.Add(SectionMenuItem("Top of Pinned Rows", () => Move(null)));
        foreach (var parent in space.Groups.Where(group => group.PinFolder && PinTree.CanMove(space, folder.Id, group.Id)))
        {
            var entry = SectionMenuItem(parent.Name, () => Move(parent.Id));
            entry.IsChecked = parent.Id == folder.ParentId;
            entry.Margin = new Thickness((PinTree.Depth(space, parent.Id) - 1) * 10, 0, 0, 0);
            move.Items.Add(entry);
        }
        menu.Items.Add(move);
        var spaces = new MenuItem { Header = "Move Folder to Space" };
        foreach (var destination in SpaceRows.Where(item => item != space && item.SharesStore(space)))
            spaces.Items.Add(SectionMenuItem(destination.Name, () =>
            {
                if (browser.MovePinFolder(folder, destination)) FolderChanged();
                else Status("Separate split pages before moving this folder.");
            }));
        if (spaces.HasItems) menu.Items.Add(spaces);
        menu.Items.Add(new Separator());
        menu.Items.Add(SectionMenuItem("Delete Folder", () => { PinTree.Remove(space, folder); FolderChanged(); }));
        if (browser.FolderPins(folder).Count > 0)
            menu.Items.Add(SectionMenuItem("Delete Folder and Pins", () => DeleteFolderAndPins(folder)));
        return menu;

        void Move(Guid? parent)
        {
            if (PinTree.Move(space, folder.Id, parent)) FolderChanged();
        }
    }

    private MenuItem SectionColors(TabGroup group)
    {
        var colors = new MenuItem { Header = "Color" };
        foreach (var (name, index) in SpacePalette.Names.Select((name, index) => (name, index)))
        {
            var item = SectionMenuItem(name, () => { group.FolderColour = index == 0 ? null : index; FolderChanged(); });
            item.IsChecked = (group.FolderColour ?? 0) == index;
            if (ParseColor(SpacePalette.Colour(index)) is { } color)
                item.Icon = new Border { Background = new SolidColorBrush(color), Width = 12, Height = 12, CornerRadius = new(6) };
            colors.Items.Add(item);
        }
        return colors;
    }

    private static MenuItem SectionMenuItem(string title, Action run)
    {
        var item = new MenuItem { Header = title };
        item.Click += (_, _) => run();
        return item;
    }

    private void DeleteFolderAndPins(TabGroup folder)
    {
        var ids = PinTree.Subtree(browser.Space, folder.Id);
        var doomed = browser.FolderPins(folder).OrderBy(tab => tab == Active).ToArray();
        if (!doomed.All(CanCloseDocument)) return;
        browser.Space.Groups.RemoveAll(item => ids.Contains(item.Id));
        browser.CloseTogether(() =>
        {
            foreach (var tab in doomed)
                if (browser.Space.Tabs.Contains(tab)) CloseTab(tab, single: true, deletePin: true);
        });
        FolderChanged();
    }

    private void FolderDrag(Button heading, TabGroup folder, Action cancelClick)
    {
        var start = new Point();
        heading.PreviewMouseLeftButtonDown += (_, args) => start = args.GetPosition(heading);
        heading.PreviewMouseMove += (_, args) =>
        {
            if (nameEditor?.IsKeyboardFocusWithin == true || args.LeftButton != MouseButtonState.Pressed || !heading.IsMouseCaptured) return;
            var delta = args.GetPosition(heading) - start;
            if (Math.Abs(delta.X) < SystemParameters.MinimumHorizontalDragDistance &&
                Math.Abs(delta.Y) < SystemParameters.MinimumVerticalDragDistance) return;
            cancelClick();
            HideHoverCards();
            try { DragDrop.DoDragDrop(heading, new DataObject(PinFolderFormat, folder.Id.ToString()), DragDropEffects.Move); }
            finally
            {
                cancelClick();
                if (heading.IsMouseCaptured) heading.ReleaseMouseCapture();
            }
        };
        heading.PreviewDrop += (_, args) =>
        {
            if (DraggedFolder(args) is not { } carry) return;
            args.Handled = true;
            if (carry == folder) return;
            var before = folder.IsLive || args.GetPosition(heading).Y < heading.ActualHeight / 3;
            if (PinTree.Move(browser.Space, carry.Id, before ? folder.ParentId : folder.Id, before ? folder.Id : null))
                FolderChanged();
        };
    }

    private TabGroup? DraggedFolder(DragEventArgs args) =>
        args.Data.GetDataPresent(PinFolderFormat) && Guid.TryParse(args.Data.GetData(PinFolderFormat) as string, out var id)
            ? browser.Space.Groups.Find(group => group.PinFolder && group.Id == id) : null;
}
