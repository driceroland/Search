using System.Windows.Automation;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private WelcomePanel? welcome;
    internal bool Welcoming => welcome != null;

    internal void ShowWelcome()
    {
        if (PrivateWindow || Transient) { app.RegularWindow(CurrentProfile).ShowWelcome(); return; }
        if (welcome != null) return;
        DismissOverlay();
        HideHoverCards();
        if (findTerm != null) CloseFind();
        chrome.Visibility = Visibility.Hidden;
        downloadEdge.Visibility = Visibility.Hidden;
        welcome = new WelcomePanel(this, app, MakeWindowControls(false), FinishWelcome);
        Panel.SetZIndex(welcome, 1000);
        root.Children.Add(welcome);
        welcome.Focus();
    }

    private void FinishWelcome()
    {
        if (welcome == null) return;
        root.Children.Remove(welcome);
        welcome = null;
        Prefs.Welcomed = true;
        chrome.Visibility = Visibility.Visible;
        downloadEdge.Visibility = Visibility.Visible;
        app.PreferencesChanged();
        Draw();
        if (!app.IsTest && Active?.Url == Address.Blank)
            Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
            {
                if (!closed && IsActive && !Welcoming && Active?.Url == Address.Blank) FocusAddress(true);
            });
    }
}

// Welcome.swift lays out the same centred, 520-point column on every step.
// Keep a visited page alive so going back retains its choices and import result.
internal sealed partial class WelcomePanel : Grid
{
    private readonly BrowserWindow browser;
    private readonly App app;
    private readonly Action finish;
    private readonly Grid body = new() { ClipToBounds = true };
    private readonly Grid footer = new() { MaxWidth = 520 };
    private readonly FrameworkElement?[] pages;
    private int index;
    private string? arcMessage;
    private Preferences Prefs => app.Prefs;
    private const string Logo = "M469.443 0C545.471 0.00013198 607.103 61.6325 607.104 137.66C607.104 213.688 545.471 275.321 469.443 275.321H137.66C61.6323 275.321 0 213.688 0 137.66C0.00016085 61.6325 61.6325 0.000140192 137.66 0H469.443ZM138.104 51.5977C127.234 51.5977 117.512 53.5115 108.938 57.3389C100.518 61.0132 93.8581 66.2188 88.959 72.9551C84.2132 79.5381 81.8398 87.3464 81.8398 96.3789C81.8399 105.258 83.6773 112.607 87.3516 118.425C91.0258 124.089 95.9251 128.682 102.049 132.203C108.173 135.571 114.833 138.327 122.028 140.471L151.652 149.197C158.389 151.188 163.9 154.249 168.187 158.383C172.473 162.516 174.617 168.028 174.617 174.917C174.617 182.572 171.402 188.849 164.972 193.748C158.695 198.494 150.122 200.867 139.252 200.867C132.21 200.867 125.702 199.413 119.731 196.504C113.914 193.442 109.091 189.308 105.264 184.103C101.436 178.744 99.2169 172.697 98.6045 165.961H97.6855L75.4102 171.013C76.3287 180.658 79.697 189.308 85.5146 196.963C91.3322 204.618 98.9103 210.665 108.249 215.104C117.741 219.544 128.076 221.765 139.252 221.765C151.193 221.765 161.68 219.774 170.713 215.794C179.746 211.813 186.711 206.225 191.61 199.029C196.662 191.834 199.188 183.414 199.188 173.769C199.188 164.124 197.352 156.239 193.678 150.115C190.003 143.838 185.104 138.863 178.98 135.188C172.857 131.514 166.044 128.605 158.542 126.462L128.229 117.735C121.799 115.898 116.516 113.219 112.383 109.698C108.402 106.177 106.412 101.354 106.412 95.2305C106.412 88.188 109.168 82.6758 114.68 78.6953C120.344 74.5619 128.152 72.4951 138.104 72.4951C147.901 72.4952 155.939 74.9448 162.216 79.8438C168.493 84.7428 172.397 91.1729 173.928 99.1338H174.847L196.663 93.8525C195.745 85.5853 192.605 78.3131 187.247 72.0361C181.889 65.6061 174.923 60.6306 166.35 57.1094C157.929 53.4351 148.514 51.5977 138.104 51.5977Z";

