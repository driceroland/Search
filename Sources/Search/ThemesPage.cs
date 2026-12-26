using System.Globalization;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Threading;
using Microsoft.Win32;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class WpfSettings
{
    private const double ThemePreviewWidth = 480;
    private const double ThemePreviewHeight = 300;
    private const double ThemeSegmentsWidth = 470;
    private static readonly string[] ThemeSwatches = ["#E8DFD0", "#F3D9CF", "#D9E4D3", "#D3DFEA", "#E4D8EC", "#2B2B2E"];
    private static readonly Lazy<ControlTemplate> ThemeSegmentTemplate = new(MakeThemeSegmentTemplate);
    private static readonly Lazy<ControlTemplate> ThemeButtonTemplate = new(MakeThemeButtonTemplate);
    private StackPanel? themePage;
    private bool browsingHomeImages;

    private void HomeThemeSettings()
    {
        var terms = Fuzzy.Words(search.Text);
        var fullPage = terms.Length == 0;
        bool Found(string title) => Fuzzy.Rank(terms, "Themes Home background " + title) >= 0;
        var active = Prefs.HomeTheme ?? browser.CurrentTheme;
        var family = browsingHomeImages ? HomeTheme.Image : active;
        var picture = browser.HomePicture();
        var tuning = Prefs.HomeTuning;
        if (Prefs.HomeTheme == null && BrowserWindow.Paint(Prefs.HomeColor) is { } legacy)
        {
            static string Hex(Color colour) => $"#{colour.R:X2}{colour.G:X2}{colour.B:X2}";
            if (legacy is SolidColorBrush solid) tuning = tuning with { Solid = Hex(solid.Color) };
            else if (legacy is LinearGradientBrush gradient)
                tuning = tuning with { GradientA = Hex(gradient.GradientStops[0].Color),
                    GradientB = Hex(gradient.GradientStops[1].Color), Angle = 45 };
        }

        var page = new StackPanel();
        FrameworkElement? mock = null;
        AutomationProperties.SetAutomationId(page, "ThemesPage");
        themePage = page;
        if (Found("Solid colour color gradient image wallpaper photo new tab off"))
        {
            mock = ThemeMock(tuning);
            page.Children.Add(mock);
            var menu = ThemeFamilyMenu(family, Choose);
            var segments = ThemeSegments("Home background", family, FamilyTitle, FamilyTitle, Choose);
            var picker = new Grid { MaxWidth = ThemePreviewWidth, HorizontalAlignment = HorizontalAlignment.Left };
            picker.Children.Add(segments);
            picker.Children.Add(menu);
            void Adapt(double width)
            {
                var wide = width >= ThemeSegmentsWidth;
                segments.Visibility = wide ? Visibility.Visible : Visibility.Collapsed;
                menu.Visibility = wide ? Visibility.Collapsed : Visibility.Visible;
                picker.Width = wide ? width : double.NaN;
            }
            Adapt(mock.ActualWidth);
            mock.SizeChanged += (_, e) => Adapt(e.NewSize.Width);
            AddThemeItem(page, picker, 16);
        }

        switch (family)
        {
            case HomeTheme.Off when fullPage:
                AddThemeItem(page, Design.Text("The blank tab stays plain.", "Muted", 12), 16);
                break;
            case HomeTheme.Solid when Found("Solid colour color swatches"):
                var swatches = new WrapPanel();
                foreach (var hex in ThemeSwatches)
                {
                    var on = active == HomeTheme.Solid && tuning.Solid.Equals(hex, StringComparison.OrdinalIgnoreCase);
                    var sample = ThemeRim(24, 24, 12, 1.5, on ? "Ink" : "Hairline");
                    sample.Background = new SolidColorBrush(BrowserWindow.HomeColour(hex, false));
                    var swatch = ThemeButton(sample, "Colour " + hex, () => SetTuning(tuning with { Solid = hex }, HomeTheme.Solid));
                    swatch.Margin = new Thickness(0, 0, 10, 0);
                    AutomationProperties.SetItemStatus(swatch, on ? "Selected" : "");
                    swatches.Children.Add(swatch);
                }
                swatches.Children.Add(ColourButton("Colour", tuning.Solid, hex => tuning with { Solid = hex }));
                AddThemeItem(page, swatches, 16);
                break;
            case HomeTheme.Gradient:
                var gradientControls = new StackPanel();
                if (Found("Gradient presets dusk sea peach mint mono"))
                {
                    var cards = new WrapPanel
                    {
                        MaxWidth = 540, HorizontalAlignment = HorizontalAlignment.Left,
                        Margin = new Thickness(-7, -7, -7, -7)
                    };
                    foreach (var preset in Enum.GetValues<GradientPreset>())
                    {
                        var setting = tuning.Apply(preset);
                        var on = active == HomeTheme.Gradient &&
                            tuning.GradientA.Equals(setting.GradientA, StringComparison.OrdinalIgnoreCase) &&
                            tuning.GradientB.Equals(setting.GradientB, StringComparison.OrdinalIgnoreCase);
                        var preview = ThemeRim(160, 100, 10, 1, "Hairline");
                        preview.Background = browser.HomeWall(HomeTheme.Gradient, setting, new Size(160, 100), thumbnail: true);
                        var tile = new Grid();
                        preview.Margin = new Thickness(3);
                        tile.Children.Add(preview);
                        var edge = ThemeRim(166, 106, 13, 2.5);
                        edge.BorderBrush = on ? new SolidColorBrush(SystemParameters.WindowGlassColor) : Brushes.Transparent;
                        if (on && SystemParameters.HighContrast)
                            edge.SetResourceReference(Border.BorderBrushProperty, SystemColors.HighlightBrushKey);
                        tile.Children.Add(edge);
                        var label = Design.Text(preset.ToString(), on ? "Ink" : "Muted", 11.5);
                        label.HorizontalAlignment = HorizontalAlignment.Center;
                        label.FontWeight = on ? FontWeights.Medium : FontWeights.Normal;
                        var captioned = new StackPanel();
                        captioned.Children.Add(tile);
                        AddThemeItem(captioned, label, 6);
                        var card = ThemeButton(captioned, preset.ToString(), () => SetTuning(setting, HomeTheme.Gradient));
                        card.Margin = new Thickness(7);
                        AutomationProperties.SetItemStatus(card, on ? "Selected" : "");
                        cards.Children.Add(card);
                    }
                    gradientControls.Children.Add(cards);
                }
                if (Found("Gradient from to colour color"))
                {
                    var colours = new StackPanel { Orientation = Orientation.Horizontal };
                    var from = ColourButton("From", tuning.GradientA, hex => tuning with { GradientA = hex });
                    from.Margin = new Thickness(0, 0, 16, 0);
                    colours.Children.Add(from);
                    colours.Children.Add(ColourButton("To", tuning.GradientB, hex => tuning with { GradientB = hex }));
                    AddThemeItem(gradientControls, colours, 12);
                }
                if (Found("Angle"))
                    AddThemeItem(gradientControls, ThemeSlider("Angle", tuning.Angle, 360, "°",
                        value => SetTuning(tuning with { Angle = value }, HomeTheme.Gradient)), 12);
                if (gradientControls.Children.Count > 0) AddThemeItem(page, gradientControls, 16);
                break;
            case HomeTheme.Image when Found("Image picture photo wallpaper choose remove"):
                var image = ThemeRim(176, 114, 8, 1, "Hairline");
                if (picture != null && browser.HomeWall(HomeTheme.Image, tuning, thumbnail: true) is { } thumb)
                    image.Background = thumb;
                else
                {
                    Design.Use(image, Border.BackgroundProperty, "Wash");
                    image.Child = Symbols.Draw("photo.artframe", "Muted", 16);
                }
                AutomationProperties.SetAutomationId(image, "ThemesImageThumbnail");
                image.VerticalAlignment = VerticalAlignment.Top;
                image.Margin = new Thickness(0, 0, 16, 0);
                var actions = new StackPanel();
                actions.Children.Add(ThemePill("Choose Image…", "Choose Image…", PickHomePicture));
                if (!string.IsNullOrEmpty(Prefs.HomeImage))
                    AddThemeItem(actions, ThemePill("Remove", "Remove image", RemoveHomePicture), 8);
                var note = Design.Text("A copy is kept inside Search.", "Muted", 11);
                note.TextWrapping = TextWrapping.Wrap;
                AddThemeItem(actions, note, 8);
                var imageLine = new DockPanel();
                imageLine.Children.Add(image);
                imageLine.Children.Add(actions);
                AddThemeItem(page, imageLine, 16);
                break;
        }

        if (family != HomeTheme.Off && (family != HomeTheme.Image || picture != null))
        {
            var adjustment = new StackPanel();
            if (Found("Intensity"))
                adjustment.Children.Add(ThemeSlider("Intensity", tuning.Intensity * 100, 100, "%",
                    value => SetTuning(tuning with { Intensity = value / 100 })));
            if (Found("Field position upper centre center") || Found("Field size small medium large") || Found("Field transparency"))
                AddThemeItem(adjustment, FieldLine(), 8);
            if (adjustment.Children.Count > 0) AddThemeItem(page, adjustment, 16);
        }
        if ((!fullPage || family != HomeTheme.Off && (family != HomeTheme.Image || picture != null)) &&
            Found("Show behind the tabs sidebar tab bar translucent"))
        {
            var title = "Show behind the tabs";
            var description = "Extends the background behind the sidebar or tab bar on a blank tab.";
            var toggle = Design.Toggle(title, Prefs.HomeThemeBehindSidebar);
            toggle.Margin = new Thickness(12, 0, 0, 0);
            AutomationProperties.SetHelpText(toggle, description);
            toggle.Click += (_, _) =>
            {
                Prefs.HomeThemeBehindSidebar = toggle.IsChecked == true;
                RefreshThemes(changed: true);
            };
            DockPanel.SetDock(toggle, Dock.Right);
            var captions = new StackPanel();
            captions.Children.Add(Design.Text(title, "Ink", 12.5));
            var detail = Design.Text(description, "Muted", 11);
            detail.TextWrapping = TextWrapping.Wrap;
            AddThemeItem(captions, detail, 2);
            var line = new DockPanel { MaxWidth = ThemePreviewWidth, HorizontalAlignment = HorizontalAlignment.Left };
            if (mock != null)
                line.SetBinding(WidthProperty, new Binding(nameof(ActualWidth)) { Source = mock });
            line.Children.Add(toggle);
            line.Children.Add(captions);
            AddThemeItem(page, line, 18);
        }

        if (page.Children.Count > 0) rows.Children.Add(page);

        void Choose(HomeTheme next)
        {
            var wasBrowsing = browsingHomeImages;
            browsingHomeImages = next == HomeTheme.Image && picture == null;
            if (!browsingHomeImages && next != active)
                SetTuning(tuning, next);
            else if (wasBrowsing != browsingHomeImages)
                RefreshThemes(changed: false);
        }

        void SetTuning(HomeTuning value, HomeTheme? selection = null)
        {
            Prefs.HomeTuning = value;
            if (selection is { } theme) Prefs.HomeTheme = theme;
            RefreshThemes(changed: true);
        }

        FrameworkElement FieldLine()
        {
            var line = new Grid();
            line.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(74) });
            line.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            line.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            line.ColumnDefinitions.Add(new ColumnDefinition());
            line.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            line.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            line.Children.Add(Design.Text("Field", "Muted", 12));
            if (Found("Field position upper centre center"))
            {
                const string help = "Where the field stands on a blank tab";
                var position = ThemeSegments("Field position", tuning.FieldPosition, value => value.ToString(),
                    value => value.ToString(), value => SetTuning(tuning with { FieldPosition = value }), help);
                position.Margin = new Thickness(0, 0, 10, 0);
                Grid.SetColumn(position, 1);
                line.Children.Add(position);
            }
            if (Found("Field size small medium large"))
            {
                const string help = "The field’s size";
                var size = ThemeSegments("Field size", tuning.FieldSize, value => value.ToString()[..1],
                    value => value.ToString(), value => SetTuning(tuning with { FieldSize = value }), help);
                size.Margin = new Thickness(0, 0, 10, 0);
                Grid.SetColumn(size, 2);
                line.Children.Add(size);
            }
            if (Found("Field transparency"))
            {
                var clarity = ThemeSlider("Field transparency", tuning.FieldClarity * 100, 100, "%",
                    value => SetTuning(tuning with { FieldClarity = value / 100 }), showsTitle: false,
                    help: "How much of the background shows through the field");
                Grid.SetColumn(clarity, 3);
                line.Children.Add(clarity);
                line.SizeChanged += (_, e) =>
                {
                    var wrap = fullPage && e.NewSize.Width < 360;
                    Grid.SetRow(clarity, wrap ? 1 : 0);
                    Grid.SetColumn(clarity, wrap ? 1 : 3);
                    Grid.SetColumnSpan(clarity, wrap ? 3 : 1);
                    clarity.Margin = wrap ? new Thickness(0, 8, 0, 0) : new Thickness(0);
                };
            }
            return line;
        }

        Button ColourButton(string label, string hex, Func<string, HomeTuning> update)
        {
            var sample = ThemeRim(28, 16, 4, 1, "Hairline");
            sample.Background = new SolidColorBrush(BrowserWindow.HomeColour(hex, false));
            var content = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var title = Design.Text(label, "Ink", 12);
            title.Margin = new Thickness(0, 0, 8, 0);
            content.Children.Add(title);
            content.Children.Add(sample);
            var button = ThemeButton(content, label, () =>
            {
                var initial = HomeBackground.Channels(hex, false);
                using var dialog = new Forms.ColorDialog { FullOpen = true,
                    Color = System.Drawing.Color.FromArgb(initial.Red, initial.Green, initial.Blue) };
                if (dialog.ShowDialog() != Forms.DialogResult.OK) return;
                var c = dialog.Color;
                SetTuning(update($"#{c.R:X2}{c.G:X2}{c.B:X2}"), family);
            });
            button.MinHeight = 24;
            AutomationProperties.SetItemStatus(button, hex);
            return button;
        }
    }

    private FrameworkElement ThemeMock(HomeTuning tuning)
    {
        var side = Prefs.Layout == TabLayout.Sidebar;
        var right = Prefs.SidebarOnRight;
        var art = new Grid();
        Design.Use(art, Panel.BackgroundProperty, "Ground");
        var wall = browser.HomeWall(new Size(ThemePreviewWidth, ThemePreviewHeight));
        if (wall != null)
        {
            var backdrop = new Border { Background = wall };
            if (wall is LinearGradientBrush && Prefs.HomeTheme != null)
                backdrop.SizeChanged += (_, e) => backdrop.Background = browser.HomeWall(e.NewSize);
            art.Children.Add(backdrop);
        }
        else tuning = new HomeTuning();

        var scale = tuning.Scale;
        var upper = tuning.FieldPosition == FieldPosition.Upper;
        var barHeight = side ? 0 : 26;
        var field = ThemeRim(220 * scale, 30 * scale, 9 * scale, 1, "Hairline");
        field.HorizontalAlignment = HorizontalAlignment.Center;
        field.VerticalAlignment = upper ? VerticalAlignment.Top : VerticalAlignment.Center;
        if (upper) field.Margin = new Thickness(0, barHeight + (ThemePreviewHeight - barHeight) * .24, 0, 0);
        field.Background = ThemeTint(1 - tuning.FieldClarity * .7);
        field.Child = Design.Text("Search or enter address", "Muted", 11 * scale);
        ((TextBlock)field.Child).HorizontalAlignment = HorizontalAlignment.Center;
        art.Children.Add(field);

        var tabs = new StackPanel { Orientation = side ? Orientation.Vertical : Orientation.Horizontal };
        for (var index = 0; index < 4; index++)
        {
            var tab = new Border
            {
                Height = side ? 8 : 10, Width = side ? double.NaN : 56,
                CornerRadius = new CornerRadius(3), Opacity = .35, VerticalAlignment = VerticalAlignment.Center,
                Margin = index == 0 ? new Thickness(0) : side ? new Thickness(0, 6, 0, 0) : new Thickness(6, 0, 0, 0)
            };
            Design.Use(tab, Border.BackgroundProperty, "Muted");
            tabs.Children.Add(tab);
        }
        var chromeContent = new Grid();
        tabs.Margin = side ? new Thickness(10) : new Thickness(10, 0, 10, 0);
        chromeContent.Children.Add(tabs);
        var seam = new Border
        {
            BorderThickness = side ? (right ? new Thickness(1, 0, 0, 0) : new Thickness(0, 0, 1, 0)) : new Thickness(0, 0, 0, 1)
        };
        Design.Use(seam, Border.BorderBrushProperty, "Hairline");
        chromeContent.Children.Add(seam);
        var chrome = new Border
        {
            Width = side ? 70 : double.NaN, Height = side ? double.NaN : 26,
            HorizontalAlignment = side ? (right ? HorizontalAlignment.Right : HorizontalAlignment.Left) : HorizontalAlignment.Stretch,
            VerticalAlignment = side ? VerticalAlignment.Stretch : VerticalAlignment.Top,
            Background = ThemeTint(Prefs.HomeThemeBehindSidebar ? HomeBackground.ChromeTint : 1),
            Child = chromeContent
        };
        art.Children.Add(chrome);
        art.Children.Add(ThemeRim(double.NaN, double.NaN, 12, 1, "Hairline"));
        var mock = new ThemesMock
        {
            Child = art, MaxWidth = ThemePreviewWidth, Height = ThemePreviewHeight,
            HorizontalAlignment = HorizontalAlignment.Left, IsHitTestVisible = false
        };
        AutomationProperties.SetAutomationId(mock, "ThemesPreview");
        return mock;
    }

    private Brush ThemeTint(double opacity)
    {
        var brush = ((Brush)FindResource("Ground")).Clone();
        brush.Opacity = opacity;
        brush.Freeze();
        return brush;
    }

    private sealed class ThemesMock : Decorator
    {
        protected override Size MeasureOverride(Size availableSize)
        {
            var size = new Size(Math.Min(ThemePreviewWidth, availableSize.Width), ThemePreviewHeight);
            base.MeasureOverride(size);
            return size;
        }

        protected override Size ArrangeOverride(Size size)
        {
            Clip = new RectangleGeometry(new Rect(size), 12, 12);
            return base.ArrangeOverride(size);
        }

        protected override AutomationPeer OnCreateAutomationPeer() => new MockPeer(this);

        private sealed class MockPeer(ThemesMock mock) : FrameworkElementAutomationPeer(mock)
        {
            protected override bool IsControlElementCore() => false;
            protected override bool IsContentElementCore() => false;
            protected override List<AutomationPeer>? GetChildrenCore() => null;
        }
    }

    private static string FamilyTitle(HomeTheme family) => family == HomeTheme.Solid ? "Solid colour" : family.ToString();

    private static Button ThemeFamilyMenu(HomeTheme active, Action<HomeTheme> choose)
    {
        var choices = Design.Menu(Enum.GetValues<HomeTheme>()
            .Select<HomeTheme, (string, Action?)>(option => (FamilyTitle(option), () => choose(option))));
        foreach (var item in choices.Items.OfType<MenuItem>())
            item.IsChecked = Equals(item.Header, FamilyTitle(active));
        var label = new StackPanel { Orientation = Orientation.Horizontal };
        label.Children.Add(Design.Text(FamilyTitle(active), "Ink", 12));
        var arrow = Symbols.Draw("chevron.down", "Muted", 9);
        arrow.Margin = new Thickness(9, 0, 0, 0);
        label.Children.Add(arrow);
        Button? button = null;
        button = Design.Button(label, "Home background", () => Design.ShowMenu(button!, choices), "Wash");
        button.MinHeight = 24;
        button.HorizontalAlignment = HorizontalAlignment.Left;
        button.ContextMenu = choices;
        AutomationProperties.SetItemStatus(button, FamilyTitle(active) + " selected");
        return button;
    }

    private static void AddThemeItem(Panel parent, FrameworkElement child, double spacing)
    {
        if (parent.Children.Count != 0)
            child.Margin = new Thickness(child.Margin.Left, child.Margin.Top + spacing, child.Margin.Right, child.Margin.Bottom);
        parent.Children.Add(child);
    }

    private static Border ThemeRim(double width, double height, double radius, double stroke, string? brush = null)
    {
        var rim = new Border { Width = width, Height = height, CornerRadius = new CornerRadius(radius), BorderThickness = new Thickness(stroke) };
        if (brush != null) Design.Use(rim, Border.BorderBrushProperty, brush);
        return rim;
    }

    private static Button ThemeButton(object content, string label, Action click)
    {
        var button = Design.Button(content, label, click);
        button.Template = ThemeButtonTemplate.Value;
        button.Padding = new Thickness(0);
        button.MinHeight = 0;
        return button;
    }

    private static ControlTemplate MakeThemeButtonTemplate()
    {
        var hit = new FrameworkElementFactory(typeof(Grid));
        hit.SetValue(Panel.BackgroundProperty, Brushes.Transparent);
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        presenter.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        hit.AppendChild(presenter);
        var ring = new FrameworkElementFactory(typeof(Border), "FocusRing");
        ring.SetValue(Border.CornerRadiusProperty, new CornerRadius(6));
        ring.SetValue(Border.BorderThicknessProperty, new Thickness(1));
        ring.SetValue(UIElement.IsHitTestVisibleProperty, false);
        hit.AppendChild(ring);
        var template = new ControlTemplate(typeof(Button)) { VisualTree = hit };
        var focus = new Trigger { Property = UIElement.IsKeyboardFocusedProperty, Value = true };
        focus.Setters.Add(new Setter(Border.BorderBrushProperty, new DynamicResourceExtension("Muted"), "FocusRing"));
        template.Triggers.Add(focus);
        return template;
    }

    private static Button ThemePill(string caption, string label, Action click)
    {
        var button = Design.Button(Design.Text(caption, "Ink", 11.5), label, click, "Ground");
        Design.Use(button, Control.BorderBrushProperty, "Hairline");
        button.HorizontalAlignment = HorizontalAlignment.Left;
        button.MinHeight = 24;
        button.Padding = new Thickness(10, 4, 10, 4);
        button.Tag = new CornerRadius(12);
        return button;
    }

    private static FrameworkElement ThemeSegments<T>(string label, T active, Func<T, string> caption,
        Func<T, string> name, Action<T> select, string? help = null) where T : struct, Enum
    {
        var group = new UniformGrid { Rows = 1 };
        KeyboardNavigation.SetTabNavigation(group, KeyboardNavigationMode.Once);
        foreach (var option in Enum.GetValues<T>())
        {
            var text = Design.Text(caption(option), "Ink", 12);
            var segment = new RadioButton
            {
                Template = ThemeSegmentTemplate.Value, Content = text, IsChecked = EqualityComparer<T>.Default.Equals(option, active),
                Height = 22, MinWidth = 23, Padding = new Thickness(7, 0, 7, 0),
                ToolTip = help, FocusVisualStyle = null
            };
            AutomationProperties.SetName(segment, name(option));
            AutomationProperties.SetAutomationId(segment, label + "/" + name(option));
            if (help != null) AutomationProperties.SetHelpText(segment, help);
            KeyboardNavigation.SetTabIndex(segment, segment.IsChecked == true ? 0 : 1);
            segment.Checked += (_, _) => select(option);
            group.Children.Add(segment);
        }
        group.PreviewKeyDown += (_, e) =>
        {
            if (e.Key is not (Key.Left or Key.Right) || Keyboard.FocusedElement is not RadioButton current) return;
            var index = group.Children.IndexOf(current);
            if (index < 0) return;
            var count = group.Children.Count;
            var next = (RadioButton)group.Children[(index + (e.Key == Key.Left ? count - 1 : 1)) % count];
            e.Handled = true;
            next.Focus();
            next.IsChecked = true;
        };
        var rim = new ThemeSegmentGroup { Child = group, Padding = new Thickness(2), CornerRadius = new CornerRadius(6) };
        AutomationProperties.SetName(rim, label);
        Design.Use(rim, Border.BackgroundProperty, "Wash");
        return rim;
    }

    private sealed class ThemeSegmentGroup : Border
    {
        protected override AutomationPeer OnCreateAutomationPeer() => new GroupPeer(this);

        private sealed class GroupPeer(ThemeSegmentGroup group) : FrameworkElementAutomationPeer(group)
        {
            protected override AutomationControlType GetAutomationControlTypeCore() => AutomationControlType.Group;
            protected override string GetClassNameCore() => "Group";
        }
    }

    private static ControlTemplate MakeThemeSegmentTemplate()
    {
        var background = new FrameworkElementFactory(typeof(Border), "Surface");
        background.SetValue(Border.CornerRadiusProperty, new CornerRadius(4));
        background.SetValue(Border.BorderThicknessProperty, new Thickness(1));
        background.SetValue(Border.BackgroundProperty, Brushes.Transparent);
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetBinding(FrameworkElement.MarginProperty,
            new Binding(nameof(Control.Padding)) { RelativeSource = RelativeSource.TemplatedParent });
        presenter.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        presenter.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        background.AppendChild(presenter);
        var template = new ControlTemplate(typeof(RadioButton)) { VisualTree = background };
        var pointer = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
        pointer.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("Hover"), "Surface"));
        template.Triggers.Add(pointer);
        var selected = new Trigger { Property = ToggleButton.IsCheckedProperty, Value = true };
        selected.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("Ground"), "Surface"));
        selected.Setters.Add(new Setter(Border.BorderBrushProperty, new DynamicResourceExtension("Hairline"), "Surface"));
        template.Triggers.Add(selected);
        var focus = new Trigger { Property = UIElement.IsKeyboardFocusedProperty, Value = true };
        focus.Setters.Add(new Setter(Border.BorderBrushProperty, new DynamicResourceExtension("Muted"), "Surface"));
        template.Triggers.Add(focus);
        return template;
    }

    private static FrameworkElement ThemeSlider(string title, double value, double maximum, string unit, Action<double> commit,
        bool showsTitle = true, string? help = null)
    {
        var line = new DockPanel();
        if (showsTitle)
        {
            var heading = Design.Text(title, "Muted", 12);
            heading.Width = 74;
            line.Children.Add(heading);
        }
        var reading = Design.Text(Display(value), "Muted", 11);
        reading.Width = 40;
        reading.Margin = new Thickness(10, 0, 0, 0);
        reading.TextAlignment = TextAlignment.Right;
        reading.Typography.NumeralAlignment = FontNumeralAlignment.Tabular;
        DockPanel.SetDock(reading, Dock.Right);
        line.Children.Add(reading);
        var slider = new Slider
        {
            Maximum = maximum, Value = value, SmallChange = 1, LargeChange = 10,
            IsMoveToPointEnabled = true, VerticalAlignment = VerticalAlignment.Center, ToolTip = help
        };
        AutomationProperties.SetName(slider, title);
        if (help != null) AutomationProperties.SetHelpText(slider, help);
        var pointerHeld = false;
        var keyHeld = false;
        var applied = value;
        string Display(double amount) => Math.Round(amount, MidpointRounding.AwayFromZero).ToString(CultureInfo.CurrentCulture) + unit;
        void Apply()
        {
            if (pointerHeld || keyHeld || applied == slider.Value) return;
            applied = slider.Value;
            commit(applied);
        }
        slider.ValueChanged += (_, _) => { reading.Text = Display(slider.Value); Apply(); };
        slider.AddHandler(PreviewMouseLeftButtonDownEvent, new MouseButtonEventHandler((_, _) =>
        {
            pointerHeld = true;
            slider.CaptureMouse();
        }), handledEventsToo: true);
        slider.AddHandler(PreviewMouseLeftButtonUpEvent, new MouseButtonEventHandler((_, _) =>
        {
            pointerHeld = false;
            if (slider.IsMouseCaptured) slider.ReleaseMouseCapture();
            Apply();
        }), handledEventsToo: true);
        slider.LostMouseCapture += (_, _) =>
        {
            // Capture can move from the slider to its thumb as a drag begins.
            _ = slider.Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
            {
                if (slider.IsMouseCaptureWithin) return;
                pointerHeld = false;
                Apply();
            });
        };
        slider.PreviewKeyDown += (_, e) =>
        {
            if (e.Key is Key.Left or Key.Right or Key.Up or Key.Down or Key.PageUp or Key.PageDown or Key.Home or Key.End)
                keyHeld = true;
        };
        slider.PreviewKeyUp += (_, _) => { keyHeld = false; Apply(); };
        slider.LostKeyboardFocus += (_, _) => { keyHeld = false; Apply(); };
        line.Children.Add(slider);
        return line;
    }

    private void RefreshThemes(bool changed)
    {
        var page = themePage;
        var focus = Keyboard.FocusedElement as FrameworkElement;
        string KeyFor(DependencyObject element)
        {
            var id = AutomationProperties.GetAutomationId(element);
            return id.Length == 0 ? AutomationProperties.GetName(element) : id;
        }
        var key = page != null && focus?.IsDescendantOf(page) == true ? KeyFor(focus) : "";
        if (changed) Changed();
        if (ReferenceEquals(page, themePage)) Render();
        if (key.Length == 0 || themePage is not { } target) return;
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Loaded, () =>
        {
            if (ReferenceEquals(themePage, target) && target.IsVisible)
                Find(target)?.Focus();
        });

        FrameworkElement? Find(DependencyObject parent)
        {
            if (parent is FrameworkElement element && element.Focusable && element.IsVisible && KeyFor(element) == key)
                return element;
            for (var index = 0; index < VisualTreeHelper.GetChildrenCount(parent); index++)
                if (Find(VisualTreeHelper.GetChild(parent, index)) is { } match) return match;
            return null;
        }
    }

    private void PickHomePicture()
    {
        var picker = new OpenFileDialog
        {
            Title = "Choose Image", Filter = "Images|*.jpg;*.jpeg;*.png;*.bmp;*.gif;*.webp;*.tif;*.tiff;*.ico|All files|*.*"
        };
        if (picker.ShowDialog(browser) == true) KeepHomePicture(picker.FileName);
    }

    internal void KeepHomePicture(string source)
    {
        var previous = Prefs.HomeImage;
        string? copied = null;
        try
        {
            if (Design.ImageFile(source) == null)
            {
                message.Text = "Search couldn’t open this image.";
                return;
            }

            var kept = Path.GetFullPath(source);
            if (!kept.Equals(previous, StringComparison.OrdinalIgnoreCase) || !IsKeptPicture(kept))
            {
                var directory = Directory.CreateDirectory(Path.Combine(app.DataPath, "Theme"));
                kept = Path.Combine(directory.FullName, "home-" + Guid.NewGuid().ToString("N") + Path.GetExtension(source));
                copied = kept;
                File.Copy(source, kept);
            }
            Prefs.HomeImage = kept;
            Prefs.HomeTheme = HomeTheme.Image;
            browsingHomeImages = false;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException
            or NotSupportedException or FormatException)
        {
            if (copied != null) RemoveKeptPicture(copied);
            message.Text = "Search couldn’t keep this picture.";
            return;
        }
        if (!previous.Equals(Prefs.HomeImage, StringComparison.OrdinalIgnoreCase)) RemoveKeptPicture(previous);
        RefreshThemes(changed: true);
    }

    private void RemoveHomePicture()
    {
        var previous = Prefs.HomeImage;
        var active = Prefs.HomeTheme ?? browser.CurrentTheme;
        Prefs.HomeImage = "";
        if (active == HomeTheme.Image) Prefs.HomeTheme = HomeTheme.Off;
        browsingHomeImages = true;
        RemoveKeptPicture(previous);
        RefreshThemes(changed: true);
    }

    private bool IsKeptPicture(string path)
    {
        var name = Path.GetFileNameWithoutExtension(path);
        var directory = Path.Combine(app.DataPath, "Theme");
        return string.Equals(Path.GetDirectoryName(Path.GetFullPath(path)), directory, StringComparison.OrdinalIgnoreCase) &&
            name.StartsWith("home-", StringComparison.Ordinal) && Guid.TryParseExact(name[5..], "N", out _) &&
            Directory.Exists(directory) && !File.GetAttributes(directory).HasFlag(FileAttributes.ReparsePoint);
    }

    // Legacy profiles may still point at an original outside Search’s copy directory.
    private void RemoveKeptPicture(string path)
    {
        if (string.IsNullOrEmpty(path)) return;
        try
        {
            if (IsKeptPicture(path)) File.Delete(path);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException
            or NotSupportedException) { }
    }
}
