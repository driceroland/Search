using System.Globalization;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Data;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class App
{
    internal Favicons TileIcons { get; } = new();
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

    private int? Origin(IDataObject data) => data.GetDataPresent(format, autoConvert: false) &&
        data.GetData(format, autoConvert: false) is int from && from >= 0 && from < tiles.Count ? from : null;

    internal bool Accepts(IDataObject data) => Origin(data) != null;

    internal IReadOnlyList<int>? Preview(IDataObject data, int index)
    {
        if (Origin(data) is not { } from || index < 0 || index >= tiles.Count) return null;
        var order = Enumerable.Range(0, tiles.Count).ToList();
        order.RemoveAt(from);
        order.Insert(index, from);
        return order;
    }

    internal bool Drop(IDataObject data, int index) => Origin(data) is { } from && index >= 0 && index < tiles.Count &&
        profile.Tiles().SequenceEqual(tiles, ReferenceEqualityComparer.Instance) && profile.MoveTile(tiles[from], index);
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
        private Rect[] slots = [];
        private Rect[]? dragSlots;
        private IReadOnlyList<int>? preview;
        private int target = -1;

        private int ChildAt(int index) => preview != null && index < preview.Count ? preview[index] : index;

        internal void BeginDrag() => dragSlots = slots.ToArray();

        internal int PreviewDrag(HomeTileDrag drag, IDataObject data, Point point)
        {
            if (dragSlots == null) return -1;
            var index = Array.FindIndex(dragSlots, slot => slot.Contains(point));
            if (index == target) return preview == null ? -1 : target;
            target = index;
            preview = drag.Preview(data, target);
            InvalidateMeasure();
            return preview == null ? -1 : target;
        }

        internal void EndDrag()
        {
            dragSlots = null;
            preview = null;
            target = -1;
            InvalidateMeasure();
        }

        protected override Size MeasureOverride(Size availableSize)
        {
            widths = new double[InternalChildren.Count];
            for (var index = 0; index < widths.Length; index++)
            {
                var child = InternalChildren[index];
                child.Measure(new Size(double.PositiveInfinity, HomeTiles.ChipHeight));
                widths[index] = child.DesiredSize.Width;
            }
            var lines = HomeTiles.Rows(OrderedWidths(), availableSize.Width);
            var height = HomeTiles.Height(lines.Count);
            if (dragSlots is { Length: > 0 }) height = Math.Max(height, dragSlots.Max(slot => slot.Bottom));
            return new Size(lines.Count == 0 ? 0 : lines.Max(line => line.Width), height);
        }

        private double[] OrderedWidths() => preview == null ? widths : Enumerable.Range(0, widths.Length)
            .Select(index => widths[ChildAt(index)]).ToArray();

        protected override Size ArrangeOverride(Size finalSize)
        {
            var y = 0d;
            slots = new Rect[InternalChildren.Count];
            foreach (var line in HomeTiles.Rows(OrderedWidths(), finalSize.Width))
            {
                var x = (finalSize.Width - line.Width) / 2;
                for (var index = line.First; index < line.First + line.Count; index++)
                {
                    var child = ChildAt(index);
                    slots[index] = new Rect(x, y, widths[child], HomeTiles.ChipHeight);
                    InternalChildren[child].Arrange(slots[index]);
                    x += widths[child] + HomeTiles.Gap;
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

    private (SitesPanel Sites, Action Cancel)? homeSiteEditor;

    private bool EscapeHomeSite()
    {
        var sites = RestingSites().Append(FieldSites).FirstOrDefault(panel => panel?.IsKeyboardFocusWithin == true);
        if (sites == null) return false;
        if (homeSiteEditor is { } editor && editor.Sites == sites) editor.Cancel();
        else ReturnToField(sites);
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
        else if (sites.Parent is Grid { Tag: Button })
        {
            if (Active != sites.Tab) FocusPane(sites.Tab);
            FocusAddress(true);
            if (suggestions && addressOffers is { Items.Count: > 0 } recent)
            {
                recent.SelectedIndex = recent.Items.Count - 1;
                recent.ScrollIntoView(recent.SelectedItem);
            }
        }
    }

    private void FocusTile(SitesPanel sites, int index) => Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
    {
        if (!sites.IsVisible || sites.Stops.Count == 0) return;
        sites.Stops[Math.Clamp(index, 0, sites.Stops.Count - 1)].Focus();
    });

    private static readonly Lazy<ControlTemplate> SiteCapsule = new(() =>
    {
        var layers = new FrameworkElementFactory(typeof(Grid));
        var backing = new FrameworkElementFactory(typeof(Border));
        backing.SetBinding(Border.BackgroundProperty, new Binding(nameof(Control.Background)) { RelativeSource = RelativeSource.TemplatedParent });
        backing.SetValue(Border.CornerRadiusProperty, new CornerRadius(HomeTiles.ChipHeight / 2));
        layers.AppendChild(backing);
        var content = new FrameworkElementFactory(typeof(ContentPresenter));
        content.SetValue(UIElement.IsHitTestVisibleProperty, false);
        layers.AppendChild(content);
        var outline = new FrameworkElementFactory(typeof(Border));
        outline.SetValue(UIElement.IsHitTestVisibleProperty, false);
        outline.SetBinding(Border.BorderBrushProperty, new Binding(nameof(Control.BorderBrush)) { RelativeSource = RelativeSource.TemplatedParent });
        outline.SetValue(Border.BorderThicknessProperty, new Thickness(1));
        outline.SetValue(Border.CornerRadiusProperty, new CornerRadius(HomeTiles.ChipHeight / 2));
        layers.AppendChild(outline);
        return new ControlTemplate(typeof(Button)) { VisualTree = layers };
    });

    private Button MakeSiteChip(SitesPanel sites, string name, ImageSource? icon, Action click, Grid? frame = null)
    {
        var add = frame == null;
        var ink = (Brush)FindResource("Ink");
        var muted = (Brush)FindResource("Muted");
        var highContrast = SystemParameters.HighContrast;
        var litText = highContrast ? SystemColors.HighlightTextBrush : ink;
        var quietText = add ? muted : highContrast ? ink : HomeSiteBrush("Ink", .78);
        var quietFill = highContrast ? Brushes.Transparent : HomeSiteBrush("Ink", add ? .02 : .035);
        var litFill = highContrast ? SystemColors.HighlightBrush : HomeSiteBrush("Ink", .07);
        var strip = new StackPanel
        {
            Orientation = Orientation.Horizontal, Margin = new Thickness(HomeTiles.Padding, 0, HomeTiles.Padding, 0),
            VerticalAlignment = VerticalAlignment.Center
        };
        var label = Design.Text(name, "Ink", HomeTiles.FontSize);
        label.FontFamily = SystemFonts.MessageFontFamily;
        label.Margin = new Thickness(add ? 4 : HomeTiles.IconGap, 0, 0, 0);
        var measure = new FormattedText(name, CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
            new Typeface(label.FontFamily, label.FontStyle, label.FontWeight, label.FontStretch), label.FontSize,
            ink, VisualTreeHelper.GetDpi(this).PixelsPerDip);
        var intrinsicWidth = Math.Ceiling(measure.WidthIncludingTrailingWhitespace);
        label.Width = add ? intrinsicWidth : Math.Min(intrinsicWidth + 1, HomeTiles.LabelWidth);

        TextBlock? mark = null;
        if (add)
        {
            mark = Design.Icon("\uE710", "Muted", 10);
            mark.Width = 10;
            mark.TextAlignment = TextAlignment.Center;
            strip.Children.Add(mark);
        }
        else if (icon != null)
        {
            const double size = HomeTiles.IconSize;
            strip.Children.Add(new Image
            {
                Source = icon, Stretch = Stretch.Fill, Width = size, Height = size,
                VerticalAlignment = VerticalAlignment.Center,
                Clip = new RectangleGeometry(new Rect(0, 0, size, size), size * .22, size * .22)
            });
        }
        else
        {
            mark = Design.Text(HomeTiles.Letter(name), "Muted", 9);
            mark.HorizontalAlignment = HorizontalAlignment.Center;
            mark.FontWeight = FontWeights.SemiBold;
            strip.Children.Add(new Border
            {
                Width = HomeTiles.IconSize, Height = HomeTiles.IconSize, CornerRadius = new CornerRadius(3.5),
                VerticalAlignment = VerticalAlignment.Center, Child = mark,
                Background = highContrast ? Brushes.Transparent : HomeSiteBrush("Ink", .05)
            });
        }
        strip.Children.Add(label);
        var wash = new Border { CornerRadius = new CornerRadius(HomeTiles.ChipHeight / 2), Child = strip };
        var button = Design.Button(wash, add ? "Add a site" : name, click);
        button.Template = SiteCapsule.Value;
        button.Height = HomeTiles.ChipHeight;
        button.Padding = new Thickness(0);
        button.Cursor = Cursors.Hand;
        (button.Background, button.BorderBrush) = HomeSiteBacking(launching && sites.Field != null);
        FrameworkElement hoverArea = frame is null ? button : frame;
        void Paint()
        {
            var lit = hoverArea.IsMouseOver || button.IsKeyboardFocused;
            wash.Background = lit ? litFill : quietFill;
            label.Foreground = lit ? litText : quietText;
            if (mark != null) mark.Foreground = lit ? litText : muted;
        }
        hoverArea.MouseEnter += (_, _) => Paint();
        hoverArea.MouseLeave += (_, _) => Paint();
        button.IsKeyboardFocusedChanged += (_, _) => Paint();
        Paint();
        return button;
    }

    private void OpenHomeTile(SitesPanel sites, Library library, Uri url, bool behind = false, bool separate = false)
    {
        if (!sites.IsLoaded || Library != library || !browser.Space.Panes.Contains(sites.Tab.Id)) return;
        var isPrivate = PrivateWindow || sites.Tab.Private;
        if (behind && !WebsitePopup && (!isPrivate || PrivateWindow || !Prefs.PrivateTabsInSeparateWindow))
        {
            var tab = browser.Open(url.AbsoluteUri, isPrivate, select: false);
            DrawChrome();
            OpenedInBackground(tab);
            app.Dirty();
        }
        else if (!behind && !separate && !isPrivate && HomeTiles.MatchingPin(url, browser.Space.Tabs.Where(tab => !browser.Hides(tab))) is { } pin)
        {
            launching = false;
            launchDraft = "";
            DismissOverlay();
            Select(pin);
        }
        else if (behind || separate || LittlePreview || !launching && sites.Tab.IsPin)
            OpenTab(url.AbsoluteUri, isPrivate, foreground: !behind);
        else
        {
            if (Active != sites.Tab) FocusPane(sites.Tab);
            CommitAddress(url.AbsoluteUri);
        }
    }

    private void RemoveHomeTile(SitesPanel sites, Library library, Bookmark tile)
    {
        if (Library != library || !CanEditSite(sites)) return;
        var index = library.Tiles().ToList().FindIndex(item => ReferenceEquals(item, tile));
        if (index < 0 || !library.RemoveTile(tile)) return;
        sites.Editing = false;
        BookmarksChanged();
        var remaining = library.Tiles().Count;
        FocusTile(sites, Math.Clamp(index, 0, Math.Max(0, remaining - 1)));
    }

    private void AddHomeTiles(SitesPanel sites)
    {
        var row = new HomeFlowPanel { Background = Brushes.Transparent };
        AutomationProperties.SetName(row, "Sites");
        var editable = HomeTiles.Editable(Prefs, PrivateWindow || sites.Tab.Private || Active?.Private == true);
        var tiles = Library.Tiles();
        var library = Library;
        var drag = new HomeTileDrag(library, tiles);
        var dragging = false;
        if (editable)
        {
            row.AllowDrop = true;
            row.DragOver += (_, e) =>
            {
                if (!drag.Accepts(e.Data)) return;
                e.Effects = row.PreviewDrag(drag, e.Data, e.GetPosition(row)) >= 0 ? DragDropEffects.Move : DragDropEffects.None;
                e.Handled = true;
            };
            row.Drop += (_, e) =>
            {
                if (!drag.Accepts(e.Data) || !CanEditSite(sites) || library != Library) return;
                e.Handled = true;
                var destination = row.PreviewDrag(drag, e.Data, e.GetPosition(row));
                if (!drag.Drop(e.Data, destination)) { e.Effects = DragDropEffects.None; return; }
                e.Effects = DragDropEffects.Move;
                BookmarksChanged();
                FocusTile(sites, destination);
            };
        }
        for (var i = 0; i < tiles.Count; i++)
        {
            var index = i;
            var tile = tiles[i];
            var url = new Uri(tile.Url);
            var name = HomeTiles.Label(tile);
            var icon = Prefs.SiteIcons ? app.TileIcons.Cached(CurrentProfile, url, library) : null;
            var frame = new Grid();
            void Open(bool behind) => OpenHomeTile(sites, library, url, behind);
            var open = MakeSiteChip(sites, name, icon, () => Open(Keyboard.Modifiers.HasFlag(Ctrl)), frame);
            open.ToolTip = TileAddress.Shown(url);
            AutomationProperties.SetHelpText(open, TileAddress.Shown(url));
            frame.Children.Add(open);
            sites.Stops.Add(open);
            row.Children.Add(frame);

            void Remove() => RemoveHomeTile(sites, library, tile);
            var actions = new List<(string, Action?)>
            {
                ("Open in New Tab", () => OpenHomeTile(sites, library, url, separate: true))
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
                var x = Design.Icon("\uE711", "Muted", 7);
                x.FontWeight = FontWeights.Bold;
                var close = Design.Button(x, "Remove " + name, Remove, "Ground");
                close.MinHeight = close.Width = close.Height = 15;
                close.Focusable = false;
                close.IsTabStop = false;
                close.Padding = new Thickness(0);
                close.Tag = new CornerRadius(7.5);
                close.ToolTip = "Remove";
                Design.Use(close, Control.BorderBrushProperty, "Hairline");
                close.HorizontalAlignment = HorizontalAlignment.Right;
                close.VerticalAlignment = VerticalAlignment.Top;
                close.Margin = new Thickness(0, -5, -4, 0);
                close.Visibility = Visibility.Hidden;
                frame.MouseEnter += (_, _) => { if (!dragging) close.Visibility = Visibility.Visible; };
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
                    dragging = true;
                    close.Visibility = Visibility.Hidden;
                    row.BeginDrag();
                    frame.Opacity = .4;
                    try { DragDrop.DoDragDrop(open, drag.Begin(index), DragDropEffects.Move); }
                    finally
                    {
                        frame.Opacity = 1;
                        row.EndDrag();
                        dragging = false;
                        if (frame.IsMouseOver) close.Visibility = Visibility.Visible;
                    }
                };
            }
            open.ContextMenu = Design.Menu(actions);
            open.PreviewKeyDown += (_, e) => HomeTileKey(e, sites, tile, index, Open);
        }
        if (editable && tiles.Count < HomeTiles.Most)
        {
            void Add() => EditHomeTile(sites, null, tiles.Count);
            var add = MakeSiteChip(sites, "Add", null, Add);
            add.PreviewKeyDown += (_, e) => HomeTileKey(e, sites, null, tiles.Count, _ => Add());
            sites.Stops.Add(add);
            row.Children.Add(add);
        }
        if (row.Children.Count > 0) sites.Children.Add(row);
    }

    private void HomeTileKey(KeyEventArgs e, SitesPanel sites, Bookmark? tile, int index, Action<bool> activate)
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
        else if (key is Key.Delete or Key.Back && mods == ModifierKeys.None && tile != null && CanEditSite(sites))
        {
            RemoveHomeTile(sites, Library, tile);
        }
        else if (key == Key.Tab && mods is ModifierKeys.None or ModifierKeys.Shift || step != 0 && mods == ModifierKeys.None)
        {
            var next = index + (step == 0 ? mods == Shift ? -1 : 1 : step);
            var firstRow = sites.Field != null && launching && key == Key.Up &&
                sites.Stops[index].TranslatePoint(new Point(), sites).Y <= sites.Stops[0].TranslatePoint(new Point(), sites).Y + 1;
            if (firstRow) ReturnToField(sites, suggestions: true);
            else if (next >= 0 && next < sites.Stops.Count) sites.Stops[next].Focus();
            else if (key is Key.Tab or Key.Up or Key.Down) ReturnToField(sites, suggestions: next < 0);
        }
        else if (key is Key.Enter or Key.Space && mods is ModifierKeys.None or ModifierKeys.Control)
            activate(mods == Ctrl);
        else return;
        e.Handled = true;
    }

    private void EditHomeTile(SitesPanel sites, Bookmark? tile, int index)
    {
        if (!CanEditSite(sites)) return;
        var library = Library;
        var isNew = tile == null;
        var heading = isNew ? "Add a site" : "Edit site";
        var form = new StackPanel();
        var title = Design.Text(heading, "Ink", 12);
        title.FontWeight = FontWeights.Medium;
        var (name, nameField) = HomeSiteEntry("Name", "Name", tile?.Title ?? "");
        var (site, addressField) = HomeSiteEntry("Address", "example.com", tile == null ? "" : Address.Editable(new Uri(tile.Url)));
        var error = Design.Text("", "Ink", 11);
        error.Foreground = HomeSiteWarning();
        error.TextWrapping = TextWrapping.Wrap;
        error.Visibility = Visibility.Collapsed;
        error.Margin = new Thickness(0, 8, 0, 0);
        AutomationProperties.SetLiveSetting(error, AutomationLiveSetting.Polite);
        var footer = new DockPanel { Margin = new Thickness(0, 8, 0, 0) };
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        void Cancel()
        {
            PopulateHomeSites(sites);
            FocusTile(sites, index);
        }
        void Save()
        {
            if (library != Library || !CanEditSite(sites)) return;
            var before = library.Tiles().ToList();
            var savedIndex = isNew ? before.Count : before.FindIndex(item => ReferenceEquals(item, tile));
            if (library.SaveTile(name.Text, site.Text, tile) is { } problem)
            {
                error.Text = TileAddress.Describe(problem);
                error.Visibility = Visibility.Visible;
                UIElementAutomationPeer.CreatePeerForElement(error)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
                site.Focus();
                return;
            }
            var saved = library.Tiles()[savedIndex];
            if (tile?.Url != saved.Url) _ = app.FetchHomeIcon(CurrentProfile, new Uri(saved.Url), sites.Tab.Private);
            sites.Editing = false;
            BookmarksChanged();
            FocusTile(sites, savedIndex);
        }
        name.PreviewKeyDown += (_, args) =>
        {
            if (args.Key == Key.Enter) { args.Handled = true; site.Focus(); }
        };
        site.PreviewKeyDown += (_, args) =>
        {
            if (args.Key == Key.Enter) { args.Handled = true; Save(); }
        };
        form.Children.Add(title);
        form.Children.Add(nameField);
        form.Children.Add(addressField);
        form.Children.Add(error);
        if (tile != null)
        {
            var remove = Design.Button(Design.Text("Remove", "Muted", 12), "Remove site", () => RemoveHomeTile(sites, library, tile));
            remove.MinHeight = 24;
            remove.Padding = new Thickness(0);
            DockPanel.SetDock(remove, Dock.Left);
            footer.Children.Add(remove);
        }
        var cancel = Design.Button("Cancel", "Cancel site changes", Cancel);
        var apply = Design.Button(isNew ? "Add" : "Save", isNew ? "Add site" : "Save site", Save, "Wash");
        cancel.FontSize = apply.FontSize = 12;
        cancel.MinHeight = apply.MinHeight = 24;
        apply.Margin = new Thickness(8, 0, 0, 0);
        apply.IsEnabled = !string.IsNullOrWhiteSpace(site.Text);
        site.TextChanged += (_, _) => apply.IsEnabled = !string.IsNullOrWhiteSpace(site.Text);
        buttons.Children.Add(cancel);
        buttons.Children.Add(apply);
        footer.Children.Add(buttons);
        form.Children.Add(footer);
        var card = new Border
        {
            MaxWidth = 380, CornerRadius = new CornerRadius(14), BorderThickness = new Thickness(1),
            Padding = new Thickness(13), Child = form
        };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        AutomationProperties.SetName(card, heading);
        KeyboardNavigation.SetTabNavigation(card, KeyboardNavigationMode.Cycle);
        sites.Children.Clear();
        sites.Stops.Clear();
        sites.Editing = true;
        homeSiteEditor = (sites, Cancel);
        card.Unloaded += (_, _) => { if (homeSiteEditor?.Cancel == Cancel) homeSiteEditor = null; };
        sites.Children.Add(card);
        Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (!card.IsVisible) return;
            name.Focus();
            name.SelectAll();
        });
    }

    private (TextBox Input, Border Field) HomeSiteEntry(string title, string prompt, string value)
    {
        var input = Design.Entry(title, value);
        input.Background = Brushes.Transparent;
        input.BorderThickness = new Thickness(0);
        input.MinHeight = 0;
        input.FontSize = 12;
        input.Padding = new Thickness(8, 0, 8, 0);
        var hint = Design.Text(prompt, "Muted", 12);
        hint.IsHitTestVisible = false;
        hint.Margin = new Thickness(8, 0, 8, 0);
        void ShowHint() => hint.Visibility = input.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        input.TextChanged += (_, _) => ShowHint();
        ShowHint();
        var layers = new Grid();
        layers.Children.Add(input);
        layers.Children.Add(hint);
        var field = new Border
        {
            Height = 26, Margin = new Thickness(0, 8, 0, 0), CornerRadius = new CornerRadius(7),
            BorderThickness = new Thickness(1), Child = layers,
            Background = SystemParameters.HighContrast ? SystemColors.WindowBrush : HomeSiteBrush("Ink", .04)
        };
        void PaintBorder() => Design.Use(field, Border.BorderBrushProperty, input.IsKeyboardFocused ? "Faint" : "Hairline");
        input.IsKeyboardFocusedChanged += (_, _) => PaintBorder();
        PaintBorder();
        return (input, field);
    }
}
