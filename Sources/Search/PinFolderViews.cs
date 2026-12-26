using System.Net.Http;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private const string PinFolderFormat = "Search.Windows.PinFolder";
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

    private DockPanel PinFolderHeading(TabGroup folder)
    {
        var heading = new DockPanel();
        var arrow = Symbols.Draw(folder.Collapsed ? "chevron.right" : "chevron.down", "Ink", 10);
        arrow.Width = 10;
        arrow.Margin = new Thickness(0, 0, 5, 0);
        heading.Children.Add(arrow);

        var icon = Symbols.Draw("folder", "Ink", 16);
        icon.Width = 16;
        icon.Margin = new Thickness(0, 0, 7, 0);
        if (!SystemParameters.HighContrast && folder.FolderColour is int index &&
            ParseColor(SpacePalette.Colour(index)) is { } color)
            icon.Resources["Ink"] = new SolidColorBrush(color);
        heading.Children.Add(icon);

        var label = Design.Text(folder.Name, "Ink", Prefs.RoomyTabs ? 14 : 13);
        label.FontWeight = FontWeights.Medium;
        heading.Children.Add(label);
        return heading;
    }

    private ContextMenu FolderMenu(TabGroup folder)
    {
        var space = browser.Space;
        var menu = Design.Menu([
            ("Rename Folder", () =>
            {
                if (AskText("Rename Folder", folder.Name)?.Trim() is not { Length: > 0 } name) return;
                folder.Name = name;
                FolderChanged();
            }),
            (folder.Collapsed ? "Expand Folder" : "Collapse Folder", () =>
            {
                folder.Collapsed = !folder.Collapsed;
                FolderChanged();
            })
        ]);
        var colors = new MenuItem { Header = "Color" };
        foreach (var (name, index) in SpacePalette.Names.Select((name, index) => (name, index)))
        {
            var choice = Item(name, () => { folder.FolderColour = index == 0 ? null : index; FolderChanged(); });
            choice.IsChecked = (folder.FolderColour ?? 0) == index;
            if (ParseColor(SpacePalette.Colour(index)) is { } color)
                choice.Icon = new Border { Background = new SolidColorBrush(color), Width = 12, Height = 12, CornerRadius = new(6) };
            colors.Items.Add(choice);
        }
        menu.Items.Add(colors);
        if (folder.IsLive) menu.Items.Add(Item("Refresh", () => _ = RefreshFeed(folder)));
        else if (PinTree.CanMake(space, folder.Id))
        {
            menu.Items.Add(Item("New Folder Inside", () => CreatePinFolder(folder)));
            menu.Items.Add(Item("New Live Folder Inside…", () => AskForFeed(folder)));
        }
        var move = new MenuItem { Header = "Move Folder To" };
        move.Items.Add(Item("Top of Pinned Rows", () => Move(null)));
        foreach (var parent in space.Groups.Where(group => group.PinFolder && PinTree.CanMove(space, folder.Id, group.Id)))
        {
            var entry = Item(parent.Name, () => Move(parent.Id));
            entry.IsChecked = parent.Id == folder.ParentId;
            entry.Margin = new Thickness((PinTree.Depth(space, parent.Id) - 1) * 10, 0, 0, 0);
            move.Items.Add(entry);
        }
        menu.Items.Add(move);
        var spaces = new MenuItem { Header = "Move Folder to Space" };
        foreach (var destination in SpaceRows.Where(item => item != space && item.Profile == space.Profile))
            spaces.Items.Add(Item(destination.Name, () =>
            {
                if (browser.MovePinFolder(folder, destination)) FolderChanged();
                else Status("Separate split pages before moving this folder.");
            }));
        if (spaces.HasItems) menu.Items.Add(spaces);
        menu.Items.Add(new Separator());
        menu.Items.Add(Item("Delete Folder", () => { PinTree.Remove(space, folder); FolderChanged(); }));
        if (browser.FolderPins(folder).Count > 0)
            menu.Items.Add(Item("Delete Folder and Pins", () => DeleteFolderAndPins(folder)));
        return menu;

        void Move(Guid? parent)
        {
            if (PinTree.Move(space, folder.Id, parent)) FolderChanged();
        }

        static MenuItem Item(string title, Action run)
        {
            var item = new MenuItem { Header = title };
            item.Click += (_, _) => run();
            return item;
        }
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

    private void FolderDrag(Button heading, TabGroup folder)
    {
        var start = new Point();
        heading.PreviewMouseLeftButtonDown += (_, args) => start = args.GetPosition(heading);
        heading.PreviewMouseMove += (_, args) =>
        {
            if (args.LeftButton != MouseButtonState.Pressed || !heading.IsMouseCaptured) return;
            var delta = args.GetPosition(heading) - start;
            if (Math.Abs(delta.X) < SystemParameters.MinimumHorizontalDragDistance &&
                Math.Abs(delta.Y) < SystemParameters.MinimumVerticalDragDistance) return;
            HideHoverCards();
            DragDrop.DoDragDrop(heading, new DataObject(PinFolderFormat, folder.Id.ToString()), DragDropEffects.Move);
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
