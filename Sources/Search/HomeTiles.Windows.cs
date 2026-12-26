using System.Net.Http;
using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed class HomeIcons(Func<HttpMessageHandler>? connection = null)
{
    // Null also records a request in flight or an icon missing this session.
    private readonly Dictionary<(string Profile, string Origin), ImageSource?> homeIcons = [];

    internal ImageSource? Cached(string profile, Uri page, Library? library = null)
    {
        var existing = homeIcons.GetValueOrDefault((profile, page.GetLeftPart(UriPartial.Authority)));
        if (existing != null || library?.TileIcon(page) is not { } pixels) return existing;
        var restored = BitmapSource.Create(Library.TileIconSide, Library.TileIconSide, 96, 96, PixelFormats.Pbgra32,
            null, pixels, Library.TileIconSide * 4);
        restored.Freeze();
        Keep(profile, page, restored);
        return restored;
    }

    internal bool Persist(string profile, Uri page, Library library, bool isPrivate)
    {
        if (isPrivate || Cached(profile, page) is not { } image || !library.IsHomeTile(page)) return false;
        try
        {
            const int side = Library.TileIconSide;
            var drawing = new DrawingVisual();
            using (var context = drawing.RenderOpen()) context.DrawImage(image, new Rect(0, 0, side, side));
            var thumbnail = new RenderTargetBitmap(side, side, 96, 96, PixelFormats.Pbgra32);
            thumbnail.Render(drawing);
            var pixels = new byte[Library.TileIconBytes];
            thumbnail.CopyPixels(pixels, side * 4, 0);
            return library.RememberTileIcon(page, pixels, isPrivate);
        }
        catch (Exception error) when (error is InvalidOperationException or NotSupportedException or COMException
            or ArgumentException or IOException) { return false; }
    }

    internal void Keep(string profile, Uri page, ImageSource image)
    {
        if (homeIcons.Count >= 256) homeIcons.Remove(homeIcons.Keys.First());
        homeIcons[(profile, page.GetLeftPart(UriPartial.Authority))] = image;
    }

    // Only the explicit save of a typed site requests an icon. Opening a
    // blank page, reading a profile or entering private mode never does.
    internal async Task<bool> FetchOnce(string profile, Uri page, CancellationToken token)
    {
        if (TileAddress.Check(page) != null) return false;
        var key = (profile, page.GetLeftPart(UriPartial.Authority));
        if (homeIcons.ContainsKey(key)) return false;
        if (homeIcons.Count >= 256) homeIcons.Remove(homeIcons.Keys.First());
        homeIcons.Add(key, null);
        try
        {
            using var client = new HttpClient(connection?.Invoke() ?? new HttpClientHandler { UseCookies = false, AllowAutoRedirect = false })
            {
                Timeout = TimeSpan.FromSeconds(8), MaxResponseContentBufferSize = 512 * 1024
            };
            var bytes = await client.GetByteArrayAsync(new Uri(page, "/favicon.ico"), token);
            if (token.IsCancellationRequested || homeIcons.GetValueOrDefault(key) != null) return false;
            using var stream = new MemoryStream(bytes, writable: false);
            var icon = new BitmapImage();
            icon.BeginInit();
            icon.StreamSource = stream;
            icon.CacheOption = BitmapCacheOption.OnLoad;
            icon.DecodePixelWidth = icon.DecodePixelHeight = 32;
            icon.EndInit();
            icon.Freeze();
            Keep(profile, page, icon);
            return true;
        }
        catch (Exception error) when (error is HttpRequestException or OperationCanceledException or IOException
            or ArgumentException or InvalidOperationException or NotSupportedException or FormatException or COMException) { return false; }
    }
}

internal sealed partial class App
{
    internal HomeIcons TileIcons { get; } = new();
    internal async Task FetchHomeIcon(string profile, Uri page, bool isPrivate)
    {
        if (isPrivate || IsTest || !Prefs.SiteIcons || !Library(profile).IsHomeTile(page)) return;
        var fetched = await TileIcons.FetchOnce(profile, page, stop.Token);
        if (IsExiting) return;
        if (TileIcons.Persist(profile, page, Library(profile), isPrivate)) Dirty();
        if (fetched) RefreshHomeWindows(profile);
    }
}

