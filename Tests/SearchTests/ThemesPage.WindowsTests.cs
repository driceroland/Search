using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace Search.Windows;

internal static partial class SmokeTest
{
    internal static async Task ExerciseThemesPage(App app, CancellationToken token)
    {
        Check(app.IsTest, "Themes controls use a disposable profile.");
        var prefs = app.Prefs;
        var before = (prefs.Look, prefs.Layout, prefs.SidebarOnRight, prefs.HomeTheme, prefs.HomeTuning,
            prefs.HomeImage, prefs.HomeColor, prefs.HomeThemeBehindSidebar, prefs.Glass, prefs.Sidebar,
            prefs.HideSidebarUntilHover);
        prefs.Glass = prefs.HideSidebarUntilHover = false;
        prefs.Sidebar = SidebarState.Full;
        prefs.Look = Look.Light;
        prefs.Layout = TabLayout.AcrossTop;
        prefs.HomeTheme = HomeTheme.Off;
        prefs.HomeTuning = new HomeTuning();
        prefs.HomeImage = prefs.HomeColor = "";
        prefs.HomeThemeBehindSidebar = false;
        var window = app.OpenWindow(new WindowSession { Width = 1080, Height = 750 }, show: false);
        window.ShowActivated = false;
        window.ShowInTaskbar = false;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = window.Top = -30000;
        window.Show();
        var original = Path.Combine(app.DataPath, "themes-source-" + Guid.NewGuid().ToString("N") + ".png");
        var replacement = Path.Combine(app.DataPath, "themes-source-" + Guid.NewGuid().ToString("N") + ".png");
        var copies = new List<string>();

        try
        {
            if (!SystemParameters.HighContrast)
            {
                prefs.HomeTheme = HomeTheme.Solid;
                prefs.HomeTuning = new HomeTuning { Solid = "#267DA3" };
                prefs.HomeThemeBehindSidebar = true;
                prefs.Layout = TabLayout.Sidebar;
                foreach (var right in new[] { false, true })
                {
                    prefs.SidebarOnRight = right;
                    window.RefreshPreferences();
                    await Layout();
                    var image = RenderChrome();
                    var edge = right ? image.PixelWidth - 1 : 0;
                    var inside = edge + (right ? -20 : 20);
                    var y = image.PixelHeight / 2;
                    Check(Pixel(image, edge, y).SequenceEqual(Pixel(image, inside, y)) &&
                        !Pixel(image, edge, y).SequenceEqual(Pixel(image, image.PixelWidth / 2, y)),
                        "The tint fills the full sidebar from the window edge through the inset controls.");
                }
                prefs.Layout = TabLayout.AcrossTop;
                prefs.SidebarOnRight = false;
                window.RefreshPreferences();
                await Layout();
                var strip = RenderChrome();
                Check(Pixel(strip, 0, 1).SequenceEqual(Pixel(strip, 20, 1)) &&
                    !Pixel(strip, 0, 1).SequenceEqual(Pixel(strip, 0, strip.PixelHeight / 2)),
                    "The tint fills the full tab strip through its side margins.");
                prefs.HomeTheme = HomeTheme.Off;
                prefs.HomeTuning = new HomeTuning();
                prefs.HomeThemeBehindSidebar = false;
            }
            window.ShowSettingsCategory("Themes");
            await Layout();
            var preview = Item<FrameworkElement>("ThemesPreview");
            var mockPeer = UIElementAutomationPeer.CreatePeerForElement(preview);
            Check(preview.ActualWidth == 480 && preview.ActualHeight == 300 &&
                mockPeer is { } && !mockPeer.IsControlElement() && !mockPeer.IsContentElement(),
                "The full-size mock is 480 by 300 and hidden from accessibility navigation.");
            Check(Visible<TextBlock>().Any(label => label.Text == "The blank tab stays plain.") &&
                !Visible<Slider>().Any() && !Visible<CheckBox>().Any(box => Named(box, "Show behind the tabs")),
                "Off shows the release description without tuning controls.");

            Pick("Home background/Solid colour");
            await Layout();
            var swatch = Control<Button>("Colour #D9E4D3");
            Check(VisualChildren(swatch).OfType<Border>().Any(border => border.Width == 24 && border.Height == 24),
                "A solid swatch has the release diameter.");
            Press(swatch);
            await Layout();
            Check(prefs.HomeTheme == HomeTheme.Solid && prefs.HomeTuning.Solid == "#D9E4D3" &&
                AutomationProperties.GetItemStatus(Control<Button>("Colour #D9E4D3")) == "Selected",
                "Solid swatches update the real theme and expose their selected state.");

            Pick("Home background/Gradient");
            await Layout();
            var dusk = Control<Button>("Dusk");
            var peach = Control<Button>("Peach");
            var gallery = (FrameworkElement)VisualTreeHelper.GetParent(dusk);
            Check(Math.Abs(dusk.TranslatePoint(new Point(), gallery).Y - peach.TranslatePoint(new Point(), gallery).Y) < 1,
                "The wide settings pane fits three gallery cards across.");
            Check(VisualChildren(dusk).OfType<Border>().Any(border => border.Width == 160 && border.Height == 100),
                "Gradient cards show 160 by 100 previews.");
            Press(Control<Button>("Mint"));
            await Layout();
            Check(prefs.HomeTuning is { GradientA: "#DDF0DC", GradientB: "#8FC7AA", Angle: 140 } &&
                AutomationProperties.GetItemStatus(Control<Button>("Mint")) == "Selected",
                "Applying a preset commits both pigments and the angle.");

            var intensity = Control<Slider>("Intensity");
            var track = (System.Windows.Controls.Primitives.Track)intensity.Template.FindName("PART_Track", intensity);
            Check(track.ActualWidth > track.Thumb.ActualWidth &&
                WpfSettings.SliderFraction(track, -20, 0) == 0 &&
                WpfSettings.SliderFraction(track, track.ActualWidth + 20, 0) == 1 &&
                Math.Abs(WpfSettings.SliderFraction(track, track.ActualWidth / 2 + 5, 5) - .5) < .001,
                "Dragging past either end clamps and grabbing the thumb off center preserves its offset.");
            var source = PresentationSource.FromVisual(intensity) ?? throw new InvalidOperationException("The slider has no presentation source.");
            intensity.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, source, 0, Key.Left) { RoutedEvent = Keyboard.PreviewKeyDownEvent });
            intensity.Value = 37;
            Check(prefs.HomeTuning.Intensity == 1 && Visible<TextBlock>().Any(label => label.Text == "37%"),
                "The slider displays its held value without committing it.");
            intensity.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice, source, 0, Key.Left) { RoutedEvent = Keyboard.PreviewKeyUpEvent });
            await Layout();
            Check(prefs.HomeTuning.Intensity == .37 &&
                VisualChildren(Control<Button>("Mint")).OfType<Border>().Any(border => border.Background is LinearGradientBrush { Opacity: 1 }),
                "Committed intensity changes the live background and leaves preset thumbnails at full strength.");
            Control<Slider>("Angle").Value = 270;
            await Layout();
            var liveGradient = VisualChildren(Item<FrameworkElement>("ThemesPreview")).OfType<Border>()
                .Select(border => border.Background).OfType<LinearGradientBrush>().Single();
            Check(prefs.HomeTuning.Angle == 270 && Visible<TextBlock>().Any(label => label.Text == "270°") &&
                AutomationProperties.GetItemStatus(Control<Button>("Mint")) == "Selected" &&
                Math.Abs(liveGradient.StartPoint.Y - 1) < .001 && Math.Abs(liveGradient.EndPoint.Y) < .001,
                "Changing the angle turns the live gradient and keeps the preset selected by its two colours.");

            Pick("Field position/Upper");
            await Layout();
            Pick("Field size/Large");
            await Layout();
            Control<Slider>("Field transparency").Value = 60;
            await Layout();
            var field = MockField();
            Check(prefs.HomeTuning is { FieldPosition: FieldPosition.Upper, FieldSize: FieldSize.Large, FieldClarity: .6 } &&
                field.Width == 275 && field.Height == 37.5 && Math.Abs(field.Margin.Top - 91.76) < .001 &&
                Math.Abs(field.Background.Opacity - .58) < .001,
                "Field controls update saved tuning and the preview's size, position, and translucency.");
            var toggle = Control<CheckBox>("Show behind the tabs");
            toggle.IsChecked = true;
            toggle.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Primitives.ButtonBase.ClickEvent));
            await Layout();
            var bar = VisualChildren(Item<FrameworkElement>("ThemesPreview")).OfType<Border>().Single(border => border.Height == 26);
            Check(prefs.HomeThemeBehindSidebar && bar.Background.Opacity == HomeBackground.ChromeTint &&
                VisualChildren(bar).OfType<StackPanel>().Single() is { Children.Count: 4 },
                "The top chrome contains four bars and uses the actual theme chrome tint.");

            prefs.Layout = TabLayout.Sidebar;
            prefs.SidebarOnRight = true;
            window.RefreshPreferences();
            await Layout();
            bar = VisualChildren(Item<FrameworkElement>("ThemesPreview")).OfType<Border>().Single(border => border.Width == 70);
            Check(bar.HorizontalAlignment == HorizontalAlignment.Right &&
                VisualChildren(bar).OfType<StackPanel>().Single() is { Orientation: Orientation.Vertical, Children.Count: 4 } &&
                MockField().Margin.Top == 72, "The preview follows right-sidebar placement and the upper field offset.");
            prefs.Layout = TabLayout.AcrossTop;
            window.RefreshPreferences();
            window.MinWidth = 480; // Simulate a constrained work area.
            window.Width = 480;
            await Layout();
            var menu = Control<Button>("Home background");
            Check(Item<FrameworkElement>("ThemesPreview").ActualWidth < 470 &&
                !Visible<RadioButton>().Any(button => AutomationProperties.GetAutomationId(button).StartsWith("Home background/", StringComparison.Ordinal)),
                "Narrow settings show the family menu.");
            var narrowDusk = Control<Button>("Dusk");
            var narrowPeach = Control<Button>("Peach");
            Check(narrowPeach.TranslatePoint(new Point(), (FrameworkElement)VisualTreeHelper.GetParent(narrowDusk)).Y >
                narrowDusk.TranslatePoint(new Point(), (FrameworkElement)VisualTreeHelper.GetParent(narrowDusk)).Y,
                "Gradient cards wrap on a narrow settings pane.");
            Press(menu);
            var menuPopup = menu.ContextMenu ?? throw new InvalidOperationException("The family menu did not open.");
            var imageChoice = menuPopup.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "Image"));
            imageChoice.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            menuPopup.IsOpen = false;
            await Layout();

            Check(prefs.HomeTheme == HomeTheme.Gradient && Item<Border>("ThemesImageThumbnail") is { Width: 176, Height: 114 } &&
                Visible<Button>().Any(button => Named(button, "Choose Image…")) && !Visible<Slider>().Any() &&
                !Visible<CheckBox>().Any(box => Named(box, "Show behind the tabs")),
                "Opening the empty Image family keeps the active gradient and shows the image chooser.");

            SaveImage(original, 80);
            SaveImage(replacement, 140);
            Settings().KeepHomePicture(original);
            await Layout();
            var first = prefs.HomeImage;
            copies.Add(first);
            Check(first != original && File.Exists(first) && File.Exists(original) &&
                prefs.HomeTheme == HomeTheme.Image && Item<Border>("ThemesImageThumbnail").Background is ImageBrush { Opacity: 1 } &&
                Control<Slider>("Intensity").Value == 37,
                "Picking an image keeps a copy and reveals the saved tuning while showing a full-strength thumbnail.");
            Settings().KeepHomePicture(first);
            Settings().KeepHomePicture(original + ".missing");
            Check(prefs.HomeImage == first && File.Exists(first), "Selecting the kept file again or encountering a failed pick preserves it.");
            Settings().KeepHomePicture(replacement);
            await Layout();
            var second = prefs.HomeImage;
            copies.Add(second);
            Check(second != first && File.Exists(second) && !File.Exists(first) && File.Exists(original) && File.Exists(replacement),
                "Replacing a picture removes only the preceding managed copy.");
            Press(Control<Button>("Remove image"));
            await Layout();
            Check(prefs.HomeTheme == HomeTheme.Off && prefs.HomeImage == "" && !File.Exists(second) && File.Exists(replacement) &&
                Item<Border>("ThemesImageThumbnail").Background is not ImageBrush && !Visible<Slider>().Any(),
                "Removing a picture leaves the Image family on show with the blank tab set to Off.");

            var search = Control<TextBox>("Find a setting");
            search.Text = "translucent";
            await WaitForSettingsSearch(window, Settings(), search.Text, token);
            await Layout();
            Check(Visible<CheckBox>().Any(box => Named(box, "Show behind the tabs")),
                "The existing Settings search still finds the behind-tabs preference.");
        }
        finally
        {
            window.CloseRequested();
            (prefs.Look, prefs.Layout, prefs.SidebarOnRight, prefs.HomeTheme, prefs.HomeTuning,
                prefs.HomeImage, prefs.HomeColor, prefs.HomeThemeBehindSidebar, prefs.Glass, prefs.Sidebar,
                prefs.HideSidebarUntilHover) = before;
            foreach (var path in copies.Append(original).Append(replacement))
                if (!string.IsNullOrEmpty(path) &&
                    Path.GetFullPath(path).StartsWith(app.DataPath + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                    File.Delete(path);
        }

        Task Layout() => window.Dispatcher.InvokeAsync(window.UpdateLayout, DispatcherPriority.ApplicationIdle, token).Task;
        RenderTargetBitmap RenderChrome()
        {
            var content = (Grid)window.Content;
            var image = new RenderTargetBitmap((int)content.ActualWidth, (int)content.ActualHeight, 96, 96, PixelFormats.Pbgra32);
            image.Render(content);
            return image;
        }
        static byte[] Pixel(BitmapSource image, int x, int y)
        {
            var pixel = new byte[4];
            image.CopyPixels(new Int32Rect(x, y, 1, 1), pixel, 4, 0);
            return pixel;
        }
        WpfSettings Settings() => VisualChildren(window).OfType<WpfSettings>().Single();
        IEnumerable<T> Visible<T>() where T : FrameworkElement => VisualChildren(Settings()).OfType<T>().Where(item => item.IsVisible);
        T Item<T>(string id) where T : FrameworkElement => Visible<T>().Single(item => AutomationProperties.GetAutomationId(item) == id);
        T Control<T>(string name) where T : FrameworkElement => Visible<T>().Single(item => Named(item, name));
        static bool Named(DependencyObject item, string name) => AutomationProperties.GetName(item) == name;
        static void Press(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        Border MockField() => (Border)VisualTreeHelper.GetParent(VisualChildren(Item<FrameworkElement>("ThemesPreview")).OfType<TextBlock>()
            .Single(label => label.Text == "Search or enter address"));

        void Pick(string id)
        {
            var button = Item<RadioButton>(id);
            var peer = UIElementAutomationPeer.CreatePeerForElement(button);
            Check(peer?.GetPattern(PatternInterface.SelectionItem) is ISelectionItemProvider,
                "Each segmented control exposes a native selection item.");
            ((ISelectionItemProvider)peer!.GetPattern(PatternInterface.SelectionItem)!).Select();
        }

        static void SaveImage(string path, byte shade)
        {
            var image = BitmapSource.Create(1, 1, 96, 96, PixelFormats.Bgra32, null, new byte[] { shade, shade, shade, 255 }, 4);
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(image));
            using var file = File.Create(path);
            encoder.Save(file);
        }
    }
}
