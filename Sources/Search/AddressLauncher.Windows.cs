using System.Globalization;
using System.Text;
using System.Windows.Automation;
using System.Windows.Data;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private Action? releaseInlineAddress;

    private Button MakeRestingAddress(bool inColumn = false, double height = AddressLine.Height, Tab? pane = null)
    {
        var line = new RestingAddressButton(this, inColumn, height, pane);
        if (pane == null) addressAnchor = line;
        return line;
    }

    private static void RefreshRestingAddress(Button field)
    {
        if (field is RestingAddressButton line) line.Refresh();
    }

    private sealed class RestingAddressButton : Button
    {
        private static readonly ControlTemplate LineTemplate = MakeTemplate();
        private readonly BrowserWindow owner;
        private readonly Tab? pane;
        private readonly bool inColumn;
        private readonly Grid labelRoom = new();
        private readonly DockPanel labelGroup = new();
        private readonly AddressLabel label = new();
        private readonly Button link;
        private readonly Button settings;
        private readonly Border fill = new() { IsHitTestVisible = false };
        private readonly TranslateTransform shift = new();
        private bool siteOnly;
        private bool web;
        private bool pill;
        private bool copied;
        private int copies;
        private string address = "";
        private Point? dragFrom;
        private Tab? Target => pane ?? owner.peek?.Tab ?? owner.Active;

        internal RestingAddressButton(BrowserWindow owner, bool inColumn, double height, Tab? pane)
        {
            this.owner = owner;
            this.inColumn = inColumn;
            this.pane = pane;
            Template = LineTemplate;
            Height = height;
            VerticalAlignment = VerticalAlignment.Center;
            HorizontalContentAlignment = HorizontalAlignment.Stretch;
            ToolTip = "Address (Ctrl+L)";
            AutomationProperties.SetName(this, "Address (Ctrl+L)");
            AutomationProperties.SetAutomationId(this, "AddressLine");
            Click += (_, args) =>
            {
                if (!ReferenceEquals(args.Source, this)) return;
                if (pane != null) owner.FocusPane(pane);
                owner.FocusAddress(owner.Prefs.FloatingAddressOnClick);
            };

            var content = new Grid();
            Design.Use(fill, Border.BackgroundProperty, "Hover");
            content.Children.Add(fill);
            var line = new DockPanel { Margin = new Thickness(10, 0, 4, 0) };
            content.Children.Add(line);
            settings = IconButton("sliders", "Site Settings", () =>
            {
                if (pane != null) owner.FocusPane(pane);
                owner.ShowSiteCard(pane == null ? this : owner.PaneAddressAnchor ?? this, !inColumn);
            });
            settings.Margin = new Thickness(6, 0, 0, 0);
            DockPanel.SetDock(settings, Dock.Right);
            line.Children.Add(settings);
            link = IconButton("link", "Copy Address", Copy);
            labelGroup.Children.Add(label);
            labelGroup.RenderTransform = shift;
            labelRoom.ClipToBounds = true;
            labelRoom.Children.Add(labelGroup);
            line.Children.Add(labelRoom);
            Content = content;
            MouseEnter += (_, _) => Paint();
            MouseLeave += (_, _) => Paint();
            IsKeyboardFocusWithinChanged += (_, _) => Paint();
            LayoutUpdated += (_, _) => Centre();
            label.PreviewMouseLeftButtonDown += (_, e) => dragFrom = web ? e.GetPosition(this) : null;
            PreviewMouseLeftButtonUp += (_, _) => dragFrom = null;
            PreviewMouseMove += StartDrag;
            Refresh();
        }

        internal void Refresh()
        {
            address = Target?.Url ?? Address.Blank;
            web = Uri.TryCreate(address, UriKind.Absolute, out var url) && url.Scheme is "http" or "https";
            siteOnly = web && !owner.Prefs.ShowFullAddress;
            var usePill = AddressLine.Look(siteOnly, owner.Prefs.ArcSidebar, inColumn) == AddressLine.Style.Pill;
            var shown = url != null && address != Address.Blank ? Address.Displayed(url, siteOnly) : "";
            label.SetText(shown.Length == 0 ? "Search or enter address" : shown, siteOnly);
            AutomationProperties.SetHelpText(this, shown.Length == 0 ? "Search or enter address" : shown);
            label.FontSize = siteOnly ? 13 : 12;
            label.FontWeight = siteOnly ? FontWeights.Medium : FontWeights.Normal;
            Design.Use(label, Control.ForegroundProperty, shown.Length == 0 ? "Faint" :
                siteOnly || owner.Prefs.HighContrastTabs ? "Ink" : "Muted");
            settings.Visibility = web ? Visibility.Visible : Visibility.Collapsed;
            ((DockPanel)labelRoom.Parent).Margin = new Thickness(10, 0, web ? 4 : 10, 0);
            SetLinkPosition(usePill);
            pill = usePill;
            fill.CornerRadius = new CornerRadius(pill ? 10 : 9);
            labelGroup.HorizontalAlignment = siteOnly && !pill ? HorizontalAlignment.Center : HorizontalAlignment.Stretch;
            if (!pill && (copied || Equals(link.ToolTip, "Copied"))) ResetCopy();
            Paint();
        }

        private void SetLinkPosition(bool trailing)
        {
            var dock = (DockPanel)labelRoom.Parent;
            link.Margin = trailing ? new Thickness(6, 0, 0, 0) : new Thickness(0, 0, 2, 0);
            if (trailing && link.Parent != dock)
            {
                labelGroup.Children.Remove(link);
                DockPanel.SetDock(link, Dock.Right);
                dock.Children.Insert(1, link);
            }
            else if (!trailing && link.Parent != labelGroup)
            {
                dock.Children.Remove(link);
                DockPanel.SetDock(link, Dock.Left);
                labelGroup.Children.Insert(0, link);
            }
        }

        private void Centre()
        {
            var offset = 0d;
            if (siteOnly && !pill && !inColumn && pane == null && labelRoom.IsDescendantOf(owner.root))
            {
                var room = labelRoom.ActualWidth;
                var x = labelRoom.TranslatePoint(new Point(room / 2, 0), owner.root).X;
                offset = AddressLine.CentreShift(room, labelGroup.ActualWidth, owner.root.ActualWidth / 2 - x);
            }
            if (shift.X != offset) shift.X = offset;
        }

        private void Paint()
        {
            var pointed = IsMouseOver || IsKeyboardFocusWithin;
            var opacity = siteOnly && !pointed ? pill ? .6 : 0 : 1;
            if (SystemParameters.HighContrast && opacity > 0) opacity = 1;
            var keepLink = pill && siteOnly && !pointed && !copied;
            link.Visibility = siteOnly && !keepLink ? Visibility.Visible : Visibility.Collapsed;
            link.IsHitTestVisible = !keepLink;
            link.Focusable = !keepLink;
            link.IsTabStop = !keepLink;
            AddressMotion.Fade(fill, opacity, owner.Prefs);
            AddressMotion.Fade(settings, !pill || pointed || SystemParameters.HighContrast ? 1 : .5, owner.Prefs);
            AddressMotion.Fade(link, keepLink ? 0 : 1, owner.Prefs);
        }

        private async void Copy()
        {
            owner.CopyAddress(address);
            if (!pill) return;
            var revision = ++copies;
            copied = true;
            SetLinkIcon("check", "Copied");
            Paint();
            await Task.Delay(TimeSpan.FromSeconds(1.2));
            if (revision == copies) ResetCopy();
        }

        private void ResetCopy()
        {
            copied = false;
            SetLinkIcon("link", "Copy Address");
            Paint();
        }

        private void SetLinkIcon(string glyph, string title)
        {
            link.Content = AddressMotion.Glyph(glyph, 11);
            link.ToolTip = title;
            AutomationProperties.SetName(link, title);
        }

        private void StartDrag(object sender, MouseEventArgs e)
        {
            if (dragFrom is not { } start || e.LeftButton != MouseButtonState.Pressed || !web) return;
            var at = e.GetPosition(this);
            if (Math.Abs(at.X - start.X) < SystemParameters.MinimumHorizontalDragDistance &&
                Math.Abs(at.Y - start.Y) < SystemParameters.MinimumVerticalDragDistance) return;
            dragFrom = null;
            ReleaseMouseCapture();
            var url = Address.WithoutCredentials(new Uri(address)).AbsoluteUri;
            var data = new DataObject(DataFormats.UnicodeText, url);
            using var internetShortcut = new MemoryStream(Encoding.Unicode.GetBytes(url + "\0"), writable: false);
            data.SetData("UniformResourceLocatorW", internetShortcut);
            DragDrop.DoDragDrop(this, data, DragDropEffects.Copy | DragDropEffects.Link);
        }

        private static Button IconButton(string glyph, string title, Action run)
        {
            var button = Design.Button(AddressMotion.Glyph(glyph, 11), title, run);
            button.Height = button.Width = 22;
            button.MinHeight = 0;
            button.Padding = new Thickness(0);
            button.VerticalAlignment = VerticalAlignment.Center;
            return button;
        }

        private static ControlTemplate MakeTemplate()
        {
            var border = new FrameworkElementFactory(typeof(Border), "AddressSurface");
            border.SetValue(Border.BackgroundProperty, Brushes.Transparent);
            border.SetValue(Border.CornerRadiusProperty, new CornerRadius(9));
            var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
            presenter.SetBinding(ContentPresenter.ContentProperty,
                new Binding(nameof(Content)) { RelativeSource = RelativeSource.TemplatedParent });
            border.AppendChild(presenter);
            return new ControlTemplate(typeof(Button)) { VisualTree = border };
        }
    }

    private sealed class AddressLabel : Control
    {
        private string words = "";
        private bool trimHead;

        internal AddressLabel()
        {
            Focusable = false;
            FlowDirection = FlowDirection.LeftToRight;
            ClipToBounds = true;
            AutomationProperties.SetAutomationId(this, "AddressLineLabel");
        }

        internal void SetText(string text, bool head)
        {
            if (text == words && head == trimHead) return;
            words = text;
            trimHead = head;
            AutomationProperties.SetName(this, text);
            InvalidateMeasure();
            InvalidateVisual();
        }

        private FormattedText Format(string text) => new(
            text.All(char.IsAscii) ? text : "\u200e" + text,
            CultureInfo.CurrentUICulture, FlowDirection.LeftToRight,
            new Typeface(FontFamily, FontStyle, FontWeight, FontStretch), FontSize, Foreground,
            VisualTreeHelper.GetDpi(this).PixelsPerDip);

        protected override Size MeasureOverride(Size availableSize)
        {
            var text = Format(words);
            return new Size(Math.Min(availableSize.Width, text.WidthIncludingTrailingWhitespace), text.Height);
        }

        protected override void OnRender(DrawingContext drawing)
        {
            if (ActualWidth <= 0 || Foreground == null) return;
            drawing.DrawRectangle(Brushes.Transparent, null, new Rect(RenderSize));
            var text = Format(words);
            if (text.WidthIncludingTrailingWhitespace > ActualWidth)
                text = Format(AddressLine.Truncate(words, trimHead, ActualWidth, value => Format(value).WidthIncludingTrailingWhitespace));
            drawing.DrawText(text, new Point(0, (ActualHeight - text.Height) / 2));
        }
    }

    private void ShowInlineAddress(FrameworkElement anchor, TextBox input, StackPanel suggestions)
    {
        CloseExtensionPopup();
        overlay.Children.Clear();
        overlay.MouseDown -= OutsideCard;
        overlay.Background = null;
        overlay.Visibility = Visibility.Visible;

        input.MinHeight = 0;
        input.FontSize = 12;
        input.Padding = new Thickness(10, 0, 10, 0);
        var field = new Border
        {
            CornerRadius = new CornerRadius(9), HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Top, Child = input
        };
        Design.Use(field, Border.BackgroundProperty, "Hover");
        AutomationProperties.SetAutomationId(field, "InlineAddressField");
        var list = suggestions.Children.OfType<ListBox>().FirstOrDefault();
        if (list?.Items.Count == 0) list.Visibility = Visibility.Collapsed;
        var popup = AddressMotion.Card(suggestions, 5, 18, .07, 6);
        popup.HorizontalAlignment = HorizontalAlignment.Left;
        popup.VerticalAlignment = VerticalAlignment.Top;
        AutomationProperties.SetAutomationId(popup, "InlineAddressSuggestions");
        var style = new Style(typeof(Border));
        var empty = new MultiDataTrigger();
        foreach (UIElement element in suggestions.Children)
            empty.Conditions.Add(new System.Windows.Condition(new Binding(nameof(Visibility)) { Source = element }, Visibility.Collapsed));
        empty.Setters.Add(new Setter(VisibilityProperty, Visibility.Collapsed));
        style.Triggers.Add(empty);
        popup.Style = style;
        popup.IsVisibleChanged += (_, _) =>
        {
            if (popup.IsVisible) AddressMotion.Appear(popup, Prefs);
        };
        overlay.Children.Add(field);
        overlay.Children.Add(popup);

        var rest = anchor as RestingAddressButton;
        if (rest != null) rest.Opacity = 0;
        void Place(object? sender, EventArgs e)
        {
            if (!anchor.IsDescendantOf(root)) return;
            var at = anchor.TranslatePoint(new Point(), root);
            field.Width = popup.Width = Math.Max(0, anchor.ActualWidth);
            field.Height = anchor.ActualHeight;
            field.Margin = new Thickness(at.X, at.Y, 0, 0);
            var below = at.Y + field.Height + AddressLine.SuggestionGap;
            popup.Margin = new Thickness(at.X, below, 0, 0);
            popup.MaxHeight = Math.Max(0, root.ActualHeight - below - 6);
            if (list != null)
                list.MaxHeight = Math.Max(0, Math.Min(330, popup.MaxHeight - 12 -
                    (siteButton is { Visibility: Visibility.Visible } ? siteButton.ActualHeight : 0)));
            if (anchor.TryFindResource("Hover") is Brush fill) field.Background = fill;
            if (anchor.TryFindResource("Ink") is Brush ink) input.Foreground = input.CaretBrush = ink;
        }
        MouseButtonEventHandler outside = (_, args) =>
        {
            if (args.ChangedButton is not (MouseButton.Left or MouseButton.Right) ||
                field.IsMouseOver || popup.IsMouseOver) return;
            DismissOverlay();
        };
        var down = Mouse.PreviewMouseDownEvent;
        AddHandler(down, outside, handledEventsToo: true);
        anchor.LayoutUpdated += Place;
        Place(null, EventArgs.Empty);
        releaseInlineAddress = () =>
        {
            RemoveHandler(down, outside);
            anchor.LayoutUpdated -= Place;
            if (rest != null) rest.ClearValue(OpacityProperty);
        };
    }

    private void DismissInlineAddress()
    {
        releaseInlineAddress?.Invoke();
        releaseInlineAddress = null;
    }
}

