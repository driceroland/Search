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

    private Uri? RestAddress(Tab? tab)
    {
        if (tab == null) return null;
        var page = peek?.Tab == tab ? peek : web.GetValueOrDefault(tab.Id);
        if (page != null) return page.Source;
        return Uri.TryCreate(tab.Url, UriKind.Absolute, out var saved) ? saved : null;
    }

    private sealed class RestingAddressButton : Button
    {
        private static readonly ControlTemplate LineTemplate = MakeTemplate();
        private readonly BrowserWindow owner;
        private readonly Tab? pane;
        private readonly bool inColumn;
        private readonly Grid labelRoom = new();
        private readonly DockPanel labelGroup = new();
        private readonly AtRestLabel label = new("AddressLineLabel");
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
            var url = owner.RestAddress(Target);
            address = url == null ? Address.Blank : Address.WithoutCredentials(url).AbsoluteUri;
            web = url?.Scheme is "http" or "https";
            siteOnly = web && !owner.Prefs.ShowFullAddress;
            var usePill = AddressLine.Look(siteOnly, owner.Prefs.ArcSidebar, inColumn) == AddressLine.Style.Pill;
            var rest = AtRest.Of(url);
            var shown = url != null && address != Address.Blank ? Address.Displayed(url, siteOnly) : "";
            label.FontSize = siteOnly ? 13 : 12;
            Design.Use(label, Control.ForegroundProperty, shown.Length == 0 ? "Faint" :
                siteOnly || rest?.Warns == true || owner.Prefs.HighContrastTabs ? "Ink" : "Muted");
            label.SetText(shown.Length == 0 ? "Search or enter address" : shown, rest);
            AutomationProperties.SetHelpText(this, AutomationProperties.GetName(label));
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
            var opacity = pointed ? 1 : siteOnly ? pill ? .6 : 0 : .65;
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

    private void PaintAddressSite()
    {
        if (siteButton == null || siteBadge == null) return;
        siteButton.Visibility = siteOffer != null ? Visibility.Visible : Visibility.Collapsed;
        if (siteOffer is { } offered)
        {
            var prompt = "Search " + offered.Name;
            siteButton.Content = OfferWords(prompt, "", AddressMark(OfferKind.Search, offered.Url("x")?.AbsoluteUri), "Tab", true);
            AutomationProperties.SetName(siteButton, prompt + ", press Tab");
        }
        siteBadge.Visibility = siteChip != null ? Visibility.Visible : Visibility.Collapsed;
        if (siteChip is { } locked)
        {
            var name = AddressRowText(locked.Name, "Ink", 13);
            name.FontWeight = FontWeights.Medium;
            var icon = AddressMark(OfferKind.Search, locked.Url("x")?.AbsoluteUri);
            icon.Margin = new Thickness(0, 0, 6, 0);
            DockPanel.SetDock(icon, Dock.Left);
            siteBadge.Content = new DockPanel { Children = { icon, name } };
            AutomationProperties.SetName(siteBadge, "Searching " + locked.Name + ", click to remove");
        }
        UpdateAddressPrompt();
    }

    private static readonly Lazy<ControlTemplate> AddressRowTemplate = new(() =>
    {
        var face = new FrameworkElementFactory(typeof(Border), "Surface");
        face.SetValue(Border.BackgroundProperty, Brushes.Transparent);
        face.SetValue(Border.CornerRadiusProperty, new CornerRadius(9));
        face.SetValue(Border.ClipToBoundsProperty, true);
        face.SetBinding(Border.PaddingProperty,
            new Binding(nameof(Padding)) { RelativeSource = RelativeSource.TemplatedParent });
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        face.AppendChild(presenter);
        var template = new ControlTemplate(typeof(ListBoxItem)) { VisualTree = face };
        State(IsMouseOverProperty, "Hover");
        var selected = State(ListBoxItem.IsSelectedProperty, "Wash");
        if (SystemParameters.HighContrast)
        {
            face.SetValue(Border.BorderThicknessProperty, new Thickness(1));
            selected.Setters.Add(new Setter(Border.BorderBrushProperty,
                new DynamicResourceExtension(SystemColors.WindowTextBrushKey), "Surface"));
        }
        return template;

        Trigger State(DependencyProperty property, string brush)
        {
            var trigger = new Trigger { Property = property, Value = true };
            trigger.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension(brush), "Surface"));
            template.Triggers.Add(trigger);
            return trigger;
        }
    });

    private ListBoxItem MakeOfferRow(Offer offer)
    {
        var isCommand = offer.Kind is OfferKind.Command or OfferKind.Blank or OfferKind.Extension;
        var line = OfferWords(offer.Label, isCommand ? "" : offer.Detail, AddressMark(offer.Kind, offer.Url),
            isCommand ? offer.Detail : "");
        var endMark = offer.Kind switch
        {
            OfferKind.Bookmark => "bookmark",
            OfferKind.Pin => "pin",
            _ => null
        };
        if (endMark != null)
        {
            var mark = endMark == "pin" ? AddressMotion.Glyph(endMark, 10) : Symbols.Draw(endMark, size: 10);
            mark.Margin = new Thickness(10, 0, 0, 0);
            mark.VerticalAlignment = VerticalAlignment.Center;
            DockPanel.SetDock(mark, Dock.Right);
            line.Children.Insert(line.Children.Count - 1, mark);
        }
        var row = new ListBoxItem
        {
            Tag = offer, Content = line, Template = AddressRowTemplate.Value, MinHeight = 34,
            Padding = new Thickness(12, 9, 12, 9), HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Focusable = false, IsTabStop = false
        };
        AutomationProperties.SetName(row, offer.Label);
        AutomationProperties.SetHelpText(row, offer.Detail);
        return row;
    }

    private FrameworkElement AddressMark(OfferKind kind, string? url)
    {
        var mark = new Grid { Width = 14, Height = 14, VerticalAlignment = VerticalAlignment.Center };
        Uri.TryCreate(url, UriKind.Absolute, out var link);
        var canUseIcon = kind is not (OfferKind.Searched or OfferKind.Command or OfferKind.Blank or OfferKind.Extension) &&
            Active?.Private != true && link is { Scheme: "http" or "https" };
        if (canUseIcon && (app.TileIcons.Cached(CurrentProfile, link!, Library) ??
            web.Values.FirstOrDefault(page => !page.Tab.Private && !page.IsPeek && page.Source == link && page.Favicon != null)?.Favicon) is { } cached)
            mark.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(3),
                Background = new ImageBrush(cached) { Stretch = Stretch.Uniform }
            });
        else if (kind is OfferKind.Search or OfferKind.Command)
            mark.Children.Add(AddressMotion.Glyph(kind == OfferKind.Search ? "search" : "command", 10));
        else if (kind is OfferKind.Blank or OfferKind.Extension or OfferKind.Searched)
        {
            var glyph = kind == OfferKind.Blank ? "return" : kind == OfferKind.Extension ?
                "puzzlepiece.extension" : "clock.arrow.circlepath";
            mark.Children.Add(kind == OfferKind.Extension ? Symbols.Draw(glyph, size: 10) : AddressMotion.Glyph(glyph, 10));
        }
        else
        {
            var host = Omnibox.WithoutWww(link?.Host ?? "");
            var letter = host.Length == 0 ? "•" : System.Globalization.StringInfo.GetNextTextElement(host).ToUpperInvariant();
            var initial = Design.Text(letter, "Muted", 9);
            initial.HorizontalAlignment = HorizontalAlignment.Center;
            initial.VerticalAlignment = VerticalAlignment.Center;
            var plate = new Border { CornerRadius = new CornerRadius(3), Child = initial };
            Design.Use(plate, Border.BackgroundProperty, "Tile");
            mark.Children.Add(plate);
        }
        mark.IsHitTestVisible = false;
        return mark;
    }

    private static DockPanel OfferWords(string lead, string detail, FrameworkElement mark, string key = "", bool keyBadge = false)
    {
        var line = new DockPanel { ClipToBounds = true };
        mark.Margin = new Thickness(0, 0, 10, 0);
        DockPanel.SetDock(mark, Dock.Left);
        line.Children.Add(mark);
        if (key.Length != 0)
        {
            var shortcut = AddressRowText(key, "Muted", keyBadge ? 11 : 12);
            var badge = new Border { Child = shortcut, Margin = new Thickness(10, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            if (keyBadge)
            {
                shortcut.FontWeight = FontWeights.Medium;
                badge.Height = 18;
                badge.CornerRadius = new CornerRadius(5);
                badge.BorderThickness = new Thickness(1);
                badge.Padding = new Thickness(6, 0, 6, 0);
                Design.Use(badge, Border.BorderBrushProperty, "Hairline");
            }
            DockPanel.SetDock(badge, Dock.Right);
            line.Children.Add(badge);
        }
        // Give the title first use of the space left by the glyph and shortcut.
        // A long secondary address then truncates independently.
        var words = new DockPanel { ClipToBounds = true };
        var title = AddressRowText(lead, "Ink", 13);
        DockPanel.SetDock(title, Dock.Left);
        words.Children.Add(title);
        if (detail.Length != 0)
        {
            var after = AddressRowText(detail, "Muted", 12);
            after.Margin = new Thickness(10, 0, 0, 0);
            words.Children.Add(after);
        }
        line.Children.Add(words);
        return line;
    }

    private static TextBlock AddressRowText(string text, string brush, double size)
    {
        var words = Design.Text(Address.Clean(text), brush, size);
        words.FontFamily = Design.SmallText;
        return words;
    }

    private Border MakeAddressSuggestions(StackPanel suggestions, bool inline)
    {
        var popup = AddressMotion.Card(suggestions, 5, 20, .07, 6);
        AutomationProperties.SetAutomationId(popup, inline ? "InlineAddressSuggestions" : "FloatingAddressSuggestions");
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
        return popup;
    }

    private void ShowFloatingAddress(StackPanel stack, TextBox input, DockPanel editor, Border suggestions)
    {
        var field = AddressMotion.Card(editor, 0, 24, .06, 8);
        Design.Use(field, Border.BorderBrushProperty, "FieldEdge");
        AddressMotion.HoverField(field);
        field.Padding = new Thickness(21, 0, 21, 0);
        field.Height = Omnibox.FieldHeight;
        addressSurface = field;
        AutomationProperties.SetAutomationId(field, "FloatingAddressField");
        suggestions.Margin = new Thickness(0, Omnibox.SuggestionGap, 0, 0);
        // Keep the glow independent of the editor so its pulse never scales text or the caret.
        if (!switchMode && !SystemParameters.HighContrast && HomeWall() == null)
            stack.Children.Add(new Grid { Children = { AddressMotion.FieldGlow(Prefs), field } });
        else stack.Children.Add(field);
        stack.Children.Add(suggestions);
        stack.HorizontalAlignment = HorizontalAlignment.Center;
        stack.VerticalAlignment = VerticalAlignment.Top;
        overlay.Background = Brushes.Transparent;
        overlay.Visibility = Visibility.Visible;
        overlay.MouseDown -= OutsideCard;
        overlay.MouseDown += OutsideCard;
        var cover = new Border { Opacity = .74, IsHitTestVisible = false };
        Design.Use(cover, Border.BackgroundProperty, "Ground");
        AutomationProperties.SetAutomationId(cover, "AddressPageCover");
        overlay.Children.Add(cover);
        overlay.Children.Add(stack);

        void PlaceField()
        {
            var width = overlay.ActualWidth;
            var height = overlay.ActualHeight;
            var column = !top && !barHidden && scene.ColumnDefinitions.Count == 3
                ? scene.ColumnDefinitions[Grid.GetColumn(sidebar)].ActualWidth : 0;
            var blank = Active?.Url == Address.Blank;
            var onWindow = Prefs.FieldOnWindow && !blank;
            var inset = onWindow && Omnibox.ClearsColumn(width, column) ? 0 : column;
            var left = Prefs.SidebarOnRight ? 0 : inset;
            var right = Prefs.SidebarOnRight ? inset : 0;
            var y = Omnibox.FieldTop(height, blank ? Prefs.NewTabFieldHigh : onWindow);
            var highBlank = blank && paneBorders.Count <= 1 && Prefs.NewTabFieldHigh;
            var pane = paneBorders.FirstOrDefault(item => Equals(item.Tag, Active?.Id));
            if ((blank || paneBorders.Count > 1 && !onWindow) &&
                pane?.Child is FrameworkElement { IsLoaded: true } activePane)
            {
                var at = activePane.TranslatePoint(new Point(), overlay);
                left = Math.Max(0, at.X);
                right = Math.Max(0, width - left - activePane.ActualWidth);
                y = Math.Max(0, at.Y + Omnibox.FieldTop(activePane.ActualHeight, highBlank));
            }
            stack.Width = Omnibox.Width(width - left - right);
            stack.Margin = new Thickness(left, y, right, 0);
            if (blank && !switchMode)
            {
                // The home editor shares the resting field's theme and geometry.
                field.Width = stack.Width;
                field.Margin = stack.Margin;
                TuneHomeCard(field, left, right);
                stack.Width = field.Width;
                stack.Margin = field.Margin;
                field.ClearValue(WidthProperty);
                field.Margin = new Thickness(0);
                field.ClearValue(MaxHeightProperty);
                input.MinHeight = 0;
                y = stack.Margin.Top;
            }
            if (blank && paneBorders.Count <= 1 && Prefs.FieldOnWindow)
            {
                var room = stack.Margin;
                var offset = Omnibox.WindowCentreOffset(width, room.Left, width - room.Left - room.Right, stack.Width);
                stack.Margin = new Thickness(room.Left + offset, room.Top, room.Right - offset, 0);
            }
            var scale = input.FontSize / Omnibox.FieldFontSize;
            field.Height = Omnibox.FieldHeight * scale;
            field.Padding = new Thickness(18 * scale, 0, 18 * scale, 0);
            if (addressOffers != null)
                addressOffers.MaxHeight = Math.Clamp(height - y - field.Height - Omnibox.SuggestionGap - 22 -
                    (siteOffer != null ? siteButton?.ActualHeight ?? 0 : 0), 0, 330);

            var target = onWindow ? null : paneBorders.Count > 1 ? pane : stageCard;
            if (target is { IsLoaded: true } && target.IsDescendantOf(root))
            {
                var at = target.TranslatePoint(new Point(), overlay);
                cover.Margin = new Thickness(Math.Max(0, at.X), Math.Max(0, at.Y),
                    Math.Max(0, width - at.X - target.ActualWidth), Math.Max(0, height - at.Y - target.ActualHeight));
                cover.CornerRadius = target.CornerRadius;
            }
            else cover.Margin = new Thickness(0);
            cover.Visibility = blank ? Visibility.Collapsed : Visibility.Visible;
        }

        void Resize(object? sender, SizeChangedEventArgs args) => PlaceField();
        stack.Loaded += (_, _) =>
        {
            PlaceField();
            overlay.SizeChanged += Resize;
            sidebar.SizeChanged += Resize;
            stage.SizeChanged += Resize;
            if (siteButton != null) siteButton.SizeChanged += Resize;
            AddressMotion.Appear(field, Prefs);
        };
        var site = siteButton;
        stack.Unloaded += (_, _) =>
        {
            overlay.SizeChanged -= Resize;
            sidebar.SizeChanged -= Resize;
            stage.SizeChanged -= Resize;
            if (site != null) site.SizeChanged -= Resize;
        };
    }

    private void RefuseAddress(string reason)
    {
        if (address == null || addressSurface is not { } field) return;
        AutomationProperties.SetHelpText(address, reason);
        field.BorderBrush = SystemParameters.HighContrast ? SystemColors.HighlightBrush :
            new SolidColorBrush(Color.FromArgb(89, 255, 0, 0));
        if (!AddressMotion.Animates(Prefs)) return;
        var shake = new TranslateTransform();
        field.RenderTransform = shake;
        var animation = new DoubleAnimationUsingKeyFrames { FillBehavior = FillBehavior.Stop };
        double[] positions = [0, -6, 5, -4, 3, -2, 1, 0];
        for (var index = 0; index < positions.Length; index++)
            animation.KeyFrames.Add(new LinearDoubleKeyFrame(positions[index], KeyTime.FromTimeSpan(TimeSpan.FromMilliseconds(index * 70))));
        shake.BeginAnimation(TranslateTransform.XProperty, animation);
    }

    private void ShowInlineAddress(FrameworkElement anchor, TextBox input, FrameworkElement editor, Border popup)
    {
        CloseExtensionPopup();
        overlay.Children.Clear();
        overlay.MouseDown -= OutsideCard;
        overlay.Background = null;
        overlay.Visibility = Visibility.Visible;

        var field = new Border
        {
            CornerRadius = new CornerRadius(9), HorizontalAlignment = HorizontalAlignment.Left,
            VerticalAlignment = VerticalAlignment.Top, Child = editor, Padding = new Thickness(8, 0, 6, 0),
            BorderThickness = new Thickness(1)
        };
        Design.Use(field, Border.BackgroundProperty, "Hover");
        Design.Use(field, Border.BorderBrushProperty, "FieldEdge");
        AddressMotion.HoverField(field);
        addressSurface = field;
        AutomationProperties.SetAutomationId(field, "InlineAddressField");
        var list = addressOffers;
        popup.HorizontalAlignment = HorizontalAlignment.Left;
        popup.VerticalAlignment = VerticalAlignment.Top;
        overlay.Children.Add(field);
        overlay.Children.Add(popup);

        var rest = anchor as RestingAddressButton;
        if (rest != null) { rest.Opacity = 0; rest.IsHitTestVisible = false; }
        void Place(object? sender, EventArgs e)
        {
            if (!anchor.IsDescendantOf(root)) { DismissOverlay(); return; }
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
            if (args.ChangedButton is not (MouseButton.Left or MouseButton.Right) || field.IsMouseOver || popup.IsMouseOver ||
                input.ContextMenu?.IsOpen == true) return;
            DismissOverlay();
        };
        var down = Mouse.PreviewMouseDownEvent;
        AddHandler(down, outside, handledEventsToo: true);
        anchor.LayoutUpdated += Place;
        releaseInlineAddress = () =>
        {
            RemoveHandler(down, outside);
            anchor.LayoutUpdated -= Place;
            if (rest != null) { rest.ClearValue(OpacityProperty); rest.ClearValue(IsHitTestVisibleProperty); }
        };
        Place(null, EventArgs.Empty);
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

    internal static void HoverField(FrameworkElement field, string restingKey = "FieldEdge")
    {
        if (SystemParameters.HighContrast) return;
        var edge = field is Border ? Border.BorderBrushProperty : Control.BorderBrushProperty;
        SolidColorBrush? transition = null;
        field.MouseEnter += (_, _) => Paint(true);
        field.MouseLeave += (_, _) => Paint(false);

        void Paint(bool over)
        {
            if (field.TryFindResource(restingKey) is not SolidColorBrush normal ||
                field.TryFindResource("Faint") is not SolidColorBrush hover) return;

            // A validation brush or a theme update takes precedence over hover.
            if (field.GetValue(edge) is SolidColorBrush current &&
                (current == transition || current == normal))
            {
                var brush = transition = new SolidColorBrush(over ? hover.Color : normal.Color);
                field.SetCurrentValue(edge, brush);
                void Restore()
                {
                    if (field.GetValue(edge) == brush) Design.Use(field, edge, restingKey);
                    if (transition == brush) transition = null;
                }
                if (Design.MotionAllowed)
                {
                    var color = new ColorAnimation(current.Color, brush.Color, TimeSpan.FromMilliseconds(140))
                        { FillBehavior = FillBehavior.Stop };
                    if (!over) color.Completed += (_, _) => Restore();
                    brush.BeginAnimation(SolidColorBrush.ColorProperty, color);
                }
                else if (!over) Restore();
            }
            if (field.Effect is not DropShadowEffect shadow || shadow.IsFrozen) return;
            var atRest = (double)shadow.GetAnimationBaseValue(DropShadowEffect.OpacityProperty);
            var to = over ? Math.Min(.22, atRest * 2.5) : atRest;
            var animation = Tween(shadow.Opacity, to);
            animation.FillBehavior = over ? FillBehavior.HoldEnd : FillBehavior.Stop;
            shadow.BeginAnimation(DropShadowEffect.OpacityProperty, Design.MotionAllowed ? animation : null);
        }
    }

    internal static DropShadowEffect FieldShadow(double clarity) => new()
    {
        Direction = 270, BlurRadius = 24, ShadowDepth = 8, Opacity = .06 * (1 - clarity)
    };

    // Omnibox.swift's Breath is a blurred copy of the field behind an opaque
    // surface. Use ink so the light and dark palettes get opposite glows.
    internal static Border FieldGlow(Preferences prefs)
    {
        // WPF's blur has a shorter falloff than the layer shadow in Breath.
        var peak = Design.IsDark(prefs.Look) ? .06 : .05;
        var glow = new Border
        {
            CornerRadius = new CornerRadius(26), IsHitTestVisible = false,
            Effect = new BlurEffect { Radius = 56 }, Opacity = peak,
            RenderTransformOrigin = new Point(.5, .5)
        };
        AutomationProperties.SetAutomationId(glow, "AddressGlow");
        Design.Use(glow, Border.BackgroundProperty, "Ink");
        if (!Animates(prefs)) return glow;
        var scale = new ScaleTransform();
        glow.RenderTransform = scale;
        glow.IsVisibleChanged += (_, _) =>
        {
            // The Home placeholder stays mounted behind the focused field.
            // It should not keep three repeating clocks alive while hidden.
            var visible = glow.IsVisible;
            scale.BeginAnimation(ScaleTransform.ScaleXProperty, visible ? Pulse(.97, 1.03) : null);
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, visible ? Pulse(.97, 1.03) : null);
            glow.BeginAnimation(UIElement.OpacityProperty, visible ? Pulse(peak * .65, peak) : null);
        };
        return glow;

        static DoubleAnimation Pulse(double from, double to) => new(from, to, TimeSpan.FromSeconds(2.6))
        {
            AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever,
            EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut }
        };
    }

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
            "return" => "M10,2 V7 H2 M5,4 L2,7 L5,10",
            "clock.arrow.circlepath" => "M2,4 A4.5,4.5 0 1 1 1.8,8 M2,1.5 V4 H4.5 M6,3.5 V6 L8,7",
            "pin" => "M6,9 V12 M3,1 H9 M4,1 V5 L2,8 V9 H10 V8 L8,5 V1",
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