    internal WelcomePanel(BrowserWindow browser, App app, StackPanel lights, Action finish)
    {
        this.browser = browser;
        this.app = app;
        this.finish = finish;
        RefreshTints();
        Focusable = true;
        KeyboardNavigation.SetTabNavigation(this, KeyboardNavigationMode.Cycle);
        Design.Use(this, BackgroundProperty, "Ground");
        AutomationProperties.SetAutomationId(this, "WelcomePanel");
        AutomationProperties.SetName(this, "Welcome to Search");
        var offers = false;
        try { offers = OptIn.Offered(new Store(app.DataPath)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        pages = new FrameworkElement?[offers ? 5 : 4];

        var center = new DockPanel { Margin = new Thickness(40, 40, 40, 40) };
        DockPanel.SetDock(footer, Dock.Bottom);
        center.Children.Add(footer);
        center.Children.Add(body);
        Children.Add(center);
        var band = new Grid { Background = Brushes.Transparent, Height = 52, VerticalAlignment = VerticalAlignment.Top };
        band.MouseLeftButtonDown += (_, args) =>
        {
            if (args.OriginalSource != band || args.LeftButton != MouseButtonState.Pressed) return;
            if (args.ClickCount == 2)
            {
                if (browser.WindowState == WindowState.Maximized) SystemCommands.RestoreWindow(browser);
                else SystemCommands.MaximizeWindow(browser);
            }
            else browser.DragMove();
        };
        lights.Margin = new Thickness(14.5, 0, 0, 0);
        band.Children.Add(lights);
        Children.Add(band);
        Show(0);
        PreviewKeyDown += (_, args) =>
        {
            if (args.Key == Key.Escape) { args.Handled = true; finish(); }
            else if (args.Key == Key.Enter && Keyboard.Modifiers == ModifierKeys.None &&
                     Keyboard.FocusedElement is not (Button or TextBox or ComboBox))
            {
                args.Handled = true;
                Next();
            }
        };
    }

    private void Next()
    {
        if (index + 1 == pages.Length) finish();
        else Show(index + 1);
    }

    private void Show(int step)
    {
        var direction = index < step ? 1 : -1;
        var animate = step != index && AddressMotion.Animates(Prefs);
        index = step;
        var previous = body.Children.OfType<ScrollViewer>().LastOrDefault();
        // A rapid Back may reuse a page that is still sliding out.
        foreach (var old in body.Children.OfType<ScrollViewer>().ToArray())
        {
            if (animate && old == previous) continue;
            Detach(old);
        }
        void Detach(ScrollViewer view)
        {
            view.Content = null;
            body.Children.Remove(view);
        }
        var content = pages[step] ??= step switch
        {
            0 => First(), 1 => Bring(), 2 => Hold(), 3 => Links(), _ => Early()
        };
        content.MaxWidth = Math.Min(520, content.MaxWidth);
        content.VerticalAlignment = VerticalAlignment.Center;
        var scroller = new ScrollViewer
        {
            Content = content, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, VerticalContentAlignment = VerticalAlignment.Center,
            HorizontalContentAlignment = HorizontalAlignment.Stretch, MaxWidth = 548,
            Margin = new Thickness(-14, 4, -14, 4), Padding = new Thickness(14, 0, 14, 0), Focusable = false
        };
        ScrollbarAdorner.UseColumnRail(scroller);
        body.Children.Add(scroller);
        if (animate)
        {
            var translation = new TranslateTransform(40 * direction, 0);
            scroller.RenderTransform = translation;
            var duration = TimeSpan.FromMilliseconds(240);
            var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
            if (previous != null)
            {
                previous.IsHitTestVisible = previous.IsEnabled = false;
                var leaving = new TranslateTransform();
                previous.RenderTransform = leaving;
                var fade = new DoubleAnimation(previous.Opacity, 0, duration) { EasingFunction = ease };
                fade.Completed += (_, _) => Detach(previous);
                Design.Slide(leaving, TranslateTransform.XProperty, -40 * direction, glide: true);
                previous.BeginAnimation(OpacityProperty, fade);
            }
            Design.Slide(translation, TranslateTransform.XProperty, 0, glide: true);
            scroller.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, duration) { EasingFunction = ease });
        }
        footer.Children.Clear();
        var dots = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Left };
        AutomationProperties.SetName(dots, $"Step {index + 1} of {pages.Length}");
        for (var i = 0; i < pages.Length; i++)
        {
            var dot = new Border { Width = 6, Height = 6, CornerRadius = new CornerRadius(3),
                Margin = new Thickness(0, 0, 6, 0), Opacity = index == i ? 1 : .6 };
            Design.Use(dot, Border.BackgroundProperty, index == i ? "Ink" : "Faint");
            dots.Children.Add(dot);
        }
        footer.Children.Add(dots);
        var actions = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        if (index > 0) Plain("Back", () => Show(index - 1));
        if (index < pages.Length - 1) Plain("Skip", finish);
        var advance = Design.Pill(index < pages.Length - 1 ? "Continue" : "Start browsing", Next, true);
        actions.Children.Add(advance);
        footer.Children.Add(actions);
        if (IsLoaded) advance.Focus();

