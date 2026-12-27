using System.Windows.Automation;
using System.Windows.Data;

namespace Search.Windows;

internal sealed partial class App
{
    internal void RefreshHomeWindows(string profile)
    {
        foreach (var window in windows.Where(window => !window.IsClosed && window.CurrentProfile == profile))
            window.UpdateHomeSites();
    }
}

internal sealed partial class BrowserWindow
{
    private sealed class SitesPanel(Tab tab, TextBox? field) : StackPanel
    {
        internal Tab Tab { get; } = tab;
        internal TextBox? Field { get; } = field;
        internal List<Button> Stops { get; } = [];
        internal bool Editing { get; set; }
    }

    private FrameworkElement MakeHome(Tab tab)
    {
        var home = new Grid { ClipToBounds = true };
        var wall = HomeWall();
        if (HomeCoversChrome(wall != null)) home.Background = Brushes.Transparent;
        else
        {
            Design.Use(home, Panel.BackgroundProperty, "Ground");
            if (wall != null) home.Children.Add(new Border { Background = wall, IsHitTestVisible = false });
        }
        var high = Prefs.NewTabFieldHigh && browser.Space.Panes.Count == 1;
        var tuning = wall == null || high ? null : Prefs.HomeTuning;
        var label = Design.Text(tab.Draft.Length > 0 ? tab.Draft : "Enter a web address", "Ink",
            Omnibox.FieldFontSize * (tuning?.Scale ?? 1));
        label.FontFamily = Design.SmallText;
        label.Opacity = tab.Draft.Length > 0 || SystemParameters.HighContrast ? 1 : .3;
        var resting = Design.Button(label, "New tab field", () => { Select(tab, focus: false); FocusAddress(true); }, "Ground");
        resting.Template = Design.SidebarSelection.Value;
        Design.Use(resting, Control.BorderBrushProperty, "FieldEdge");
        if (!SystemParameters.HighContrast)
            resting.Effect = AddressMotion.FieldShadow(tuning?.FieldClarity ?? 0);
        resting.HorizontalAlignment = HorizontalAlignment.Center;
        resting.HorizontalContentAlignment = HorizontalAlignment.Left;
        resting.VerticalAlignment = VerticalAlignment.Top;
        resting.Padding = new Thickness(22 * (tuning?.Scale ?? 1), 0, 22 * (tuning?.Scale ?? 1), 0);
        resting.Tag = new CornerRadius(14 * (tuning?.Scale ?? 1));
        if (tuning != null) resting.Background = HomeFieldBrush(tuning.FieldClarity);
        AddressMotion.HoverField(resting);
        home.Tag = resting;
        var hidden = tab == Active && FloatingAddressVisible;
        if (hidden) resting.Visibility = Visibility.Hidden;
        if (wall == null && !SystemParameters.HighContrast)
        {
            var glow = AddressMotion.FieldGlow(Prefs);
            glow.HorizontalAlignment = resting.HorizontalAlignment;
            glow.VerticalAlignment = resting.VerticalAlignment;
            foreach (var property in new[] { WidthProperty, HeightProperty, MarginProperty, VisibilityProperty })
                glow.SetBinding(property, new Binding(property.Name) { Source = resting });
            home.Children.Add(glow);
        }
        home.Children.Add(resting);

        var sites = new SitesPanel(tab, null)
        {
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top,
            ClipToBounds = true
        };
        home.Children.Add(sites);
        PopulateHomeSites(sites);
        if (hidden) sites.Visibility = Visibility.Collapsed;
        home.SizeChanged += (_, _) =>
        {
            var field = HomeBackground.Field(home.ActualWidth, home.ActualHeight, tuning, high);
            resting.Width = sites.Width = field.Width;
            resting.Height = field.Height;
            resting.Margin = new Thickness(0, field.Top, 0, 0);
            // WPF snaps the top and the height independently. Anchor the chips
            // to the same edge even when a themed field is 62.5 DIPs tall.
            var scale = VisualTreeHelper.GetDpi(home).DpiScaleY;
            var bottom = home.UseLayoutRounding
                ? (Math.Round(field.Top * scale) + Math.Round(field.Height * scale)) / scale
                : field.Bottom;
            var y = bottom + (Prefs.HomeTiles ? 14 : 10);
            sites.Margin = new Thickness(0, y, 0, 0);
            sites.MaxHeight = Math.Max(0, home.ActualHeight - y - 16);
        };
        home.LayoutUpdated += (_, _) =>
        {
            if (!home.IsDescendantOf(root) || !double.IsFinite(resting.Width)) return;
            var x = Prefs.FieldOnWindow && browser.Space.Panes.Count == 1
                ? Omnibox.WindowCentreOffset(root.ActualWidth, home.TranslatePoint(new Point(), root).X,
                    home.ActualWidth, resting.Width)
                : 0;
            if (resting.Margin.Left == x) return;
            resting.Margin = new Thickness(x, resting.Margin.Top, -x, 0);
            sites.Margin = new Thickness(x, sites.Margin.Top, -x, 0);
        };
        return home;
    }