// Scope the payload to the row that initiated it. Neither a stale drag after
// a redraw nor a different profile's drag can move one of its bookmarks.
internal sealed class HomeTileDrag(Library profile, IReadOnlyList<Bookmark> tiles)
{
    private readonly string format = "Search.Windows.HomeTile." + Guid.NewGuid().ToString("N");
    internal IDataObject Begin(int index) => new DataObject(format, index);
    internal bool Accepts(IDataObject data) => data.GetDataPresent(format, autoConvert: false);
    internal bool Drop(IDataObject data, int index) => Accepts(data) && data.GetData(format, autoConvert: false) is int from &&
        from >= 0 && from < tiles.Count && index >= 0 && index < tiles.Count && profile.MoveTile(tiles[from], index);
}

internal sealed partial class BrowserWindow
{
    private bool UsesSpaceHome(Tab tab) => !SystemParameters.HighContrast && !PrivateWindow && !tab.Private &&
        tab.Url == Address.Blank && !web.ContainsKey(tab.Id) && browser.Space.Panes.Count == 1 &&
        Prefs.HomeTheme is null && CurrentTheme == HomeTheme.Off;

    internal static HomeField SpaceHomeField(double width, double height, bool high)
    {
        var field = HomeBackground.Field(width, height, null, high);
        return field with { Width = Math.Min(field.Width, Math.Max(280, width * .54)) };
    }

    private static void StyleSpaceHomeField(Button resting, TextBlock label)
    {
        Design.Use(resting, Control.BackgroundProperty, "Ground");
        Design.Use(resting, Control.BorderBrushProperty, "Hairline");
        resting.Padding = new Thickness(22, 0, 16, 0);
        label.FontSize = 16;
    }

    private void PaintSpaceHome()
    {
        Design.Use(chrome, Panel.BackgroundProperty, "Ground");
        var space = browser.Space;
        if (space.Gradient is not { Drawn.Length: >= 2 } && string.IsNullOrWhiteSpace(space.Color))
        {
            var dark = Design.IsDark(Prefs.Look);
            const SpaceStrength strength = SpaceStrength.Vivid;
            var wash = GradientBrush(SpaceGradient.Presets["Lagoon"], strength, dark);
            wash.Opacity = strength.Opacity(dark);
            wash.Freeze();
            var wall = new Border { Background = wash, IsHitTestVisible = false };
            Grid.SetRowSpan(wall, 2);
            Panel.SetZIndex(wall, -10);
            chrome.Children.Insert(0, wall);
        }
        stageCard.Background = Brushes.Transparent;
        stageCard.BorderThickness = new Thickness(0);
    }

    // Measure chips at their intrinsic text width, then centre each line.
    // A standard WrapPanel only centres the block as a whole.
    private sealed class HomeFlowPanel : Panel
    {
        private double[] widths = [];

        protected override Size MeasureOverride(Size availableSize)
        {
            widths = new double[InternalChildren.Count];
            for (var index = 0; index < widths.Length; index++)
            {
                var child = InternalChildren[index];
                child.Measure(new Size(double.PositiveInfinity, HomeTiles.ChipHeight));
                widths[index] = child.DesiredSize.Width;
            }
            var lines = HomeTiles.Rows(widths, availableSize.Width);
            return new Size(lines.Count == 0 ? 0 : lines.Max(line => line.Width), HomeTiles.Height(lines.Count));
        }

        protected override Size ArrangeOverride(Size finalSize)
        {
            var y = 0d;
            foreach (var line in HomeTiles.Rows(widths, finalSize.Width))
            {
                var x = (finalSize.Width - line.Width) / 2;
                for (var index = line.First; index < line.First + line.Count; index++)
                {
                    InternalChildren[index].Arrange(new Rect(x, y, widths[index], HomeTiles.ChipHeight));
                    x += widths[index] + HomeTiles.Gap;
                }
                y += HomeTiles.ChipHeight + HomeTiles.Gap;
            }
            return finalSize;
        }
    }

    internal void CacheHomeIcon(TabPage page)
    {
        if (page.IsPeek || page.Tab.Private || page.Favicon is not { } icon ||
            page.Source is not { Scheme: "http" or "https" } url || TileAddress.Check(url) != null) return;
        app.TileIcons.Keep(page.Profile, url, icon);
        if (Prefs.HomeTiles && app.TileIcons.Persist(page.Profile, url, app.Library(page.Profile), page.Tab.Private))
        {
            app.Dirty();
            app.RefreshHomeWindows(page.Profile);
        }
    }

