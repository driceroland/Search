using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using Microsoft.Win32;

namespace Search.Windows;

// Match SwiftUI's Capsule even when the content, font or display scale changes.
// A fixed large WPF radius gets clamped independently on each axis, forming an oval.
internal class CapsuleBorder : Border
{
    protected override void OnRender(DrawingContext drawing)
    {
        // Compute the arc at paint time. Changing Border.CornerRadius during
        // arrange invalidates measure and can leave the previous size on screen.
        var bounds = new Rect(RenderSize);
        var stroke = BorderThickness.Left;
        Pen? pen = null;
        if (stroke > 0 && BorderBrush != null)
        {
            pen = new Pen(BorderBrush, stroke);
            bounds.Inflate(-stroke / 2, -stroke / 2);
        }
        if (bounds.IsEmpty) return;
        var radius = Math.Min(bounds.Width, bounds.Height) / 2;
        drawing.DrawRoundedRectangle(Background, pen, bounds, radius, radius);
    }
}

internal static class Design
{
    internal static readonly double IconColumn = Metrics.iconColumn;
    internal const double CardGap = 8;
    internal const double CardRadius = 9.5;
    internal const double WindowRadius = CardRadius + CardGap;
    internal static readonly FontFamily SmallText = ChromeFonts.Text;
    internal static readonly FontFamily DisplayText = ChromeFonts.Display;
    internal static readonly FontFamily Symbols = new("Segoe MDL2 Assets");
    internal static readonly Lazy<ControlTemplate> NavigationButton = new(() => ButtonTemplate(false, dimDisabled: false));
    private static readonly Lazy<ControlTemplate> StandardButton = new(() => ButtonTemplate(false));
    private static readonly Lazy<ControlTemplate> CloseButton = new(() => ButtonTemplate(true));