        void Plain(string label, Action click)
        {
            var button = Design.Button(Copy(label), label, click);
            button.Template = Design.SidebarSelection.Value;
            button.Padding = new Thickness(0, 6, 0, 6);
            button.Margin = new Thickness(0, 0, 14, 0);
            actions.Children.Add(button);
        }
    }

    private static TextBlock Copy(string text, double size = 13, string brush = "Muted")
    {
        var label = Design.Text(text, brush, size);
        if (size >= 24) label.FontFamily = Design.DisplayText;
        else if (size <= 13) label.FontFamily = Design.SmallText;
        label.TextWrapping = TextWrapping.Wrap;
        label.TextTrimming = TextTrimming.None;
        return label;
    }

    private static FrameworkElement Heading(string title, string detail)
    {
        var label = Copy(title, 26, "Ink");
        label.FontWeight = FontWeights.Medium;
        var text = Copy(detail, 14);
        text.Margin = new Thickness(0, 8, 0, 0);
        text.LineHeight = 20;
        return new StackPanel { Margin = new Thickness(0, 0, 0, 22), Children = { label, text } };
    }

    private static FrameworkElement First()
    {
        var mark = new System.Windows.Shapes.Path
        {
            Data = Geometry.Parse("F0 " + Logo), Stretch = Stretch.Uniform, Height = 72 * .56,
            HorizontalAlignment = HorizontalAlignment.Center
        };
        Design.Use(mark, System.Windows.Shapes.Shape.FillProperty, "Ink");
        var title = Copy("Search", 34, "Ink");
        title.FontWeight = FontWeights.Medium;
        title.HorizontalAlignment = HorizontalAlignment.Center;
        title.LineHeight = 40;
        title.Padding = new Thickness(0, 2, 0, 0);
        title.LineStackingStrategy = LineStackingStrategy.BlockLineHeight;
        title.Margin = new Thickness(0, 22, 0, 10);
        var description = Copy("A browser with nothing in the way. The WebView2 engine that comes with Windows, and as little around the page as we could manage.", 14.5);
        description.LineHeight = 21;
        description.TextAlignment = TextAlignment.Center;
        return new StackPanel { MaxWidth = 400, Margin = new Thickness(0, 4, 0, 0), Children = { mark, title, description } };
    }

    private FrameworkElement Hold()
    {
        var stack = new StackPanel();
        var key = KeyLabel("layout");
        // Keep the modifier names with their key at narrow widths.
        var change = string.IsNullOrEmpty(key) ? "in Settings › Appearance" : "with " + key.Replace("+", "\u2060+\u2060");
        stack.Children.Add(Heading("Two ways to hold it.",
            $"Titles down the side, or across the top. The grey slides to the tab you pick either way, and you can change your mind {change}."));

        // Keep both cards mounted. Changing layout or glyph should neither lose
        // keyboard focus nor restart the hover of the card under the pointer.
        var ways = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1 };
        var refresh = new List<Action>();
        var wear = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 22, 0, 22) };
        var arc = new DockPanel();
        foreach (var side in new[] { true, false })
        {
            var layout = side ? TabLayout.Sidebar : TabLayout.AcrossTop;
            var title = side ? "Sidebar" : "Tab strip";
            var label = Copy(title, 13);
            label.LineHeight = 16;
            label.LineStackingStrategy = LineStackingStrategy.BlockLineHeight;
            label.Margin = new Thickness(0, 10, 0, 0);
            var card = new StackPanel { Margin = new Thickness(10) };
            card.Children.Add(Miniature(side, refresh));
            card.Children.Add(label);
            var hover = new WelcomeRim(14, "Hover", null) { Opacity = 0 };
            var rim = new WelcomeRim(14, null, "Hairline");
            var chosen = new WelcomeRim(14, "Wash", "Ink", .35);
            var content = new Grid { Background = Brushes.Transparent, Children = { hover, rim, chosen, card } };
            var way = Design.Button(content, title, () =>
            {
                if (Prefs.Layout == layout) return;
                Prefs.Layout = layout;
                Prefs.Sidebar = SidebarState.Full;
                Prefs.Narrowed = false;
                Apply();
            });
            way.Template = Design.FilledPill.Value;
            way.Padding = new Thickness(0);
            way.HorizontalContentAlignment = HorizontalAlignment.Stretch;
            way.Margin = new Thickness(side ? 0 : 6, 0, side ? 6 : 0, 0);
            way.SetResourceReference(FocusVisualStyleProperty, SystemParameters.FocusVisualStyleKey);
            AutomationProperties.SetAutomationId(way, side ? "WelcomeSidebar" : "WelcomeTabStrip");
            ways.Children.Add(way);
            way.MouseEnter += (_, _) => Shade();
            way.MouseLeave += (_, _) => Shade();
            void Shade() => AddressMotion.Fade(hover, way.IsMouseOver && Prefs.Layout != layout ? 1 : 0, Prefs);
            refresh.Add(() =>
            {
                bool active = Prefs.Layout == layout;
                Shade();
                Select(chosen, active);
                Select(rim, !active);
                Design.Use(label, TextBlock.ForegroundProperty, active ? "Ink" : "Muted");
                label.FontWeight = active ? FontWeights.Medium : FontWeights.Regular;
                AutomationProperties.SetItemStatus(way, active ? "Selected" : "");
            });
        }
        stack.Children.Add(ways);
        wear.Children.Add(Copy("Tabs wear"));
        var track = Design.Segmented("Tabs wear", "Letters", "Site icons", Prefs.SiteIcons, icons =>
        {
            Prefs.SiteIcons = icons;
            app.PreferencesChanged();
            foreach (var update in refresh) update();
        });
        track.Margin = new Thickness(12, 0, 0, 0);
        wear.Children.Add(track);
        stack.Children.Add(wear);
        arc.Margin = new Thickness(16, 14, 16, 14);
        var arcCard = new Grid { Children = { new WelcomeRim(12, null, "Hairline"), arc } };
        AutomationProperties.SetAutomationId(arcCard, "WelcomeArc");
        stack.Children.Add(arcCard);
        Paint();
        return stack;

        void Select(UIElement item, bool active)
        {
            var value = active ? 1d : 0d;
            if (item.ReadLocalValue(OpacityProperty) is double old && old == value) return;
            var from = item.Opacity;
            item.Opacity = value;
            item.BeginAnimation(OpacityProperty, stack.IsLoaded && AddressMotion.Animates(Prefs)
                ? Design.Settle(from, value) : null);
        }

        void Paint()
        {
            foreach (var update in refresh) update();
            arc.Children.Clear();
            FrameworkElement action;
            if (arcMessage != null && Prefs.CanUndoArc())
                action = Design.Pill("Undo", () => { Prefs.UndoArc(); arcMessage = null; Apply(focusArc: true); });
            else if (Prefs.LooksLikeArc()) action = Copy("Set up like Arc", 12, "Faint");
            else action = Design.Pill("Set Up Like Arc", () =>
            {
                var changes = Prefs.SetUpLikeArc();
                arcMessage = changes.Count == 0 ? "Already set up like Arc" : "Turned on: " + string.Join(", ", changes);
                Apply(focusArc: true);
            });
            action.VerticalAlignment = VerticalAlignment.Center;
            // Swift's spacer sits between the two 14-point gaps in the row.
            action.Margin = new Thickness(36, 0, 0, 0);
            DockPanel.SetDock(action, Dock.Right);
            arc.Children.Add(action);
            var description = Copy(arcMessage ?? "Tabs on the left, spaces, pinned rows, and Arc's habits: tabs that close after 12 hours, peek, the floating video.", 11.5);
            description.Margin = new Thickness(0, 3, 0, 0);
            description.LineStackingStrategy = LineStackingStrategy.BlockLineHeight;
            description.LineHeight = 14;
            arc.Children.Add(new StackPanel { VerticalAlignment = VerticalAlignment.Center, Children =
            {
                Copy("Coming from Arc?", 13.5, "Ink"), description
            } });
        }

        void Apply(bool focusArc = false)
        {
            if (!Prefs.LooksLikeArc()) arcMessage = null;
            app.PreferencesChanged();
            Paint();
            if (focusArc) arc.Children.OfType<Button>().FirstOrDefault()?.Focus();
        }
    }

    private FrameworkElement Miniature(bool side, List<Action> refresh)
    {
        var sample = new Grid { Height = 110, ClipToBounds = true, IsHitTestVisible = false };
        AutomationProperties.SetAutomationId(sample, "WelcomeMiniature");
        sample.Children.Add(new WelcomeRim(8, "Ground", null));
        // In the smallest Windows window, take the missing width from the
        // four title bars, never the site icons or the traffic lights.
        var row = new DockPanel { Margin = new Thickness(8),
            VerticalAlignment = side ? VerticalAlignment.Center : VerticalAlignment.Top };
        var dots = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center,
            Margin = side ? new Thickness(0, 0, 0, 8) : new Thickness(0, 0, 9, 0) };
        for (var i = 0; i < 3; i++)
        {
            var dot = new Border { Width = 5, Height = 5, CornerRadius = new CornerRadius(2.5), Margin = new Thickness(i == 0 ? 0 : 3, 0, 0, 0) };
            Design.Use(dot, Border.BackgroundProperty, "Faint");
            dots.Children.Add(dot);
        }
        DockPanel.SetDock(dots, side ? Dock.Top : Dock.Left);
        row.Children.Add(dots);
        var tabs = new System.Windows.Controls.Primitives.UniformGrid
        {
            Rows = side ? 4 : 1
        };
        if (side) tabs.Margin = new Thickness(0, 0, 0, -4);
        var run = new Grid { Children = { tabs } };
        run.ColumnDefinitions.Add(new ColumnDefinition { MaxWidth = side ? 46 : 172 });
        row.Children.Add(run);
        for (var i = 0; i < 4; i++)
        {
            var icon = Wear(i, refresh);
            var line = new Border { Height = 8, Margin = new Thickness(3, 0, 0, 0), CornerRadius = new CornerRadius(3) };
            Design.Use(line, Border.BackgroundProperty, i == 0 ? "Wash" : "Hover");
            tabs.Children.Add(new DockPanel {
                Margin = new Thickness(0, 0, side ? 0 : 6, side ? 4 : 0), Children = { icon, line } });
        }
        sample.Children.Add(row);
        if (side)
        {
            var divider = new Border { Width = 1, Margin = new Thickness(62, 0, 0, 0), HorizontalAlignment = HorizontalAlignment.Left };
            Design.Use(divider, Border.BackgroundProperty, "Hairline");
            sample.Children.Add(divider);
        }
        sample.Children.Add(new WelcomeRim(8, null, "Hairline"));
        return sample;
    }

    private FrameworkElement Wear(int index, List<Action> refresh)
    {
        var marker = new Grid { Width = 10, Height = 10 };
        var tint = new WelcomeRim(2.5, "WelcomeIcon" + index, null);
        AutomationProperties.SetAutomationId(tint, "WelcomeIcon");
        var glyph = Copy("GMYW"[index].ToString(), 6.5);
        glyph.FontWeight = FontWeights.Medium;
        glyph.HorizontalAlignment = HorizontalAlignment.Center;
        glyph.TextWrapping = TextWrapping.NoWrap;
        var letter = new Grid { Children = { new WelcomeRim(2.5, "Ink", null) { Opacity = .06 }, glyph } };
        marker.Children.Add(letter);
        marker.Children.Add(tint);
        refresh.Add(() =>
        {
            AddressMotion.Fade(tint, Prefs.SiteIcons ? .7 : 0, Prefs);
            AddressMotion.Fade(letter, Prefs.SiteIcons ? 0 : 1, Prefs);
        });
        return marker;
    }

    internal void RefreshTints()
    {
        // The same four system swatches follow changes in Windows appearance.
        ReadOnlySpan<uint> colors = Design.IsDark(Prefs.Look)
            ? [0xff453a, 0x0a84ff, 0x30d158, 0xff9f0a]
            : [0xff3b30, 0x007aff, 0x34c759, 0xff9500];
        for (var i = 0; i < colors.Length; i++)
        {
            var rgb = colors[i];
            Resources["WelcomeIcon" + i] = SystemParameters.HighContrast ? SystemColors.WindowTextBrush :
                new SolidColorBrush(Color.FromRgb((byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb));
        }
    }

    // Stroke inside the preview instead of consuming a point of its layout.
    // Two tangent curves per corner blend the straight runs into the bend.
    private sealed class WelcomeRim : Border
    {
        private readonly double edgeOpacity;

        internal WelcomeRim(double radius, string? fill, string? line, double edgeOpacity = 1)
        {
            this.edgeOpacity = edgeOpacity;
            CornerRadius = new CornerRadius(radius);
            IsHitTestVisible = false;
            if (fill != null) Design.Use(this, BackgroundProperty, fill);
            if (line != null) Design.Use(this, BorderBrushProperty, line);
        }

        protected override void OnRender(DrawingContext dc)
        {
            if (RenderSize.Width < 1 || RenderSize.Height < 1) return;
            var inset = BorderBrush == null ? 0 : .5;
            var x = RenderSize.Width - inset;
            var y = RenderSize.Height - inset;
            var r = Math.Min(CornerRadius.TopLeft - inset, Math.Min(x - inset, y - inset) / 3);
            var shape = new StreamGeometry();
            using (var path = shape.Open())
            {
                path.BeginFigure(new Point(inset + 1.5 * r, inset), true, true);
                Bend(new Point(x, inset), new Vector(-r, 0), new Vector(0, r));
                Bend(new Point(x, y), new Vector(0, -r), new Vector(-r, 0));
                Bend(new Point(inset, y), new Vector(r, 0), new Vector(0, -r));
                Bend(new Point(inset, inset), new Vector(0, r), new Vector(r, 0));

                void Bend(Point corner, Vector a, Vector b)
                {
                    path.LineTo(corner + a * 1.5, true, true);
                    path.BezierTo(corner + a * .88, corner + a * .586, corner + (a + b) * .293, true, true);
                    path.BezierTo(corner + b * .586, corner + b * .88, corner + b * 1.5, true, true);
                }
            }
            shape.Freeze();
            if (Background != null) dc.DrawGeometry(Background, null, shape);
            if (BorderBrush == null) return;
            dc.PushOpacity(SystemParameters.HighContrast ? 1 : edgeOpacity);
            dc.DrawGeometry(null, new Pen(BorderBrush, 1), shape);
            dc.Pop();
        }
    }

    private string KeyLabel(string id) =>
        Prefs.Shortcuts.GetValueOrDefault(id, browser.Shortcuts.First(command => command.Id == id).Default);

    private FrameworkElement Links()
    {
        var stack = new StackPanel();
        stack.Children.Add(Heading("Links from other apps.",
            "Click a link in Mail, in Slack or in a PDF and Windows opens it in your default browser. It can be Search."));
        var picker = new WrapPanel();
        var message = Copy("", 13, "Faint");
        message.Margin = new Thickness(12, 0, 0, 0);
        message.Visibility = Visibility.Collapsed;
        void Refresh()
        {
            picker.Children.Clear();
            if (DefaultBrowser.IsBrowserDefault)
            {
                picker.Children.Add(Copy("✓  Search is the default browser", 13, "Ink"));
                message.Visibility = Visibility.Collapsed;
            }
            else picker.Children.Add(Design.Pill("Make Search the default", () =>
            {
                try
                {
                    DefaultBrowser.OpenPicker();
                    message.Text = "Choose Search in Default apps, then select Set default.";
                }
                catch (Exception e) when (e is UnauthorizedAccessException or IOException or InvalidOperationException or System.ComponentModel.Win32Exception)
                {
                    message.Text = e.Message;
                }
                message.Visibility = Visibility.Visible;
            }, true));
            picker.Children.Add(message);
        }
        void Activated(object? sender, EventArgs args) => Refresh();
        picker.Loaded += (_, _) => { browser.Activated += Activated; Refresh(); };
        picker.Unloaded += (_, _) => browser.Activated -= Activated;
        stack.Children.Add(picker);
        var guide = Copy("A FEW THINGS WORTH KNOWING", 11, "Faint");
        guide.FontWeight = FontWeights.Medium;
        guide.Margin = new Thickness(0, 28, 0, 0);
        stack.Children.Add(guide);
        var tabKeys = Prefs.UsesSpaces && Prefs.SpacesOnControl ? "Ctrl+Alt" : "Ctrl";
        var settings = KeyLabel("preferences");
        var split = KeyLabel("split");
        var left = KeyLabel("paneLeft");
        var right = KeyLabel("paneRight");
        var sides = left.Length != 0 && right.Length != 0 ? $" {left} and {right} move between pages." : "";
        foreach (var (key, hint) in new (string, string)[]
        {
            (KeyLabel("newTab"), "A new tab. Type a place, or words to search."),
            (KeyLabel("switch"), "Every open tab, by name."),
            (settings, "Settings, including passwords and updates. Ctrl+F there finds any setting."),
            (KeyLabel("spaces.1"), "Keep tabs and sign-ins separate. Turn on spaces in Settings › Spaces & Pins, or choose Set Up Like Arc there."),
            (split, $"Split a page in two. Alt-click a tab to put it beside the page, or drag a tab onto a page.{sides} Press {split} again to put them apart."),
            ("Ctrl+O", "Keep a link from a small window as a tab. Settings › Browsing."),
            (KeyLabel("address"), "Suggestions from your search engine are off until you turn them on in Settings › Browsing."),
            (tabKeys, $"Hold to see tab numbers for {tabKeys}+1–9. Settings › Tabs."),
            (settings, "Choose a background for blank tabs in Settings › Themes."),
            (tabKeys + "+1", "Pressed again on its pin, back to where you were."),
            (KeyLabel("pip"), "Float a video over the page. Settings › Browsing."),
            ("Right-click", "Choose Open in Side Panel to keep a tab beside the page."),
            (KeyLabel("quit"), "Search can ask before it quits. Settings › General."),
            (settings, "Manage saved sign-ins in Settings › Passwords."),
            ("Right-click", "Choose Translate Page to translate on this PC.")
        })
        {
            if (string.IsNullOrEmpty(key)) continue;
            var row = new DockPanel { Margin = new Thickness(0, 8, 0, 0) };
            var label = Copy(key, 12, "Ink");
            label.FontWeight = FontWeights.Medium;
            label.LineHeight = 15;
            label.LineStackingStrategy = LineStackingStrategy.BlockLineHeight;
            var keycap = new Border
            {
                Child = label, CornerRadius = new CornerRadius(6), Padding = new Thickness(7, 3, 7, 3),
                HorizontalAlignment = HorizontalAlignment.Center
            };
            Design.Use(keycap, Border.BackgroundProperty, "Wash");
            row.Children.Add(new Grid { MinWidth = 44, VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 10, 0), Children = { keycap } });
            var explanation = Copy(hint);
            explanation.LineHeight = 16;
            explanation.LineStackingStrategy = LineStackingStrategy.BlockLineHeight;
            row.Children.Add(explanation);
            stack.Children.Add(row);
        }
        return stack;
    }

    private FrameworkElement Early()
    {
        var content = new StackPanel();
        var store = new Store(app.DataPath);
        try { OptIn.MarkShown(store); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        content.Children.Add(Heading("Search for iPhone, early.",
            "Get the iPhone beta and occasional news about useful new features and big updates."));
        content.Children.Add(new OptInSettingsField(store, false,
            app.IsTest ? null : new OptIn.Client(OptIn.CreateReleaseTransport()),
            url => { finish(); browser.OpenTab(url.AbsoluteUri); }, welcome: true));
        return content;
    }
}