    private void AddHomeTileMenu(ContextMenu menu, Tab tab)
    {
        if (!HomeTiles.Editable(Prefs, PrivateWindow || tab.Private || Active?.Private == true) ||
            !Library.CanAddTile(tab.Url)) return;
        var item = new MenuItem { Header = "Add to New Tabs" };
        var library = Library;
        item.Click += (_, _) =>
        {
            if (library != Library || !HomeTiles.Editable(Prefs, PrivateWindow || tab.Private || Active?.Private == true) ||
                !browser.Space.Tabs.Contains(tab)) return;
            if (library.SaveTile(tab.OwnTitle, tab.Url) is { } problem)
            {
                Status(TileAddress.Describe(problem));
                return;
            }
            if (web.GetValueOrDefault(tab.Id) is { } page) CacheHomeIcon(page);
            BookmarksChanged();
            Status("Added to new tabs");
        };
        menu.Items.Insert(1, item);
    }

    private bool CanEditSite(SitesPanel sites) => sites.IsLoaded && browser.Space.Panes.Contains(sites.Tab.Id) &&
        HomeTiles.Editable(Prefs, PrivateWindow || sites.Tab.Private || Active?.Private == true);

    private bool EscapeHomeSite()
    {
        var sites = RestingSites().Append(FieldSites).FirstOrDefault(panel => panel?.IsKeyboardFocusWithin == true);
        if (sites == null) return false;
        if (sites.Editing) PopulateHomeSites(sites);
        ReturnToField(sites);
        return true;
    }

    private void ReturnToField(SitesPanel sites, bool suggestions = false)
    {
        if (sites.Field is { } field)
        {
            if (addressOffers is { } offers)
            {
                offers.SelectedIndex = suggestions ? offers.Items.Count - 1 : -1;
                if (offers.SelectedItem != null) offers.ScrollIntoView(offers.SelectedItem);
            }
            field.Focus();
        }
        else if (sites.Parent is Grid { Tag: Button resting }) resting.Focus();
    }