    internal static bool IsDark(Look look) => look == Look.Dark || look == Look.System &&
        (Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
            "AppsUseLightTheme", 1) is 0);

    // The neutral, unthemed dark surfaces in the reference captures are sRGB
    // 25 and 16. Rounding the AppKit white components directly gave 28 and 19.
    internal const byte DarkGround = 0x19;
    internal const byte DarkFrame = 0x10;
    internal const byte DarkInk = 0xec;
    internal const byte DarkWash = 0x2c;
    internal static System.Drawing.Color WebBackground(Look look)
    {
        if (SystemParameters.HighContrast)
        {
            var color = SystemColors.WindowColor;
            return System.Drawing.Color.FromArgb(color.R, color.G, color.B);
        }
        return IsDark(look)
            ? System.Drawing.Color.FromArgb(DarkGround, DarkGround, DarkGround)
            : System.Drawing.Color.White;
    }

    internal static void Apply(FrameworkElement scope, Look look)
    {
        if (scope is Window window)
        {
            window.FontFamily = SmallText;
            TextOptions.SetTextFormattingMode(window, TextFormattingMode.Ideal);
            TextOptions.SetTextRenderingMode(window, SystemParameters.HighContrast
                ? TextRenderingMode.Auto : TextRenderingMode.Grayscale);
        }
        var dark = IsDark(look);
        Set("Ground", 0xff, DarkGround);
        Set("Frame", 0xf4, DarkFrame);
        Set("Ink", 0x17, DarkInk);
        Set("Muted", 0x8c, 0x94);
        Set("Faint", 0xd4, 0x52);
        Set("Hairline", 0xe8, 0x31);
        Set("FieldEdge", 0xe8, 0x2a);
        // The one-pixel stage stroke blends at 8% opacity over the page.
        // On the unthemed dark card this renders as #262626 at 1x.
        Set("PageEdgeInk", 0x17, 0xbc);
        Set("Wash", 0xef, DarkWash);
        Set("Hover", 0xf6, 0x25);
        Set("Tile", 0xee, 0x22);

        void Set(string key, byte light, byte dim)
        {
            var value = dark ? dim : light;
            var brush = new SolidColorBrush(Color.FromRgb(value, value, value));
            brush.Freeze();
            scope.Resources[key] = brush;
        }
        if (!SystemParameters.HighContrast)
            return;
        scope.Resources["Ground"] = SystemColors.WindowBrush;
        scope.Resources["Frame"] = SystemColors.WindowBrush;
        scope.Resources["Ink"] = SystemColors.WindowTextBrush;
        scope.Resources["Muted"] = SystemColors.WindowTextBrush;
        scope.Resources["Faint"] = SystemColors.WindowTextBrush;
        scope.Resources["Hairline"] = scope.Resources["FieldEdge"] = scope.Resources["PageEdgeInk"] = SystemColors.WindowTextBrush;
        scope.Resources["Wash"] = SystemColors.ControlBrush;
        scope.Resources["Hover"] = SystemColors.ControlBrush;
        scope.Resources["Tile"] = SystemColors.ControlBrush;
    }

    internal static void Use(FrameworkElement element, DependencyProperty property, string brush)
        => element.SetResourceReference(property, brush);

    internal static TextBlock Text(string text, string brush = "Ink", double size = 13)
    {
        var label = new TextBlock { Text = text, FontFamily = size >= 20 ? DisplayText : SmallText,
            FontSize = size, VerticalAlignment = VerticalAlignment.Center,
            TextTrimming = TextTrimming.CharacterEllipsis };
        Use(label, TextBlock.ForegroundProperty, brush);
        return label;
    }

    internal static TextBlock Icon(string glyph, string brush = "Muted", double size = 12)
    {
        var text = Text(glyph, brush, size);
        text.FontFamily = Symbols;
        text.HorizontalAlignment = HorizontalAlignment.Center;
        return text;
    }

    internal static Button Button(object content, string label, Action click, string? fill = null, bool close = false)
    {
        var button = new Button
        {
            FontFamily = SmallText, Content = content, MinHeight = 28, Padding = new Thickness(8, 2, 8, 2),
            BorderThickness = new Thickness(0), Background = Brushes.Transparent, BorderBrush = Brushes.Transparent,
            HorizontalContentAlignment = HorizontalAlignment.Center, ToolTip = label,
            Template = (close ? CloseButton : StandardButton).Value, Tag = new CornerRadius(8)
        };
        AutomationProperties.SetName(button, label);
        if (fill is not null) Use(button, Control.BackgroundProperty, fill);
        Use(button, Control.ForegroundProperty, "Ink");
        // A tab can hold its own close, speaker and blocked-popup buttons.
        // WPF bubbles their clicks through the row, which must not pick the tab as well.
        button.Click += (_, args) => { if (ReferenceEquals(args.OriginalSource, button)) click(); };
        return button;
    }

    internal static readonly Lazy<ControlTemplate> SidebarRow = new(() => ButtonTemplate(false, "RowHover", sidebar: true));
    internal static readonly Lazy<ControlTemplate> SidebarPin = new(() => ButtonTemplate(false, "PinHover", sidebar: true));
    internal static readonly Lazy<ControlTemplate> SidebarSelection = new(() => ButtonTemplate(false, null, sidebar: true));

    private static readonly Lazy<ControlTemplate> ActionTemplate = new(() => ButtonTemplate(false, sidebar: true, capsule: true));
    private static readonly Lazy<ControlTemplate> PrimaryTemplate = new(() => ButtonTemplate(false, null, sidebar: true, capsule: true));
    private static readonly Lazy<ControlTemplate> QuickIconTemplate = new(() => ButtonTemplate(false, "Wash", sidebar: true, capsule: true));

    // Settings.Pill is the compact outlined action used throughout Search.
    // The larger Welcome controls have their own typography and focus treatment.
    internal static Button ActionPill(string title, string name, Action click, bool filled = false)
    {
        var button = Button(Text(title), name, click);
        StyleActionPill(button, filled);
        return button;
    }

    internal static void StyleActionPill(Button button, bool filled = false)
    {
        button.Template = (filled ? PrimaryTemplate : ActionTemplate).Value;
        button.MinHeight = 0;
        button.Padding = new Thickness(10, 5, 10, 5);
        button.FontSize = 11.5;
        Use(button, Control.BackgroundProperty, filled ? "Ink" : "Ground");
        Use(button, Control.ForegroundProperty, filled ? "Ground" : "Ink");
        if (filled) button.BorderBrush = Brushes.Transparent;
        else Use(button, Control.BorderBrushProperty, "Hairline");
        if (button.Content is TextBlock label)
        {
            label.FontSize = 11.5;
            if (filled) Use(label, TextBlock.ForegroundProperty, "Ground");
        }
    }

    internal static Button Quick(object content, string name, Action click, bool icon = false)
    {
        var button = Button(content, name, click, icon ? null : "Wash");
        button.Template = (icon ? QuickIconTemplate : ActionTemplate).Value;
        button.MinHeight = 0;
        button.FontSize = 11.5;
        button.Padding = icon ? new Thickness(0) : new Thickness(8, 4, 8, 4);
        if (icon) { button.Width = 24; button.Height = 22; }
        return button;
    }

    internal static Button Pill(string title, Action run, bool filled = false)
    {
        var label = Text(title, filled ? "Ground" : "Ink");
        label.FontFamily = SmallText;
        label.TextWrapping = TextWrapping.Wrap;
        label.TextTrimming = TextTrimming.None;
        label.FontWeight = FontWeights.Medium;
        var button = Button(label, title, run, filled ? "Ink" : "Wash");
        button.HorizontalAlignment = HorizontalAlignment.Left;
        button.Padding = new Thickness(16, 0, 16, 0);
        button.Height = 34;
        button.Tag = new CornerRadius(button.Height / 2);
        button.SetResourceReference(FrameworkElement.FocusVisualStyleProperty, SystemParameters.FocusVisualStyleKey);
        button.Template = (filled ? FilledPill : QuietPill).Value;
        return button;
    }

    internal static readonly Lazy<ControlTemplate> FilledPill = new(() => ButtonTemplate(false, null, sidebar: true, pill: true));
    internal static readonly Lazy<ControlTemplate> QuietPill = new(() => ButtonTemplate(false, "Hover", sidebar: true, pill: true));

    private static readonly DependencyProperty HighlightProperty = DependencyProperty.RegisterAttached(
        "Highlight", typeof(double), typeof(Design), new PropertyMetadata(0d, (sender, args) =>
        {
            var wash = (Border)sender;
            var from = wash.Opacity;
            wash.Opacity = (double)args.NewValue;
            wash.BeginAnimation(UIElement.OpacityProperty, wash.IsVisible && MotionAllowed && !SystemParameters.HighContrast
                ? AddressMotion.Tween(from, (double)args.NewValue) : null);
        }));

    internal static ControlTemplate ButtonTemplate(bool close, string? hoverKey = "Hover", bool sidebar = false, bool pill = false, bool capsule = false, bool dimDisabled = true)
    {
        FrameworkElementFactory Shape(string name)
        {
            var part = new FrameworkElementFactory(capsule ? typeof(CapsuleBorder) : typeof(Border), name);
            if (!capsule)
                part.SetBinding(Border.CornerRadiusProperty, new Binding(nameof(FrameworkElement.Tag)) { RelativeSource = RelativeSource.TemplatedParent });
            return part;
        }

        var border = Shape("Surface");
        border.SetBinding(Border.BackgroundProperty, new Binding(nameof(Control.Background)) { RelativeSource = RelativeSource.TemplatedParent });
        // Draw the edge over the fill. A transparent WPF border otherwise takes
        // a point from every side, opening six-point seams between four-point tiles.
        var edge = sidebar ? Shape("Edge") : border;
        edge.SetValue(Border.BorderThicknessProperty, new Thickness(1));
        edge.SetBinding(Border.BorderBrushProperty, new Binding(nameof(Control.BorderBrush)) { RelativeSource = RelativeSource.TemplatedParent });
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter), "Label");
        presenter.SetBinding(FrameworkElement.MarginProperty, new Binding(nameof(Control.Padding)) { RelativeSource = RelativeSource.TemplatedParent });
        presenter.SetBinding(FrameworkElement.HorizontalAlignmentProperty, new Binding(nameof(Control.HorizontalContentAlignment)) { RelativeSource = RelativeSource.TemplatedParent });
        presenter.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        var root = sidebar ? new FrameworkElementFactory(typeof(Grid)) : border;
        var layers = sidebar ? root : new FrameworkElementFactory(typeof(Grid));
        if (sidebar)
        {
            // The selected background moves independently of the row hit area.
            root.SetValue(Panel.BackgroundProperty, Brushes.Transparent);
            border.SetValue(UIElement.IsHitTestVisibleProperty, false);
            edge.SetValue(UIElement.IsHitTestVisibleProperty, false);
            layers.AppendChild(border);
        }
        else border.AppendChild(layers);

        var template = new ControlTemplate(typeof(Button)) { VisualTree = root };
        var wash = Shape("HoverFill");
        wash.SetValue(UIElement.IsHitTestVisibleProperty, false);
        wash.SetValue(UIElement.OpacityProperty, 0d);
        if (close) wash.SetValue(Border.BackgroundProperty, Brushes.IndianRed);
        else wash.SetResourceReference(Border.BackgroundProperty, hoverKey ?? "Ground");
        layers.AppendChild(wash);
        if (sidebar) layers.AppendChild(edge);
        layers.AppendChild(presenter);

        // Animate a separate wash to preserve dynamic brushes (including image
        // brushes on pins), without resizing or replacing the content.
        var hover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
        hover.Setters.Add(new Setter(HighlightProperty, hoverKey == null ? .10 : 1d, "HoverFill"));
        template.Triggers.Add(hover);
        var press = new Trigger { Property = ButtonBase.IsPressedProperty, Value = true };
        press.Setters.Add(new Setter(HighlightProperty, .68, "HoverFill"));
        press.Setters.Add(new Setter(UIElement.OpacityProperty, .72, "Label"));
        template.Triggers.Add(press);
        // WPF's focus adorner follows keyboard navigation. IsKeyboardFocused
        // is also true after a mouse click and leaves a rim on the last button.
        if (!dimDisabled) return template;
        var disabled = new Trigger { Property = UIElement.IsEnabledProperty, Value = false };
        disabled.Setters.Add(capsule
            ? new Setter(UIElement.OpacityProperty, .45)
            : new Setter(UIElement.OpacityProperty, pill ? .55 : .45, "Surface"));
        template.Triggers.Add(disabled);
        return template;
    }

    // Keep WPF's text host (caret, composition, selection and scrolling) but
    // remove the square system border and its blue hover/focus overlays.
    private static readonly Lazy<ControlTemplate> Field = new(() =>
        (ControlTemplate)System.Windows.Markup.XamlReader.Parse("""
        <ControlTemplate TargetType="TextBox"
          xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
          xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
          <Border x:Name="Field" CornerRadius="7" Background="{TemplateBinding Background}"
            BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
            <ScrollViewer x:Name="PART_ContentHost" Focusable="False"
              Padding="{TemplateBinding Padding}" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" />
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True">
              <Setter TargetName="Field" Property="BorderBrush" Value="{DynamicResource Faint}" />
            </Trigger>
            <Trigger Property="IsEnabled" Value="False">
              <Setter TargetName="Field" Property="Opacity" Value=".55" />
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
        """));

    internal static TextBox Entry(string label, string value = "")
    {
        var box = new TextBox
        {
            FontFamily = SmallText, Text = value, MinHeight = 28, Padding = new Thickness(7, 4, 7, 4),
            VerticalContentAlignment = VerticalAlignment.Center,
            BorderThickness = new Thickness(1), FontSize = 13
        };
        if (!SystemParameters.HighContrast) box.Template = Field.Value;
        AutomationProperties.SetName(box, label);
        Use(box, Control.ForegroundProperty, "Ink");
        Use(box, Control.BackgroundProperty, "Ground");
        Use(box, Control.BorderBrushProperty, "Hairline");
        Use(box, TextBox.CaretBrushProperty, "Ink");
        return box;
    }

    // Sample the response and damping used by Motion.settle and Motion.glide.
    // The base value is always the destination, even if an animation is interrupted.
    internal static void Slide(TranslateTransform offset, DependencyProperty axis, double destination,
        bool glide = false, bool animate = true)
    {
        var from = (double)offset.GetValue(axis);
        offset.BeginAnimation(axis, null);
        offset.SetValue(axis, destination);
        if (animate) offset.BeginAnimation(axis, Settle(from, destination, glide));
    }

    internal static bool MotionAllowed => SystemParameters.ClientAreaAnimation &&
        Application.Current is not App { Prefs.InstantMotion: true };

    internal static DoubleAnimationBase? Settle(double from, double destination, bool glide = false, bool? energySaver = null)
    {
        if (Math.Abs(destination - from) < .01 || !MotionAllowed) return null;
        // An unplugged laptop can still run at full power. Read the actual
        // saver flag at the start of each transition, just as idle sleep does.
        if (Application.Current is App { Prefs.SavePower: true } && (energySaver ?? SleepResources.Saving))
        {
            return new DoubleAnimation(from, destination, TimeSpan.FromSeconds(.16))
            {
                EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }, FillBehavior = FillBehavior.Stop
            };
        }
        var response = glide ? .34 : .30;
        var damping = glide ? .82 : .86;
        var omega = Math.Tau / response;
        var frequency = omega * Math.Sqrt(1 - damping * damping);
        var animation = new DoubleAnimationUsingKeyFrames { FillBehavior = FillBehavior.Stop };
        for (var frame = 0; frame <= 60; frame++)
        {
            double t = frame / 120.0;
            var x = Math.Exp(-damping * omega * t) *
                (Math.Cos(frequency * t) + damping * omega / frequency * Math.Sin(frequency * t));
            animation.KeyFrames.Add(new LinearDoubleKeyFrame(destination + (from - destination) * x,
                KeyTime.FromTimeSpan(TimeSpan.FromSeconds(t))));
        }
        return animation;
    }

    internal static Border Segmented(string name, string first, string second, bool useSecond, Action<bool> choose) =>
        Segmented(name, [first, second], useSecond ? 1 : 0, index => choose(index == 1));

    internal static Border Segmented(string name, IReadOnlyList<string> options, int selected, Action<int> choose)
    {
        var offset = new TranslateTransform();
        var chosen = new Border
        {
            IsHitTestVisible = false, CornerRadius = new CornerRadius(7), HorizontalAlignment = HorizontalAlignment.Left,
            RenderTransform = offset, Width = 0, Effect = SystemParameters.HighContrast ? null :
                new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 3, ShadowDepth = 1, Direction = 270, Opacity = .08 }
        };
        Use(chosen, Border.BackgroundProperty, "Ground");
        var choices = new StackPanel { Orientation = Orientation.Horizontal };
        var body = new Grid();
        body.Children.Add(chosen);
        body.Children.Add(choices);
        var track = new Border { Child = body, CornerRadius = new CornerRadius(9), Padding = new Thickness(2) };
        AutomationProperties.SetName(track, name);
        Use(track, Border.BackgroundProperty, "Wash");
        for (var i = 0; i < options.Count; i++)
        {
            var index = i;
            var option = Option(options[i], i);
            if (i > 0) option.Margin = new Thickness(2, 0, 0, 0);
            choices.Children.Add(option);
            option.Checked += (_, _) => Select(index);
        }
        choices.Loaded += (_, _) => Place(false);
        choices.SizeChanged += (_, _) => Place(false);
        return track;

        RadioButton Option(string title, int value)
        {
            var label = Text(title, value == selected ? "Ink" : "Muted", 11.5);
            label.FontFamily = SmallText;
            label.LineHeight = 14;
            label.LineStackingStrategy = LineStackingStrategy.BlockLineHeight;
            label.TextAlignment = TextAlignment.Center;
            // Reserve the selected weight so the strip stays still during the slide.
            label.FontWeight = FontWeights.Medium;
            label.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            label.MinWidth = Math.Ceiling(label.DesiredSize.Width) + 2;
            label.FontWeight = value == selected ? FontWeights.Medium : FontWeights.Regular;
            var surface = new FrameworkElementFactory(typeof(Border));
            surface.SetValue(Border.PaddingProperty, new Thickness(10, 5, 10, 5));
            surface.SetValue(Border.BackgroundProperty, Brushes.Transparent);
            surface.AppendChild(new FrameworkElementFactory(typeof(ContentPresenter)));
            var button = new RadioButton
            {
                Content = label, IsChecked = value == selected,
                Template = new ControlTemplate(typeof(RadioButton)) { VisualTree = surface }
            };
            AutomationProperties.SetName(button, title);
            return button;
        }

        void Select(int value)
        {
            if (value == selected) return;
            selected = value;
            Place(true);
            choose(value);
        }

        void Place(bool animate)
        {
            var current = (RadioButton)choices.Children[selected];
            if (current.ActualWidth <= 0) return;
            foreach (var button in choices.Children.OfType<RadioButton>())
            {
                var label = (TextBlock)button.Content;
                Use(label, TextBlock.ForegroundProperty, button == current ? "Ink" : "Muted");
                label.FontWeight = button == current ? FontWeights.Medium : FontWeights.Regular;
            }
            var width = chosen.Width;
            chosen.Width = current.ActualWidth;
            chosen.BeginAnimation(FrameworkElement.WidthProperty, animate ? Settle(width, chosen.Width) : null);
            Slide(offset, TranslateTransform.XProperty, current.TranslatePoint(new Point(), choices).X, animate: animate);
        }
    }

    internal static CheckBox Tick(string title, bool on, double size = 12)
    {
        var label = Text(title, "Ink", size);
        label.Margin = new Thickness(7, 0, 0, 0);
        var mark = Text("✓", "Ground", 10);
        mark.FontWeight = FontWeights.Bold;
        mark.HorizontalAlignment = HorizontalAlignment.Center;
        var face = new Border
        {
            Width = 14, Height = 14, CornerRadius = new CornerRadius(4),
            BorderThickness = new Thickness(1), Child = mark
        };
        var line = new StackPanel { Orientation = Orientation.Horizontal, Children = { face, label } };
        var check = new CheckBox
        {
            Content = line, IsChecked = on,
            Template = new ControlTemplate(typeof(CheckBox)) { VisualTree = new FrameworkElementFactory(typeof(ContentPresenter)) }
        };
        AutomationProperties.SetName(check, title);
        check.Checked += (_, _) => Paint();
        check.Unchecked += (_, _) => Paint();
        check.IsEnabledChanged += (_, _) => Paint();
        Paint();
        return check;

        void Paint()
        {
            var selected = check.IsChecked == true;
            Use(face, Border.BackgroundProperty, selected ? "Ink" : "Ground");
            Use(face, Border.BorderBrushProperty, selected ? "Ink" : "Faint");
            mark.Visibility = selected ? Visibility.Visible : Visibility.Hidden;
            line.Opacity = check.IsEnabled ? 1 : .55;
        }
    }

    internal static CheckBox Toggle(string label, bool isChecked)
    {
        var track = new FrameworkElementFactory(typeof(Border), "Track");
        track.SetValue(FrameworkElement.WidthProperty, 30.0);
        track.SetValue(FrameworkElement.HeightProperty, 18.0);
        track.SetValue(Border.CornerRadiusProperty, new CornerRadius(9));
        track.SetResourceReference(Border.BackgroundProperty, "Faint");
        var knob = new FrameworkElementFactory(typeof(Border), "Knob");
        knob.SetValue(FrameworkElement.WidthProperty, 14.0);
        knob.SetValue(FrameworkElement.HeightProperty, 14.0);
        knob.SetValue(FrameworkElement.MarginProperty, new Thickness(2));
        knob.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Left);
        knob.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        knob.SetValue(Border.CornerRadiusProperty, new CornerRadius(7));
        knob.SetResourceReference(Border.BackgroundProperty, "Ground");
        if (!SystemParameters.HighContrast)
            knob.SetValue(UIElement.EffectProperty, new System.Windows.Media.Effects.DropShadowEffect
            {
                Color = Colors.Black, Opacity = .18, Direction = 270, BlurRadius = 1.5, ShadowDepth = 1
            });
        track.AppendChild(knob);
        var template = new ControlTemplate(typeof(CheckBox)) { VisualTree = track };
        var active = new Trigger { Property = System.Windows.Controls.Primitives.ToggleButton.IsCheckedProperty, Value = true };
        active.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("Ink"), "Track"));
        template.Triggers.Add(active);
        var disabled = new Trigger { Property = UIElement.IsEnabledProperty, Value = false };
        disabled.Setters.Add(new Setter(UIElement.OpacityProperty, .45, "Track"));
        template.Triggers.Add(disabled);
        var toggle = new CheckBox { Template = template, IsChecked = isChecked, VerticalAlignment = VerticalAlignment.Center, ToolTip = label };
        var transform = new TranslateTransform(isChecked ? 12 : 0, 0);
        toggle.Loaded += (_, _) =>
        {
            if (template.FindName("Knob", toggle) is Border thumb) thumb.RenderTransform = transform;
            Move(false);
        };
        toggle.Checked += (_, _) => Move(toggle.IsLoaded);
        toggle.Unchecked += (_, _) => Move(toggle.IsLoaded);
        void Move(bool animate) => Slide(transform, TranslateTransform.XProperty,
            toggle.IsChecked == true ? 12 : 0, animate: animate);
        AutomationProperties.SetName(toggle, label);
        return toggle;
    }

    internal static Border Line()
    {
        var line = new Border { Height = 1, Margin = new Thickness(3, 5, 3, 5) };
        Use(line, Border.BackgroundProperty, "Hairline");
        return line;
    }

    internal static BitmapImage? ImageFile(string file)
    {
        try
        {
            if (!File.Exists(file)) return null;
            var image = new BitmapImage();
            using var stream = File.OpenRead(file);
            image.BeginInit();
            image.StreamSource = stream;
            image.CacheOption = BitmapCacheOption.OnLoad;
            image.EndInit();
            image.Freeze();
            return image;
        }
        catch (Exception error) when (error is IOException or NotSupportedException or ArgumentException)
        {
            return null;
        }
    }

    internal static ContextMenu Menu(IEnumerable<(string Name, Action? Run)> items)
    {
        var menu = SearchMenu.Create();
        foreach (var (name, run) in items)
        {
            if (run is null)
            {
                menu.Items.Add(new Separator());
                continue;
            }
            var item = new MenuItem { Header = name };
            item.Click += (_, _) => run();
            menu.Items.Add(item);
        }
        return menu;
    }

    internal static void ShowMenu(FrameworkElement anchor, ContextMenu menu, PlacementMode placement = PlacementMode.Bottom)
    {
        menu.PlacementTarget = anchor;
        menu.Placement = placement;
        SearchMenu.Apply(menu, anchor);
        menu.IsOpen = true;
    }
}