internal static class AddressMotion
{
    internal static bool Animates(Preferences prefs) => !prefs.InstantMotion && SystemParameters.ClientAreaAnimation;

    internal static void Fade(UIElement element, double opacity, Preferences prefs)
    {
        if (element.ReadLocalValue(UIElement.OpacityProperty) is double current && current == opacity) return;
        var before = element.Opacity;
        element.Opacity = opacity;
        if (element is FrameworkElement { IsLoaded: true } && Animates(prefs))
            element.BeginAnimation(UIElement.OpacityProperty, Tween(before, opacity));
        else element.BeginAnimation(UIElement.OpacityProperty, null);
    }

    internal static void Appear(FrameworkElement element, Preferences prefs)
    {
        if (!Animates(prefs)) return;
        var scale = new ScaleTransform(1, 1);
        element.RenderTransformOrigin = new Point(.5, 0);
        element.RenderTransform = scale;
        element.BeginAnimation(UIElement.OpacityProperty, Tween(0, 1));
        scale.BeginAnimation(ScaleTransform.ScaleXProperty, Tween(.98, 1));
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, Tween(.98, 1));
    }

    internal static DoubleAnimation Tween(double from, double to) => new(from, to, TimeSpan.FromMilliseconds(150))
    {
        FillBehavior = FillBehavior.Stop,
        EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut }
    };

    internal static Border Card(FrameworkElement content, double padding, double blur, double shadow, double depth)
    {
        var card = new Border
        {
            Child = content, CornerRadius = new CornerRadius(14), Padding = new Thickness(padding),
            BorderThickness = new Thickness(1)
        };
        if (!SystemParameters.HighContrast)
            card.Effect = new DropShadowEffect { BlurRadius = blur, ShadowDepth = depth, Direction = 270, Opacity = shadow };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        return card;
    }

    internal static FrameworkElement Glyph(string glyph, double size)
    {
        var data = glyph switch
        {
            "link" => "M5,7 L7,5 M4.4,8.5 L3.7,9.2 A1.9,1.9 0 0 1 1,6.6 L3.3,4.3 A1.9,1.9 0 0 1 6,4.3 M7.6,3.5 L8.3,2.8 A1.9,1.9 0 0 1 11,5.4 L8.7,7.7 A1.9,1.9 0 0 1 6,7.7",
            "check" => "M2,6 L4.7,8.7 L10,3.2",
            "sliders" => "M1,2.5 H6 M8,2.5 H11 M6,1 V4 M1,6 H3 M5,6 H11 M5,4.5 V7.5 M1,9.5 H7 M9,9.5 H11 M7,8 V11",
            "search" => "M7.8,7.8 L11,11 M8.7,5 A3.7,3.7 0 1 1 1.3,5 A3.7,3.7 0 1 1 8.7,5 Z",
            "command" => "M4,4 H2.5 A1.5,1.5 0 1 1 4,2.5 V9.5 A1.5,1.5 0 1 1 2.5,8 H9.5 A1.5,1.5 0 1 1 8,9.5 V2.5 A1.5,1.5 0 1 1 9.5,4 H4",
            _ => throw new ArgumentOutOfRangeException(nameof(glyph))
        };
        var mark = new System.Windows.Shapes.Path
        {
            Data = Geometry.Parse(data), Width = size, Height = size, Stretch = Stretch.Uniform,
            StrokeThickness = 1, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
            StrokeLineJoin = PenLineJoin.Round, VerticalAlignment = VerticalAlignment.Center,
            HorizontalAlignment = HorizontalAlignment.Center, IsHitTestVisible = false
        };
        Design.Use(mark, System.Windows.Shapes.Shape.StrokeProperty, "Muted");
        return mark;
    }
}