    private void InstallHomeSites(StackPanel stack, TextBox box)
    {
        if (switchMode || !addressFloating || Active is not { } tab ||
            tab.Url != Address.Blank && !(launching && Prefs.HomeTiles)) return;
        var sites = new SitesPanel(tab, box) { Margin = new Thickness(0, 12, 0, 0) };
        AutomationProperties.SetName(sites, "Sites");
        stack.Children.Add(sites);
        PopulateHomeSites(sites);
        box.TextChanged += (_, _) =>
        {
            if (previewingOffer) return;
            if (box.Text.Length != 0) sites.Visibility = Visibility.Collapsed;
            else PopulateHomeSites(sites);
        };
    }

    private SitesPanel? FieldSites => addressStack?.Children.OfType<SitesPanel>().FirstOrDefault();

    private IEnumerable<SitesPanel> RestingSites() => paneBorders.Select(pane => pane.Child).OfType<Grid>()
        .SelectMany(grid => grid.Children.OfType<SitesPanel>());

    private void ShowRestingSites(Tab tab, bool show)
    {
        foreach (var sites in RestingSites().Where(panel => panel.Tab == tab))
        {
            if (show) PopulateHomeSites(sites);
            else sites.Visibility = Visibility.Collapsed;
        }
    }

    private void RefreshHomeSites()
    {
        Library.PruneTileIcons();
        app.RefreshHomeWindows(CurrentProfile);
    }

    internal void UpdateHomeSites()
    {
        foreach (var sites in RestingSites().Append(FieldSites))
        {
            if (sites == null || sites.Editing) continue;
            PopulateHomeSites(sites);
            if (sites.Field == null && sites.Tab == Active && FloatingAddressVisible)
                sites.Visibility = Visibility.Collapsed;
        }
    }

    private bool FocusHomeSite(Key key, ModifierKeys modifiers)
    {
        if (modifiers != ModifierKeys.None && !(key == Key.Tab && modifiers == Shift) ||
            addressOffers is not { } offers || addressDraft.Length != 0 ||
            FieldSites is not { IsVisible: true, Editing: false, Stops.Count: > 0 } sites) return false;
        var noPick = offers.SelectedIndex < 0 || launching && offers.SelectedIndex == 0;
        var index = key switch
        {
            Key.Tab => modifiers == Shift ? sites.Stops.Count - 1 : 0,
            Key.Down when offers.SelectedIndex == offers.Items.Count - 1 => 0,
            Key.Up or Key.Left when noPick => sites.Stops.Count - 1,
            Key.Right when noPick => 0,
            _ => -1
        };
        if (index < 0) return false;
        offers.SelectedIndex = -1;
        SetCompletion(null);
        ShowOfferPreview(null);
        sites.Stops[index].Focus();
        return true;
    }

    private void PopulateHomeSites(SitesPanel sites)
    {
        sites.Children.Clear();
        sites.Stops.Clear();
        sites.Editing = false;
        var tab = sites.Tab;
        var blank = tab.Url == Address.Blank;
        var typed = sites.Field == address && sites.Field != null ? addressDraft : sites.Field?.Text ?? tab.Draft;
        if (Prefs.HomeTiles && HomeTiles.Showing(true, blank, launching && sites.Field != null, false, typed))
            AddHomeTiles(sites);
        else if (!Prefs.HomeTiles && Prefs.HomeBookmarks && HomeGrid.ShowsSites(blank, typed))
            AddHomeGrid(sites);

        if (tab.Private && blank && typed.Length == 0)
        {
            var notice = Design.Text("Private tab", "Muted", 14);
            notice.HorizontalAlignment = HorizontalAlignment.Center;
            notice.Margin = new Thickness(0, 8, 0, 0);
            sites.Children.Add(notice);
        }
        sites.Visibility = sites.Children.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
    }

    private void AddHomeGrid(SitesPanel sites)
    {
        var pages = HomeGrid.Sites(Library);
        if (pages.Count == 0) return;
        var grid = new Grid { Height = HomeGrid.Height(pages.Count) };
        var overTheme = HomeWall() != null;
        for (var index = 0; index < HomeGrid.Columns; index++) grid.ColumnDefinitions.Add(new ColumnDefinition());
        for (var index = 0; index < pages.Count; index++)
        {
            var item = pages[index];
            var col = index % HomeGrid.Columns;
            if (col == 0)
                grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(HomeGrid.RowHeight + (index == 0 ? 0 : HomeGrid.Gap)) });
            var button = Design.Button(Design.Text(item.Label, "Muted", 12), item.Label, () =>
            {
                if (sites.Tab != Active) Select(sites.Tab, focus: false);
                PickBookmark(item);
            });
            button.Padding = new Thickness(10, 0, 10, 0);
            button.Tag = new CornerRadius(14);
            button.Height = HomeGrid.RowHeight;
            button.Margin = new Thickness(col * 2, index < HomeGrid.Columns ? 0 : HomeGrid.Gap, (3 - col) * 2, 0);
            button.BorderThickness = new Thickness(1);
            Design.Use(button, Control.BorderBrushProperty, "Hairline");
            if (overTheme) button.Background = HomeFieldBrush(.15);
            Grid.SetRow(button, index / HomeGrid.Columns);
            Grid.SetColumn(button, col);
            grid.Children.Add(button);
        }
        sites.Children.Add(grid);
    }
}
