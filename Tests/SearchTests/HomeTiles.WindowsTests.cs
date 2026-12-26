using System.Net;
using System.Net.Http;
using System.Windows.Automation;
using System.Windows.Media.Imaging;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private sealed class HomeIconReply(List<Uri> requests, byte[] png) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            requests.Add(request.RequestUri!);
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(png) });
        }
    }

    private static async Task ExerciseHomeTiles(App app, string origin, CancellationToken token)
    {
        var prefs = app.Prefs;
        var before = (prefs.HomeBookmarks, prefs.HomeTiles, prefs.HomeTheme, prefs.HomeTuning, prefs.HomeThemeBehindSidebar,
            prefs.FloatingNewTab, prefs.NewTabsPrivate, prefs.PrivateTabsInSeparateWindow, prefs.ShowBookmarksBar,
            prefs.NewTabFieldHigh, prefs.SearchSuggestions, prefs.HomeImage, prefs.HomeColor,
            prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover);
        prefs.HomeImage = prefs.HomeColor = "";
        prefs.Layout = TabLayout.Sidebar;
        prefs.Sidebar = SidebarState.Full;
        prefs.HideSidebarUntilHover = false;
        prefs.HomeBookmarks = prefs.HomeThemeBehindSidebar = true;
        prefs.HomeTiles = prefs.NewTabsPrivate = prefs.PrivateTabsInSeparateWindow = prefs.NewTabFieldHigh = false;
        prefs.ShowBookmarksBar = prefs.SearchSuggestions = false;
        prefs.HomeTheme = HomeTheme.Gradient;
        prefs.HomeTuning = new HomeTuning { FieldPosition = FieldPosition.Upper, FieldSize = FieldSize.Large, FieldClarity = .45 };
        var first = new Tab();
        var profile = "Profile-" + Guid.NewGuid().ToString("N");
        var library = app.Library(profile);
        library.SaveTile("Saved site", origin + "/first-home-site");
        var space = new Workspace { Profile = profile, ActiveId = first.Id, Tabs = [first] };
        var window = app.OpenWindow(new WindowSession { SpaceId = space.Id, Spaces = [space], Width = 1040, Height = 730 });
        Button? Find(string title) => VisualChildren(window).OfType<Button>()
            .FirstOrDefault(button => button.IsVisible && AutomationProperties.GetName(button) == title);
        void Click(string title)
        {
            var button = Find(title) ?? throw new InvalidOperationException("Missing Home button " + title);
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        }
        TextBox Input(string title) => VisualChildren(window).OfType<TextBox>()
            .Single(box => box.IsVisible && AutomationProperties.GetName(box) == title);
        bool TintedBar() => VisualChildren(window).OfType<DockPanel>().Any(panel =>
            panel.IsVisible && panel.Background?.Opacity == HomeBackground.ChromeTint);
        MenuItem? AddFromTab() => VisualChildren(window).OfType<Button>().Where(button => button.IsVisible)
            .SelectMany(button => button.ContextMenu?.Items.OfType<MenuItem>() ?? [])
            .FirstOrDefault(item => Equals(item.Header, "Add to New Tabs"));
        async Task Layout()
        {
            await Idle(window, token);
            window.UpdateLayout();
        }
        try
        {
            await Layout();
            Check(Find("Saved site")?.Height == 50 && Find("Add a site") == null,
                "Plain Home draws saved names in the four-column grid.");
            if (!SystemParameters.HighContrast)
            {
                Check(Find("New tab field")?.Height == 62.5 && window.HomeWall() is LinearGradientBrush,
                    "The larger themed field is scaled on a gradient.");
                Check(TintedBar(), "The Home wall lies behind the tinted sidebar.");
                prefs.HomeThemeBehindSidebar = false;
                window.RefreshPreferences();
                await Layout();
                Check(!TintedBar(), "Turning off Show behind the tabs restores opaque bars.");
                prefs.HomeThemeBehindSidebar = true;
                prefs.Layout = TabLayout.AcrossTop;
                window.RefreshPreferences();
                await Layout();
                var band = VisualChildren(window).OfType<Grid>().Single(panel =>
                    AutomationProperties.GetAutomationId(panel) == "TopTabBand");
                Check(band.IsVisible && band.Background?.Opacity == HomeBackground.ChromeTint &&
                    Math.Abs(band.ActualWidth - window.ActualWidth) <= 2,
                    "The Home background reaches both edges of the horizontal tab strip.");
                prefs.HomeThemeBehindSidebar = false;
                window.RefreshPreferences();
                await Layout();
                Check(VisualChildren(window).OfType<Grid>().Single(panel =>
                    AutomationProperties.GetAutomationId(panel) == "TopTabBand").Background?.Opacity != HomeBackground.ChromeTint,
                    "The strip loses its tint when Show behind the tabs is off.");
                prefs.HomeThemeBehindSidebar = true;
                prefs.Layout = TabLayout.Sidebar;
                var other = new Tab();
                space.Tabs.Add(other);
                space.Splits.Add([first.Id, other.Id]);
                window.RefreshPreferences();
                await Layout();
                Check(!TintedBar(), "Each blank pane paints its own background while split.");
                space.Splits.Clear();
                space.Tabs.Remove(other);
            }
            prefs.HomeTiles = true;
            window.RefreshPreferences();
            await Layout();
            var chip = Find("Saved site")!;
            var addChip = Find("Add a site")!;
            var restingField = Find("New tab field")!;
            double Y(FrameworkElement element) => element.TranslatePoint(new Point(), window).Y;
            var chipLabel = VisualChildren(chip).OfType<TextBlock>().Single(label => label.Text == "Saved site");
            Check(chip.Height == 28 && addChip.Height == chip.Height && chipLabel.FontSize == 12 &&
                chipLabel.Width <= 140 && chipLabel.TextTrimming == TextTrimming.CharacterEllipsis &&
                Math.Abs(Y(chip) - Y(restingField) - restingField.ActualHeight - 14) < 1,
                "Site and Add capsules share their height, with 12-DIP labels and a row 14 DIPs below the field.");
            if (!SystemParameters.HighContrast)
                Check(chip.Background.Opacity == .82 && ((Border)chip.Content).Background.Opacity is .035 or .07,
                    "The Home wall shows through the chip backing and its separate ink wash.");
            Click("Add a site");
            await Layout();
            Check(!Find("Add site")!.IsEnabled && Input("Name").IsKeyboardFocused && Input("Address").Text == "",
                "The editor opens in Name, with Add disabled until an address is entered.");
            Check(window.RunShortcut(Key.Escape, ModifierKeys.None), "Escape closes the tile editor.");
            await Layout();
            Check(Find("Add a site")?.IsKeyboardFocused == true && Find("Add site") == null,
                "Cancelling restores keyboard focus to the Add chip.");
            Click("Add a site");
            await Layout();
            Input("Name").Text = "Second tile";
            Input("Address").Text = "not a website";
            Click("Add site");
            Check(library.Tiles().Count == 1 && Input("Address").IsKeyboardFocused &&
                VisualChildren(window).OfType<TextBlock>().Any(label => label.Text == TileAddress.Describe(TileProblem.NotAddress)),
                "Invalid input keeps the editor open, explains the failure and refocuses Address.");
            Input("Address").Text = origin + "/second-home-site";
            Click("Add site");
            await Layout();
            Check(library.Tiles().Count == 2 && Find("Second tile") != null, "Add saves a site in the Home folder.");
            var edit = Find("Second tile")!.ContextMenu!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Edit…"));
            edit.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Layout();
            Check(Find("Remove site") != null, "The edit card offers Remove alongside Cancel and Save.");
            Input("Name").Text = "Renamed tile";
            Click("Save site");
            await Layout();
            Check(library.Tiles()[1].Title == "Renamed tile" && Find("Renamed tile") != null,
                "Editing a tile updates its bookmark and the page.");
            var move = Find("Renamed tile")!.ContextMenu!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Move earlier"));
            move.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Layout();
            Check(library.Tiles()[0].Title == "Renamed tile" &&
                Find("Renamed tile")!.TranslatePoint(new Point(), window).X < Find("Saved site")!.TranslatePoint(new Point(), window).X,
                "Moving a tile updates folder order and the actual chip row.");
            var drag = new HomeTileDrag(library, library.Tiles());
            var data = drag.Begin(0);
            Check(!new HomeTileDrag(library, library.Tiles()).Accepts(data) && !drag.Drop(new DataObject("plain text"), 1),
                "A drop stays inside its originating tile row.");
            Check(drag.Preview(data, 1)?.SequenceEqual([1, 0]) == true && library.Tiles()[0].Title == "Renamed tile",
                "Dragging previews the incoming order before changing the bookmarks.");
            Check(drag.Drop(data, 1) && library.Tiles()[1].Title == "Renamed tile",
                "The WPF drag payload moves the correct bookmark to the drop index.");
            Check(!drag.Drop(data, 0), "A drag snapshot cannot change a row after the library order changes.");
            window.RefreshPreferences();
            await Layout();

            window.FocusAddress(true);
            await Layout();
            var field = AddressEditor(window);
            Check(Find("Saved site") != null, "The empty address field shows Home sites.");
            Check(window.AddressKey(Key.Down) && window.AddressKey(Key.Up) &&
                window.AddressKey(Key.Tab, ModifierKeys.Shift) && window.AddressKey(Key.Right) &&
                !window.AddressKey(Key.Left, ModifierKeys.Control), "Only unmodified arrows and Tab enter the tiles.");
            field.Text = "search";
            await Layout();
            Check(Find("Saved site") == null && Find("Add a site") == null, "Typing hides the tiles.");
            field.Clear();
            await Layout();
            Click("Saved site");
            await WaitFor(window.GetPage(first), "/first-home-site", token);
            Check(window.Active == first, "A tile uses the blank tab.");
            Check(!TintedBar() && AddFromTab() == null, "An open site has opaque bars and no duplicate Add command.");

            prefs.FloatingNewTab = true;
            window.LaunchNewTab();
            await Layout();
            Check(window.Launching && Find("Renamed tile") != null, "Floating Ctrl+T shows the same sites.");
            Click("Renamed tile");
            await WaitFor(window.GetPage(window.Active!), "/second-home-site", token);
            Check(window.Active != first && !window.Launching, "A floating tile opens a new tab.");
            var page = window.OpenTab(origin + "/add-from-tab");
            await WaitFor(window.GetPage(page), "/add-from-tab", token);
            await Layout();
            var add = AddFromTab() ?? throw new InvalidOperationException("New pages offer Add to New Tabs.");
            add.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Layout();
            Check(library.Tiles()[2].Url == origin + "/add-from-tab" && AddFromTab() == null,
                "The tab command adds the page and disappears until its bookmark is removed.");
            window.OpenTab(isPrivate: true);
            await Layout();
            var readOnly = Find("Saved site")?.ContextMenu;
            Check(readOnly != null && readOnly.Items.Count == 1 && Find("Add a site") == null,
                "Private tabs can open a tile without editing the shared folder.");
            window.OpenTab();
            await Layout();
            var remove = Find("Renamed tile")!.ContextMenu!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Remove"));
            remove.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Layout();
            Check(library.Tiles().Count == 2 && Find("Renamed tile") == null, "Remove deletes the Home bookmark.");

            window.OpenSettings();
            await Layout();
            var settings = VisualChildren(window).OfType<WpfSettings>().Single();
            settings.SwitchTo("Themes");
            await Layout();
            Check(!TintedBar(), "An internal tab keeps its ordinary background.");
            bool Offers(string label) => Find(label) != null || VisualChildren(settings).OfType<RadioButton>()
                .Any(item => item.IsVisible && AutomationProperties.GetAutomationId(item).StartsWith(label + "/", StringComparison.Ordinal));
            Check(Offers("Home background") && Find("Mint") != null && Offers("Field size"),
                "Themes offers background, gradient and field options as segments or compact menus.");
            Click("Mint");
            await Layout();
            Check(prefs.HomeTuning.GradientA == "#DDF0DC" && prefs.HomeTuning.Angle == 140,
                "A gradient preset applies both colours and its angle.");
            var intensity = VisualChildren(settings).OfType<Slider>().Single(slider =>
                AutomationProperties.GetName(slider) == "Intensity");
            intensity.Value = 63;
            await Layout();
            Check(prefs.HomeTuning.Intensity == .63, "The background intensity slider persists the selected strength.");
            var original = Path.Combine(app.DataPath, "home-source-" + Guid.NewGuid().ToString("N") + ".png");
            var image = BitmapSource.Create(1, 1, 96, 96, PixelFormats.Bgra32, null, new byte[] { 70, 90, 110, 255 }, 4);
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(image));
            using (var file = File.Create(original)) encoder.Save(file);
            var requests = new List<Uri>();
            var png = File.ReadAllBytes(original);
            var icons = new Favicons(() => new HomeIconReply(requests, png));
            var site = new Uri(origin + "/first-home-site?local=1");
            Check(icons.Cached(profile, site) == null && requests.Count == 0,
                "Reading cached icons on a blank tab performs no request.");
            Check(await icons.FetchOnce(profile, site, token) && icons.Cached(profile, site) is BitmapImage &&
                icons.Cached("Other profile", site) == null, "Typed-site icons stay in the original profile.");
            Check(!await icons.FetchOnce(profile, new Uri(origin + "/another"), token) &&
                requests.Count == 1 && requests[0].AbsoluteUri == origin + "/favicon.ico",
                "The same site gets one request without page paths or search terms.");
            var saved = new Library();
            saved.SaveTile("Saved site", site.AbsoluteUri);
            Check(!icons.Persist(profile, site, saved, true) && saved.HomeTileIcons == null,
                "A private tab never writes a cached icon.");
            Check(icons.Persist(profile, site, saved, false), "The saved site keeps a bounded thumbnail.");
            var restarted = System.Text.Json.JsonSerializer.Deserialize<Library>(System.Text.Json.JsonSerializer.Serialize(saved))!;
            var cold = new Favicons(() => new HomeIconReply(requests, png));
            Check(cold.Cached(profile, site, restarted) is BitmapSource { PixelWidth: 32, PixelHeight: 32 } && requests.Count == 1,
                "A restart restores the profile’s cached tile image without another request.");
            prefs.HomeImage = original;
            settings.KeepHomePicture(original);
            await Layout();
            var copy = prefs.HomeImage;
            Check(copy != original && File.Exists(original) && File.ReadAllBytes(copy).SequenceEqual(File.ReadAllBytes(original)) &&
                window.CurrentTheme == HomeTheme.Image, "A new picture is kept separately from a legacy user's original.");
            settings.KeepHomePicture(original + ".missing");
            Check(prefs.HomeImage == copy, "A failed picture choice keeps the existing one.");
            Click("Remove image");
            await Layout();
            Check(!File.Exists(copy) && File.Exists(original) && window.CurrentTheme == HomeTheme.Off,
                "Removing a background deletes only Search's copy.");
            var query = Input("Find a setting");
            foreach (var term in new[] { "behind", "sidebar", "translucent" })
            {
                query.Text = term;
                await WaitForSettingsSearch(window, settings, query.Text, token);
                await Layout();
                Check(VisualChildren(settings).OfType<CheckBox>().Any(box => AutomationProperties.GetName(box) == "Show behind the tabs"),
                    "Find the background switch by " + term);
            }
        }
        finally
        {
            window.Close();
            (prefs.HomeBookmarks, prefs.HomeTiles, prefs.HomeTheme, prefs.HomeTuning, prefs.HomeThemeBehindSidebar,
                prefs.FloatingNewTab, prefs.NewTabsPrivate, prefs.PrivateTabsInSeparateWindow, prefs.ShowBookmarksBar,
                prefs.NewTabFieldHigh, prefs.SearchSuggestions, prefs.HomeImage, prefs.HomeColor,
                prefs.Layout, prefs.Sidebar, prefs.HideSidebarUntilHover) = before;
        }
    }
}
