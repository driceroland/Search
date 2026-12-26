using System.Windows.Automation;
using Microsoft.Win32;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class WpfSettings
{
    private void HomeThemeSettings()
    {
        var terms = Fuzzy.Words(search.Text);
        bool Found(string title) => Fuzzy.Rank(terms, "Themes Home background " + title) >= 0;
        var family = Prefs.HomeTheme ?? browser.CurrentTheme;
        var t = Prefs.HomeTuning;
        if (Prefs.HomeTheme == null && BrowserWindow.Paint(Prefs.HomeColor) is { } legacy)
        {
            static string Hex(Color colour) => $"#{colour.R:X2}{colour.G:X2}{colour.B:X2}";
            if (legacy is SolidColorBrush solid) t = t with { Solid = Hex(solid.Color) };
            else if (legacy is LinearGradientBrush gradient)
                t = t with { GradientA = Hex(gradient.GradientStops[0].Color), GradientB = Hex(gradient.GradientStops[1].Color), Angle = 45 };
        }
        string Title(HomeTheme theme) => theme == HomeTheme.Solid ? "Solid colour" : theme.ToString();
        void Save() { Changed(); Render(); }

        if (Found("Solid colour color gradient image wallpaper photo new tab off"))
        {
            Row("Home background", Picker("Home background", Title(family),
                Enum.GetValues<HomeTheme>().Select<HomeTheme, (string, Action?)>(option => (Title(option), () =>
                {
                    if (option == HomeTheme.Image && browser.CurrentTheme != HomeTheme.Image &&
                        string.IsNullOrEmpty(Prefs.HomeImage)) { PickHomePicture(); return; }
                    Prefs.HomeTuning = t;
                    Prefs.HomeTheme = option;
                    Save();
                }))));
            var sample = new Grid { Height = 122, Margin = new Thickness(0, 7, 0, 7), ClipToBounds = true };
            Design.Use(sample, Panel.BackgroundProperty, "Ground");
            sample.Children.Add(new Border { Background = browser.HomeWall() });
            var strip = new DockPanel();
            if (family != HomeTheme.Off)
            {
                var onTop = Prefs.Layout == TabLayout.AcrossTop;
                var chrome = new Border { Width = onTop ? double.NaN : 60, Height = onTop ? 17 : double.NaN };
                DockPanel.SetDock(chrome, onTop ? Dock.Top : Prefs.SidebarOnRight ? Dock.Right : Dock.Left);
                chrome.Opacity = Prefs.HomeThemeBehindSidebar ? HomeBackground.ChromeTint : 1;
                Design.Use(chrome, Border.BackgroundProperty, "Frame");
                strip.Children.Add(chrome);
            }
            var field = new Border
            {
                Height = 17 * t.Scale, Width = 163 * t.Scale, CornerRadius = new CornerRadius(5),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = t.FieldPosition == FieldPosition.Upper ? VerticalAlignment.Top : VerticalAlignment.Center,
                Margin = t.FieldPosition == FieldPosition.Upper ? new Thickness(0, 24, 0, 0) : new Thickness(0),
                Child = Design.Text("  Search or enter an address", "Muted", 8 * t.Scale)
            };
            var fill = ((Brush)FindResource("Tile")).Clone();
            fill.Opacity = 1 - t.FieldClarity * .7;
            field.Background = fill;
            strip.Children.Add(field);
            sample.Children.Add(strip);
            rows.Children.Add(new Border { Child = sample, Margin = new Thickness(5, 0, 5, 0) });
        }

        if (family == HomeTheme.Solid && Found("Solid colour color swatches"))
        {
            var choices = new WrapPanel();
            foreach (var hex in new[] { "#E8DFD0", "#F3D9CF", "#D9E4D3", "#D3DFEA", "#E4D8EC", "#2B2B2E" })
            {
                var colour = new Border { Width = 24, Height = 24, CornerRadius = new CornerRadius(12),
                    Background = new SolidColorBrush(BrowserWindow.HomeColour(hex, false)), BorderThickness = new Thickness(1.5) };
                Design.Use(colour, Border.BorderBrushProperty, t.Solid == hex ? "Ink" : "Hairline");
                var choice = Design.Button(colour, "Colour " + hex, () =>
                {
                    Prefs.HomeTuning = t with { Solid = hex };
                    Prefs.HomeTheme = HomeTheme.Solid;
                    Save();
                });
                choice.Padding = new Thickness(4);
                choices.Children.Add(choice);
            }
            choices.Children.Add(ColourButton("Colour", t.Solid, hex => t with { Solid = hex }));
            Row("Colour", choices);
        }
        if (family == HomeTheme.Gradient)
        {
            if (Found("Gradient presets dusk sea peach mint mono"))
            {
                var choices = new WrapPanel();
                foreach (var preset in Enum.GetValues<GradientPreset>())
                {
                    var setting = t.Apply(preset);
                    var sample = new Border { Width = 47, Height = 30, CornerRadius = new CornerRadius(5),
                        Background = new LinearGradientBrush(BrowserWindow.HomeColour(setting.GradientA, false),
                            BrowserWindow.HomeColour(setting.GradientB, false), setting.Angle) };
                    var stack = new StackPanel();
                    stack.Children.Add(sample);
                    stack.Children.Add(Design.Text(preset.ToString(), "Muted", 11));
                    var choice = Design.Button(stack, preset.ToString(), () =>
                    {
                        Prefs.HomeTheme = HomeTheme.Gradient;
                        Prefs.HomeTuning = setting;
                        Save();
                    }, t.GradientA == setting.GradientA && t.GradientB == setting.GradientB ? "Wash" : null);
                    choice.Padding = new Thickness(4);
                    choices.Children.Add(choice);
                }
                Row("Gradient", choices);
            }
            if (Found("Gradient from to colour color"))
            {
                Row("From", ColourButton("From", t.GradientA, hex => t with { GradientA = hex }));
                Row("To", ColourButton("To", t.GradientB, hex => t with { GradientB = hex }));
            }
            SliderRow("Angle", t.Angle, 360, "°", value => t with { Angle = value });
        }
        if (family == HomeTheme.Image && Found("Image picture photo wallpaper choose remove"))
        {
            Row("Background image", Design.Button("Choose image", "Choose image", PickHomePicture, "Tile"));
            if (Prefs.HomeImage.Length > 0)
                Row(Path.GetFileName(Prefs.HomeImage), Design.Button("Remove image", "Remove image", () =>
                {
                    RemoveKeptPicture(Prefs.HomeImage);
                    Prefs.HomeImage = "";
                    Prefs.HomeTheme = HomeTheme.Off;
                    Save();
                }, "Tile"));
        }
        if (family != HomeTheme.Off)
        {
            SliderRow("Intensity", t.Intensity * 100, 100, "%", value => t with { Intensity = value / 100 });
            if (Found("Field position upper centre center"))
                Row("Field position", Picker("Field position", t.FieldPosition.ToString(), Enum.GetValues<FieldPosition>()
                    .Select<FieldPosition, (string, Action?)>(option => (option.ToString(), () =>
                        { Prefs.HomeTuning = t with { FieldPosition = option }; Save(); }))));
            if (Found("Field size small medium large"))
                Row("Field size", Picker("Field size", t.FieldSize.ToString(), Enum.GetValues<FieldSize>()
                    .Select<FieldSize, (string, Action?)>(option => (option.ToString(), () =>
                        { Prefs.HomeTuning = t with { FieldSize = option }; Save(); }))));
            SliderRow("Field transparency", t.FieldClarity * 100, 100, "%", value => t with { FieldClarity = value / 100 });
        }
        if (Found("Show behind the tabs sidebar tab bar translucent"))
        {
            var toggle = Design.Toggle("Show behind the tabs", Prefs.HomeThemeBehindSidebar);
            toggle.Click += (_, _) => { Prefs.HomeThemeBehindSidebar = toggle.IsChecked == true; Save(); };
            Row("Show behind the tabs", toggle);
        }

        Button ColourButton(string label, string hex, Func<string, HomeTuning> update) =>
            Design.Button(hex, label, () =>
            {
                var initial = HomeBackground.Channels(hex, false);
                using var dialog = new Forms.ColorDialog { FullOpen = true,
                    Color = System.Drawing.Color.FromArgb(initial.Red, initial.Green, initial.Blue) };
                if (dialog.ShowDialog() != Forms.DialogResult.OK) return;
                var c = dialog.Color;
                Prefs.HomeTheme = family;
                Prefs.HomeTuning = update($"#{c.R:X2}{c.G:X2}{c.B:X2}");
                Save();
            }, "Tile");

        void SliderRow(string title, double value, int maximum, string unit, Func<double, HomeTuning> update)
        {
            if (!Found(title)) return;
            var control = new DockPanel();
            var label = Design.Text(Math.Round(value) + unit, "Muted", 12);
            label.Width = 48;
            label.TextAlignment = TextAlignment.Right;
            DockPanel.SetDock(label, Dock.Right);
            control.Children.Add(label);
            var slider = new Slider { Width = 150, Maximum = maximum, Value = value, TickFrequency = 1, IsSnapToTickEnabled = true };
            AutomationProperties.SetName(slider, title);
            void Commit()
            {
                if (Math.Abs(slider.Value - value) < .001) return;
                if (title == "Angle") Prefs.HomeTheme = HomeTheme.Gradient;
                Prefs.HomeTuning = update(slider.Value);
                Save();
            }
            slider.ValueChanged += (_, _) =>
            {
                label.Text = Math.Round(slider.Value) + unit;
                if (!slider.IsMouseCaptureWithin && !slider.IsKeyboardFocusWithin) Commit();
            };
            slider.AddHandler(Mouse.PreviewMouseUpEvent, new MouseButtonEventHandler((_, _) => Commit()), true);
            slider.PreviewKeyUp += (_, _) => Commit();
            control.Children.Add(slider);
            Row(title, control);
        }
    }

    private void PickHomePicture()
    {
        var picker = new OpenFileDialog { Filter = "Images|*.jpg;*.jpeg;*.png;*.bmp;*.gif;*.webp" };
        if (picker.ShowDialog(browser) == true) KeepHomePicture(picker.FileName);
    }

    internal void KeepHomePicture(string source)
    {
        try
        {
            if (Design.ImageFile(source) == null) { message.Text = "Search couldn’t open this image."; return; }
            var directory = Directory.CreateDirectory(Path.Combine(app.DataPath, "Theme"));
            var kept = Path.Combine(directory.FullName, "home-" + Guid.NewGuid().ToString("N") + Path.GetExtension(source));
            File.Copy(source, kept);
            var previous = Prefs.HomeImage;
            Prefs.HomeImage = kept;
            Prefs.HomeTheme = HomeTheme.Image;
            Changed();
            Render();
            RemoveKeptPicture(previous);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException
            or NotSupportedException or FormatException) { message.Text = "Search couldn’t keep this picture."; }
    }

    // Legacy profiles point at the user's original picture. Only a file
    // created by the picker in Search's own directory can be removed.
    private void RemoveKeptPicture(string path)
    {
        if (string.IsNullOrEmpty(path)) return;
        try
        {
            var name = Path.GetFileNameWithoutExtension(path);
            var directory = Path.Combine(app.DataPath, "Theme");
            if (Path.GetDirectoryName(Path.GetFullPath(path)) == directory && name.StartsWith("home-", StringComparison.Ordinal) &&
                Guid.TryParseExact(name[5..], "N", out _) && !File.GetAttributes(directory).HasFlag(FileAttributes.ReparsePoint))
                File.Delete(path);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException
            or NotSupportedException) { }
    }
}