    private void FocusTile(SitesPanel sites, int index) => Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
    {
        if (!sites.IsVisible || sites.Stops.Count == 0) return;
        sites.Stops[Math.Clamp(index, 0, sites.Stops.Count - 1)].Focus();
    });

    private void AddHomeTiles(SitesPanel sites)
    {
        var row = new HomeFlowPanel();
        var editable = HomeTiles.Editable(Prefs, PrivateWindow || sites.Tab.Private || Active?.Private == true);
        var tiles = Library.Tiles();
        var library = Library;
        var drag = new HomeTileDrag(library, tiles);
        for (var i = 0; i < tiles.Count; i++)
        {
            var index = i;
            var tile = tiles[i];
            var url = new Uri(tile.Url);
            var name = HomeTiles.Label(tile);
            var icon = Prefs.SiteIcons ? app.TileIcons.Cached(CurrentProfile, url, library) : null;
            var inline = new StackPanel { Orientation = Orientation.Horizontal };
            if (Prefs.SiteIcons && icon != null)
                inline.Children.Add(new Image { Width = HomeTiles.IconSize, Height = HomeTiles.IconSize, Source = icon });
            else
            {
                var letter = name.FirstOrDefault(char.IsLetterOrDigit);
                var mark = Design.Text(letter == default ? "·" : char.ToUpperInvariant(letter).ToString(), "Muted", 9);
                mark.HorizontalAlignment = HorizontalAlignment.Center;
                mark.FontWeight = FontWeights.SemiBold;
                var badge = new Border { Width = 14, Height = 14, CornerRadius = new CornerRadius(3.5), Child = mark };
                Design.Use(badge, Border.BackgroundProperty, "Wash");
                inline.Children.Add(badge);
            }
            var label = Design.Text(name, "Ink", HomeTiles.FontSize);
            label.Margin = new Thickness(HomeTiles.IconGap, 0, 0, 0);
            label.MaxWidth = HomeTiles.LabelWidth;
            inline.Children.Add(label);
            var frame = new Grid();
            var open = Design.Button(inline, name, () =>
            {
                if (Library != library || !sites.IsLoaded) return;
                if (Active != sites.Tab) FocusPane(sites.Tab);
                CommitAddress(tile.Url);
            }, "Tile");
            open.ToolTip = TileAddress.Shown(url);
            AutomationProperties.SetHelpText(open, TileAddress.Shown(url));
            open.Tag = new CornerRadius(14);
            open.Height = HomeTiles.ChipHeight;
            open.Padding = new Thickness(HomeTiles.Padding, 0, HomeTiles.Padding, 0);
            open.BorderThickness = new Thickness(1);
            Design.Use(open, Control.BorderBrushProperty, "Hairline");
            frame.Children.Add(open);
            sites.Stops.Add(open);
            row.Children.Add(frame);

            void Remove()
            {
                if (Library != library || !CanEditSite(sites) || !library.RemoveTile(tile)) return;
                BookmarksChanged();
                FocusTile(sites, index);
            }
            var actions = new List<(string, Action?)>
            {
                ("Open in New Tab", () => OpenTab(tile.Url, sites.Tab.Private))
            };
            if (editable)
            {
                actions.Add(("Edit…", () => EditHomeTile(sites, tile, index)));
                void Move(int destination)
                {
                    if (library != Library || !CanEditSite(sites) || !library.MoveTile(tile, destination)) return;
                    BookmarksChanged();
                    FocusTile(sites, destination);
                }
                if (index > 0) actions.Add(("Move earlier", () => Move(index - 1)));
                if (index + 1 < tiles.Count) actions.Add(("Move later", () => Move(index + 1)));
                actions.Add(("Remove", Remove));
                var close = Design.Button(Design.Icon("\uE711", "Muted", 7), "Remove " + name, Remove, "Ground");
                close.MinHeight = close.Width = close.Height = 15;
                close.Focusable = false;
                close.Padding = new Thickness(0);
                close.HorizontalAlignment = HorizontalAlignment.Right;
                close.VerticalAlignment = VerticalAlignment.Top;
                close.Margin = new Thickness(0, -4, -3, 0);
                close.Visibility = Visibility.Hidden;
                frame.MouseEnter += (_, _) => close.Visibility = Visibility.Visible;
                frame.MouseLeave += (_, _) => close.Visibility = Visibility.Hidden;
                frame.Children.Add(close);
                Point? start = null;
                open.PreviewMouseLeftButtonDown += (_, e) => start = e.GetPosition(open);
                open.PreviewMouseLeftButtonUp += (_, _) => start = null;
                open.MouseMove += (_, e) =>
                {
                    if (start is not { } origin || e.LeftButton != MouseButtonState.Pressed || !CanEditSite(sites)) return;
                    var delta = e.GetPosition(open) - origin;
                    if (Math.Abs(delta.X) < SystemParameters.MinimumHorizontalDragDistance &&
                        Math.Abs(delta.Y) < SystemParameters.MinimumVerticalDragDistance) return;
                    start = null;
                    open.ReleaseMouseCapture();
                    frame.Opacity = .4;
                    try { DragDrop.DoDragDrop(open, drag.Begin(index), DragDropEffects.Move); }
                    finally { frame.Opacity = 1; }
                };
                frame.AllowDrop = true;
                frame.DragOver += (_, e) =>
                {
                    if (!drag.Accepts(e.Data)) return;
                    e.Effects = DragDropEffects.Move;
                    e.Handled = true;
                };
                frame.Drop += (_, e) =>
                {
                    if (!drag.Accepts(e.Data) || !CanEditSite(sites) || library != Library) return;
                    e.Handled = true;
                    if (!drag.Drop(e.Data, index)) return;
                    BookmarksChanged();
                    FocusTile(sites, index);
                };
            }
            open.ContextMenu = Design.Menu(actions);
            open.PreviewKeyDown += (_, e) => HomeTileKey(e, sites, tile, index);
        }
        if (editable && tiles.Count < HomeTiles.Most)
        {
            var add = Design.Button(Design.Text("+ Add", "Muted", 12), "Add a site", () => EditHomeTile(sites, null, tiles.Count));
            add.MinHeight = add.Height = 24;
            add.VerticalAlignment = VerticalAlignment.Center;
            add.Padding = new Thickness(8, 0, 8, 0);
            add.PreviewKeyDown += (_, e) => HomeTileKey(e, sites, null, tiles.Count);
            sites.Stops.Add(add);
            row.Children.Add(add);
        }
        if (row.Children.Count > 0) sites.Children.Add(row);
    }

    private void HomeTileKey(KeyEventArgs e, SitesPanel sites, Bookmark? tile, int index)
    {
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        var mods = Keyboard.Modifiers;
        var step = key switch { Key.Left or Key.Up => -1, Key.Right or Key.Down => 1, _ => 0 };
        if (mods == Ctrl && step != 0 && tile != null && CanEditSite(sites))
        {
            if (Library.MoveTile(tile, index + step))
            {
                BookmarksChanged();
                FocusTile(sites, index + step);
            }
        }
        else if (mods == Alt && key == Key.Enter && tile != null && CanEditSite(sites)) EditHomeTile(sites, tile, index);
        else if (key == Key.Delete && mods == ModifierKeys.None && tile != null && CanEditSite(sites))
        {
            if (Library.RemoveTile(tile)) { BookmarksChanged(); FocusTile(sites, index); }
        }
        else if (key == Key.Tab && mods is ModifierKeys.None or ModifierKeys.Shift || step != 0 && mods == ModifierKeys.None)
        {
            var next = index + (step == 0 ? mods == Shift ? -1 : 1 : step);
            var firstRow = launching && key == Key.Up &&
                sites.Stops[index].TranslatePoint(new Point(), sites).Y <= sites.Stops[0].TranslatePoint(new Point(), sites).Y + 1;
            if (firstRow) ReturnToField(sites, suggestions: true);
            else if (next >= 0 && next < sites.Stops.Count) sites.Stops[next].Focus();
            else if (key is Key.Tab or Key.Up or Key.Down) ReturnToField(sites, suggestions: next < 0);
        }
        else return;
        e.Handled = true;
    }

    private void EditHomeTile(SitesPanel sites, Bookmark? tile, int index)
    {
        if (!CanEditSite(sites)) return;
        var library = Library;
        var isNew = tile == null;
        var heading = isNew ? "Add a site" : "Edit site";
        var form = new StackPanel { MaxWidth = 380, Margin = new Thickness(12) };
        var name = Design.Entry("Name", tile?.Title ?? "");
        var site = Design.Entry("Address", tile == null ? "" : Address.Editable(new Uri(tile.Url)));
        var error = Design.Text("", "Muted", 11);
        error.TextWrapping = TextWrapping.Wrap;
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        void Cancel() { PopulateHomeSites(sites); FocusTile(sites, index); }
        void Save()
        {
            if (library != Library || !CanEditSite(sites)) return;
            if (library.SaveTile(name.Text, site.Text, tile) is { } problem)
            {
                error.Text = TileAddress.Describe(problem);
                site.Focus();
                return;
            }
            var updated = library.Tiles();
            if (TileAddress.Read(site.Text, out var saved) == null)
            {
                if (tile?.Url != saved.AbsoluteUri) _ = app.FetchHomeIcon(CurrentProfile, saved, sites.Tab.Private);
                index = updated.ToList().FindIndex(item => new Uri(item.Url).AbsoluteUri == saved.AbsoluteUri);
            }
            sites.Editing = false;
            BookmarksChanged();
            FocusTile(sites, index);
        }
        name.PreviewKeyDown += (_, args) =>
        {
            if (args.Key == Key.Enter) { args.Handled = true; site.Focus(); }
        };
        site.PreviewKeyDown += (_, args) =>
        {
            if (args.Key == Key.Enter) { args.Handled = true; Save(); }
        };
        form.Children.Add(Design.Text(heading, "Ink", 12));
        foreach (var (title, input) in new[] { ("Name", name), ("Address", site) })
        {
            var row = new DockPanel { Margin = new Thickness(0, 6, 0, 0) };
            var label = Design.Text(title, "Muted", 12);
            label.Width = 66;
            row.Children.Add(label);
            row.Children.Add(input);
            form.Children.Add(row);
        }
        form.Children.Add(error);
        buttons.Children.Add(Design.Button("Cancel", "Cancel site changes", Cancel));
        buttons.Children.Add(Design.Button(isNew ? "Add" : "Save", isNew ? "Add site" : "Save site", Save, "Wash"));
        form.Children.Add(buttons);
        var card = new Border { CornerRadius = new CornerRadius(12), Child = form };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        sites.Children.Clear();
        sites.Editing = true;
        sites.Children.Add(card);
        name.Focus();
        name.SelectAll();
    }
}
