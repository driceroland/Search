using System.Windows.Controls.Primitives;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    internal IReadOnlyList<Workspace> SpaceRows => browser.Session.Spaces;
    internal void RefreshSpaceChrome()
    {
        foreach (var id in browser.Space.Panes) web.GetValueOrDefault(id)?.UpdatePinMode();
        DrawChrome();
    }

    private static readonly (string Symbol, string Name, string Glyph)[] SpaceIcons =
    [
        ("briefcase", "Work", "\uE821"), ("building.2", "Office", "\uEC06"), ("desktopcomputer", "Desktop", "\uE7F4"),
        ("laptopcomputer", "Laptop", "\uE770"), ("chevron.left.forwardslash.chevron.right", "Code", "\uE943"),
        ("terminal", "Terminal", "\uE756"), ("sparkles", "AI", "\uE734"), ("brain.head.profile", "Thinking", "\uE77B"),
        ("lightbulb", "Ideas", "\uEA80"), ("gamecontroller", "Games", "\uE7FC"), ("beach.umbrella", "Leisure", "\uE706"),
        ("cup.and.saucer", "Café", "\uE7AB"), ("music.note", "Music", "\uE8D6"), ("film", "Film", "\uE8B2"),
        ("paintpalette", "Art", "\uE790"), ("camera", "Photos", "\uE722"), ("house", "Home", "\uE80F"),
        ("book", "Reading", "\uE82D"), ("graduationcap", "Studies", "\uE7BE"), ("cart", "Shopping", "\uE7BF"),
        ("airplane", "Travel", "\uE709"), ("dumbbell", "Sport", "\uEADA"), ("leaf", "Nature", "\uE945"),
        ("heart", "Personal", "\uEB51")
    ];

    private static Color Rgb(OKLab lab)
    {
        var (r, g, b) = lab.Srgb();
        return Color.FromRgb(r, g, b);
    }

    private FrameworkElement SpaceSymbol(Workspace space, bool dot, int size = 14)
    {
        var glyph = SpaceIcons.FirstOrDefault(icon => icon.Symbol == space.Icon).Glyph ??
            (space == SpaceRows[0] ? "\uE80F" : "\uE821");
        var tint = space.Gradient?.Drawn is { Length: >= 2 } stops ? Rgb(stops[0]) : ParseColor(space.Color);
        var brush = !SystemParameters.HighContrast && tint is { } color ? new SolidColorBrush(color) : (Brush)Resources["Muted"];
        if (dot) return new Ellipse { Width = 7, Height = 7, Fill = brush };
        var icon = Design.Icon(glyph, size: size);
        icon.Foreground = brush;
        return icon;
    }

    private FrameworkElement SpaceHeading()
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        row.Children.Add(SpaceSymbol(browser.Space, false));
        var name = Design.Text(browser.Space.Name, "Muted", 12);
        name.Margin = new Thickness(7, 0, 0, 0);
        name.FontWeight = FontWeights.SemiBold;
        row.Children.Add(name);
        var button = ToolButton("", browser.Space.Name, ShowSpaces);
        button.Content = row;
        button.HorizontalContentAlignment = HorizontalAlignment.Left;
        return button;
    }

    // SpaceButtonPressStyle in Spaces.swift scales the label without moving
    // adjacent controls. Animate the template surface to keep the hit area fixed.
    private static readonly Lazy<ControlTemplate> SpacePress = new(() =>
    {
        var template = Design.ButtonTemplate(false);
        template.VisualTree.SetValue(RenderTransformOriginProperty, new Point(.5, .5));
        template.VisualTree.SetValue(RenderTransformProperty, new ScaleTransform());
        var press = new Trigger { Property = ButtonBase.IsPressedProperty, Value = true };
        press.EnterActions.Add(SpringTo(.88));
        press.ExitActions.Add(SpringTo(1));
        template.Triggers.Add(press);
        return template;

        static BeginStoryboard SpringTo(double target)
        {
            var board = new Storyboard();
            foreach (var axis in new[] { ScaleTransform.ScaleXProperty, ScaleTransform.ScaleYProperty })
            {
                var scale = new DoubleAnimation { To = target, Duration = TimeSpan.FromSeconds(.35), EasingFunction = new SpacePressEase() };
                Storyboard.SetTargetName(scale, "Surface");
                Storyboard.SetTargetProperty(scale, new PropertyPath("(0).(1)", RenderTransformProperty, axis));
                board.Children.Add(scale);
            }
            return new BeginStoryboard { Storyboard = board };
        }
    });

    private sealed class SpacePressEase : IEasingFunction
    {
        public double Ease(double normalizedTime)
        {
            if (normalizedTime >= 1) return 1;
            const double damping = .72, response = .22;
            var phase = normalizedTime * .35 * Math.Tau / response;
            var frequency = Math.Sqrt(1 - damping * damping);
            return 1 - Math.Exp(-damping * phase) *
                (Math.Cos(frequency * phase) + damping / frequency * Math.Sin(frequency * phase));
        }
    }

    private void ApplySpacePress(Button button)
    {
        if (Prefs.SnappySpaces && AddressMotion.Animates(Prefs)) button.Template = SpacePress.Value;
    }

    private Button NewSpaceButton()
    {
        var plus = Design.Button(Symbols.Draw("plus", size: 12), "New space", () => CreateSpace(false));
        ApplySpacePress(plus);
        return plus;
    }

    private FrameworkElement MakeSpaceButtons(bool separatePlus = false, double? room = null)
    {
        var list = SpaceRows.Where(item => Prefs.SpaceButtonsEveryProfile || item.Profile == browser.Space.Profile).ToArray();
        var vertical = icons || OpeningIcons;
        var row = new StackPanel { Orientation = vertical ? Orientation.Vertical : Orientation.Horizontal };
        var width = room ?? Math.Max(100, Prefs.SidebarWidth - 16);
        var fit = separatePlus ? list.Length : vertical || top ? 9 : Math.Max(1, (int)((width - (Prefs.SpacePlus ? 28 : 0) - (Prefs.SpaceDots ? 12 : 0)) /
            (Prefs.SpaceDots ? 16 : 22)));
        var shown = list[SpaceButtons.Around(Array.IndexOf(list, browser.Space), list.Length, fit)];
        var slots = SpaceButtons.Slots(true, shown.Length, Prefs.SpacePlus && !separatePlus);
        var size = Math.Clamp(width / slots - 2, 20, 26);
        foreach (var space in shown)
        {
            var current = space == browser.Space;
            var dot = !current && Prefs.SpaceDots;
            var button = ToolButton("", space.Name, anchor =>
            {
                if (current) ShowSpaces(anchor);
                else ChangeSpace(space);
            });
            button.Padding = new Thickness(2);
            button.Content = SpaceSymbol(space, dot);
            ApplySpacePress(button);
            shortcutSpaces[space.Id] = button;
            button.Margin = new Thickness(1);
            button.MinHeight = 0;
            button.Width = vertical ? 26 : dot ? 14 : size;
            button.Height = vertical && dot ? 14 : 26;
            if (list.Length == SpaceRows.Count || !Prefs.SpaceButtonsEveryProfile) AllowSpaceDrag(button, space);
            if (current) Design.Use(button, Control.BackgroundProperty, "Wash");
            row.Children.Add(button);
        }
        if (Prefs.SpacePlus && !separatePlus) row.Children.Add(NewSpaceButton());
        row.HorizontalAlignment = HorizontalAlignment.Center;
        return row;

        void AllowSpaceDrag(Button button, Workspace space)
        {
            Point? origin = null;
            button.PreviewMouseLeftButtonDown += (_, args) => origin = args.GetPosition(row);
            button.PreviewMouseLeftButtonUp += (_, _) => origin = null;
            button.PreviewMouseMove += (_, args) =>
            {
                if (origin is not { } start || args.LeftButton != MouseButtonState.Pressed) return;
                var delta = args.GetPosition(row) - start;
                if (Math.Abs(vertical ? delta.Y : delta.X) < 4) return;
                origin = null;
                var widths = shown.Select((item, index) => (item.Id, Element: (Button)row.Children[index]))
                    .ToDictionary(item => item.Id, item => vertical ? item.Element.ActualHeight : item.Element.ActualWidth);
                var sizes = SpaceButtons.Sizes(shown, browser.Space.Id, Prefs.SpaceDots, widths);
                var from = Array.IndexOf(shown, space);
                var destination = from;
                row.AllowDrop = true;
                row.Background = Brushes.Transparent;
                row.Drop += Drop;
                try
                {
                    if (DragDrop.DoDragDrop(button, new DataObject("Search.Windows.Space", space.Id.ToString()), DragDropEffects.Move)
                        != DragDropEffects.Move || from == destination) return;
                    var spaces = browser.Session.Spaces;
                    var at = spaces.IndexOf(shown[destination]);
                    if (at < 0 || !spaces.Remove(space)) return;
                    spaces.Insert(at, space);
                    app.SpacesChanged();
                }
                finally { row.Drop -= Drop; row.AllowDrop = false; }

                void Drop(object sender, DragEventArgs drop)
                {
                    if (!drop.Data.GetDataPresent("Search.Windows.Space")) return;
                    var movement = drop.GetPosition(row) - start;
                    destination = SpaceButtons.Target(from, vertical ? movement.Y : movement.X, sizes);
                    drop.Effects = DragDropEffects.Move;
                    drop.Handled = true;
                }
            };
        }
    }

    internal void PickSpaceIcon()
    {
        DismissOverlay();
        var grid = new UniformGrid { Columns = 6, Margin = new Thickness(4) };
        foreach (var (symbol, name, glyph) in SpaceIcons)
        {
            var button = Design.Button(Design.Icon(glyph, size: 16), name, () =>
            {
                browser.Space.Icon = symbol;
                DismissOverlay();
                app.SpacesChanged();
            }, browser.Space.Icon == symbol ? "Wash" : null);
            button.Height = 38;
            grid.Children.Add(button);
        }
        ShowCard(grid, width: 285);
    }

    private static readonly Lazy<BitmapSource> Grain = new(() =>
    {
        const int side = 128;
        var pixels = new byte[side * side * 4];
        uint seed = 0x9E3779B9;
        for (var index = 0; index < pixels.Length; index += 4)
        {
            seed ^= seed << 13;
            seed ^= seed >> 17;
            seed ^= seed << 5;
            var value = 2.0 * seed / uint.MaxValue - 1;
            var alpha = (byte)(Math.Abs(value) * 255);
            pixels[index] = pixels[index + 1] = pixels[index + 2] = value > 0 ? alpha : (byte)0;
            pixels[index + 3] = alpha;
        }
        var bitmap = BitmapSource.Create(side, side, 192, 192, PixelFormats.Pbgra32, null, pixels, side * 4);
        bitmap.Freeze();
        return bitmap;
    });

    private static LinearGradientBrush GradientBrush(SpaceGradient gradient, SpaceStrength strength, bool dark)
    {
        var brush = new LinearGradientBrush { StartPoint = new Point(0, 0), EndPoint = new Point(1, 1) };
        foreach (var (offset, colour) in gradient.Stops(strength, dark))
            brush.GradientStops.Add(new GradientStop(Rgb(colour), offset));
        return brush;
    }

    private void AddSpaceWash()
    {
        if (SystemParameters.HighContrast) return;
        var space = browser.Space;
        var dark = Design.IsDark(Prefs.Look);
        var strength = space.Strength;
        var surface = new Grid { IsHitTestVisible = false };
        if (space.Gradient is { Drawn.Length: >= 2 } gradient)
        {
            var brush = GradientBrush(gradient, strength, dark);
            brush.MappingMode = BrushMappingMode.Absolute;
            surface.SizeChanged += (_, e) =>
            {
                var (x1, y1, x2, y2) = gradient.Points(e.NewSize.Width, e.NewSize.Height);
                brush.StartPoint = new Point(x1, y1);
                brush.EndPoint = new Point(x2, y2);
            };
            surface.Background = brush;
            if (gradient.Grain)
                surface.Children.Add(new Border
                {
                    Background = new ImageBrush(Grain.Value)
                    {
                        TileMode = TileMode.Tile, ViewportUnits = BrushMappingMode.Absolute,
                        Viewport = new Rect(0, 0, 64, 64), Opacity = strength.GrainOpacity(dark)
                    }
                });
        }
        else if (OKLab.Parse(space.Color) is { } colour)
            surface.Background = new SolidColorBrush(Rgb(strength.Tone(colour, dark)));
        else if (Paint(space.Color) is { } existing) surface.Background = existing;
        else return;
        surface.Background.Opacity = strength.Opacity(dark);
        Grid.SetRowSpan(surface, 2);
        chrome.Children.Add(surface);
    }

    private Action? cancelSpaceLook;

    internal void ColorSpace()
    {
        DismissOverlay();
        var space = browser.Space;
        var saved = (space.Color, space.Gradient, space.Strength);
        var custom = space.Gradient?.Name == "Custom gradient";
        var well = 0;
        var panel = new StackPanel { Margin = new Thickness(9) };
        var scroll = new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        cancelSpaceLook = () =>
        {
            (space.Color, space.Gradient, space.Strength) = saved;
            app.SpacesChanged();
        };
        Render();
        ShowCard(scroll, width: 300);

        void Apply()
        {
            app.SpacesChanged();
            Render();
        }

        void Render()
        {
            panel.Children.Clear();
            var index = SpacePalette.Index(space.Color);
            var active = space.Gradient;
            var gradient = active ?? SpaceGradient.Starting(index);
            var dark = Design.IsDark(Prefs.Look);
            var name = active?.Name ?? SpacePalette.Names[index];
            var preview = new Grid { Height = 76 };
            Design.Use(preview, Panel.BackgroundProperty, "Frame");
            Brush? tint = active is not null ? GradientBrush(active, space.Strength, dark) :
                OKLab.Parse(space.Color) is { } lab ? new SolidColorBrush(Rgb(space.Strength.Tone(lab, dark))) : null;
            if (tint is LinearGradientBrush direction)
            {
                var (x1, y1, x2, y2) = gradient.Points(268, 76);
                direction.MappingMode = BrushMappingMode.Absolute;
                direction.StartPoint = new Point(x1, y1);
                direction.EndPoint = new Point(x2, y2);
            }
            if (tint is not null) preview.Children.Add(new Border { Background = tint, Opacity = space.Strength.Opacity(dark) });
            preview.Children.Add(SpaceSymbol(space, false, 21));
            var label = Design.Text(name, "Ink", 11);
            label.VerticalAlignment = VerticalAlignment.Bottom;
            label.Margin = new Thickness(9, 0, 0, 6);
            preview.Children.Add(label);
            panel.Children.Add(preview);
            var solids = Section("Color", 6);
            for (var i = 0; i < SpacePalette.Names.Length; i++)
            {
                var pick = i;
                Swatch(solids, SpacePalette.Names[i], Paint(SpacePalette.Colour(i)), active is null && i == index, () =>
                {
                    space.Color = SpacePalette.Colour(pick);
                    space.Gradient = null;
                    well = 0;
                    Apply();
                });
            }
            var presets = Section("Gradient", 6);
            foreach (var (title, preset) in SpaceGradient.Presets)
                Swatch(presets, title, GradientBrush(preset, SpaceStrength.Subtle, dark), title == name, () =>
                {
                    space.Gradient = preset with { Angle = gradient.Angle, Grain = gradient.Grain };
                    well = 0;
                    Apply();
                });
            var strengths = Section("Strength", 4);
            strengths.IsEnabled = active is not null || space.Color.Length != 0;
            foreach (var strength in Enum.GetValues<SpaceStrength>())
            {
                var button = Design.Button(Design.Text(strength.ToString(), "Ink", 11), strength.ToString(),
                    () => { space.Strength = strength; Apply(); }, strength == space.Strength ? "Wash" : null);
                button.Padding = new Thickness(2);
                strengths.Children.Add(button);
            }
            panel.Children.Add(Design.Button((custom ? "▾  " : "▸  ") + "Custom gradient", "Custom gradient",
                () => { custom = !custom; Render(); }));
            if (custom)
            {
                var wells = Section("", 6);
                foreach (var (hex, at) in gradient.Colours.Select((value, i) => (value, i)))
                    Swatch(wells, $"Color {at + 1}", Paint(hex), well == at, () => { well = at; Render(); });
                var add = gradient.Colours.Count == 2;
                wells.Children.Add(Design.Button(add ? "+" : "−", add ? "Add a color" : "Remove the last color", () =>
                {
                    var colours = gradient.Colours.ToList();
                    if (add) colours.Add(colours[^1]); else colours.RemoveAt(2);
                    well = add ? 2 : Math.Min(well, 1);
                    space.Gradient = gradient with { Colours = colours };
                    Apply();
                }));
                var swatches = Section("", 7);
                foreach (var (title, hex) in SpaceGradient.Swatches)
                    Swatch(swatches, title, Paint(hex), gradient.Colours[well] == hex, () =>
                    {
                        var colours = gradient.Colours.ToArray();
                        colours[well] = hex;
                        space.Gradient = gradient with { Colours = colours };
                        Apply();
                    });
                var arrows = Section("", 8);
                foreach (var (arrow, at) in "↑↗→↘↓↙←↖".Select((value, i) => (value, i)))
                {
                    var angle = at * 45;
                    var directionButton = Design.Button(arrow.ToString(), $"Direction {angle} degrees",
                        () => { space.Gradient = gradient with { Angle = angle }; Apply(); },
                        gradient.Angle == angle ? "Wash" : null);
                    directionButton.Padding = new Thickness(2);
                    arrows.Children.Add(directionButton);
                }
                var grain = Design.Toggle("Grain", gradient.Grain);
                grain.Click += (_, _) => { space.Gradient = gradient with { Grain = grain.IsChecked == true }; Apply(); };
                var line = new DockPanel { Margin = new Thickness(2, 8, 2, 4) };
                DockPanel.SetDock(grain, Dock.Right);
                line.Children.Add(grain);
                line.Children.Add(Design.Text("Grain"));
                panel.Children.Add(line);
            }
            panel.Children.Add(Design.Button("Done", "Done", DismissOverlay, "Tile"));
        }

        UniformGrid Section(string title, int columns)
        {
            if (title != "")
            {
                var text = Design.Text(title, "Muted", 11);
                text.Margin = new Thickness(2, 10, 0, 4);
                panel.Children.Add(text);
            }
            var grid = new UniformGrid { Columns = columns, Margin = new Thickness(0, 2, 0, 2) };
            panel.Children.Add(grid);
            return grid;
        }

        static void Swatch(Panel row, string label, Brush? fill, bool selected, Action choose)
        {
            var dot = new Ellipse { Width = 21, Height = 21, Fill = fill, StrokeThickness = selected ? 2 : 1 };
            Design.Use(dot, Shape.StrokeProperty, selected ? "Ink" : "Hairline");
            var button = Design.Button(dot, label, choose);
            button.Padding = new Thickness(2);
            row.Children.Add(button);
        }
    }
}
