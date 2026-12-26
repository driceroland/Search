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
            Margin = new Thickness(0, 10, 0, 10), Focusable = false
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
        var advance = Big(index < pages.Length - 1 ? "Continue" : "Start browsing", Next, true);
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

    private static Button Big(string title, Action run, bool filled = false)
    {
        var label = Copy(title, 13, filled ? "Ground" : "Ink");
        label.FontWeight = FontWeights.Medium;
        var button = Design.Button(label, title, run, filled ? "Ink" : "Wash");
        button.HorizontalAlignment = HorizontalAlignment.Left;
        button.Padding = new Thickness(16, 0, 16, 0);
        button.Height = 34;
        button.Tag = new CornerRadius(button.Height / 2);
        button.SetResourceReference(FocusVisualStyleProperty, SystemParameters.FocusVisualStyleKey);
        button.Template = (filled ? Design.FilledPill : Design.QuietPill).Value;
        return button;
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
        stack.Children.Add(Heading("Two ways to hold it.",
            "Titles down the side, or across the top. The grey slides to the tab you pick either way, and you can change your mind with Ctrl+Shift+S."));
        var ways = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1 };
        stack.Children.Add(ways);
        var wear = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 22, 0, 22) };
        wear.Children.Add(Copy("Tabs wear"));
        var arc = new DockPanel();
        var track = Design.Segmented("Tabs wear", "Letters", "Site icons", Prefs.SiteIcons, icons =>
        {
            Prefs.SiteIcons = icons;
            app.PreferencesChanged();
            Paint();
        });
        track.Margin = new Thickness(12, 0, 0, 0);
        wear.Children.Add(track);
        stack.Children.Add(wear);
        var outline = new Border
        {
            Child = arc, CornerRadius = new CornerRadius(12), BorderThickness = new Thickness(1),
            Padding = new Thickness(16, 14, 16, 14)
        };
        Design.Use(outline, Border.BorderBrushProperty, "Hairline");
        stack.Children.Add(outline);
        Paint();
        return stack;

        void Paint()
        {
            ways.Children.Clear();
            arc.Children.Clear();
            foreach (var side in new[] { true, false })
            {
                var layout = side ? TabLayout.Sidebar : TabLayout.AcrossTop;
                var selected = Prefs.Layout == layout;
                var title = side ? "Sidebar" : "Tab strip";
                var card = new StackPanel();
                var text = Copy(title, 13, selected ? "Ink" : "Muted");
                if (selected) text.FontWeight = FontWeights.Medium;
                text.Margin = new Thickness(0, 10, 0, 0);
                card.Children.Add(Miniature(side));
                card.Children.Add(text);
                var way = Design.Button(card, title, () =>
                {
                    Prefs.Layout = layout;
                    Prefs.Sidebar = SidebarState.Full;
                    Prefs.Narrowed = false;
                    Apply(title);
                }, selected ? "Wash" : null);
                way.Tag = new CornerRadius(14);
                way.Template = (selected ? Design.SidebarSelection : Design.SidebarRow).Value;
                way.Resources["RowHover"] = FindResource("Hover");
                way.HorizontalContentAlignment = HorizontalAlignment.Stretch;
                way.Margin = new Thickness(side ? 0 : 6, 0, side ? 6 : 0, 0);
                way.Padding = new Thickness(10);
                var edge = ((Brush)FindResource(selected ? "Ink" : "Hairline")).Clone();
                if (selected) edge.Opacity = .35;
                way.BorderBrush = edge;
                AutomationProperties.SetItemStatus(way, selected ? "Selected" : "");
                ways.Children.Add(way);
            }
            FrameworkElement action;
            if (arcMessage != null && Prefs.CanUndoArc())
                action = Big("Undo", () => { Prefs.UndoArc(); arcMessage = null; Apply("Set Up Like Arc"); });
            else if (Prefs.LooksLikeArc()) action = Copy("Set up like Arc", 12, "Faint");
            else action = Big("Set Up Like Arc", () =>
            {
                arcMessage = "Turned on " + string.Join(", ", Prefs.SetUpLikeArc()) + ".";
                Apply("Undo");
            });
            action.VerticalAlignment = VerticalAlignment.Center;
            action.Margin = new Thickness(14, 0, 0, 0);
            DockPanel.SetDock(action, Dock.Right);
            arc.Children.Add(action);
            arc.Children.Add(new StackPanel { Children =
            {
                Copy("Coming from Arc?", 13.5, "Ink"),
                Copy(arcMessage ?? "Tabs on the left, spaces, pinned rows, and Arc's habits: tabs that close after 12 hours, peek, the floating video.", 11.5)
            } });
        }

        void Apply(string name)
        {
            app.PreferencesChanged();
            Paint();
            ways.Children.OfType<Button>()
                .Concat(arc.Children.OfType<Button>()).FirstOrDefault(b => AutomationProperties.GetName(b) == name)?.Focus();
        }
    }

    private FrameworkElement Miniature(bool side)
    {
        var row = new StackPanel { Orientation = side ? Orientation.Vertical : Orientation.Horizontal,
            Margin = new Thickness(8), VerticalAlignment = side ? VerticalAlignment.Center : VerticalAlignment.Top };
        var dots = new StackPanel { Orientation = Orientation.Horizontal,
            Margin = side ? new Thickness(0, 0, 0, 8) : new Thickness(0, 0, 6, 0) };
        for (var i = 0; i < 3; i++)
        {
            var dot = new Border { Width = 5, Height = 5, CornerRadius = new CornerRadius(3), Margin = new Thickness(0, 0, 3, 0) };
            Design.Use(dot, Border.BackgroundProperty, "Faint");
            dots.Children.Add(dot);
        }
        row.Children.Add(dots);
        var colours = new[] { Color.FromRgb(255, 59, 48), Color.FromRgb(0, 122, 255),
            Color.FromRgb(52, 199, 89), Color.FromRgb(255, 149, 0) };
        for (var i = 0; i < 4; i++)
        {
            var icon = new Border { Width = 10, Height = 10, CornerRadius = new CornerRadius(2.5) };
            if (Prefs.SiteIcons) icon.Background = new SolidColorBrush(colours[i]) { Opacity = .7 };
            else
            {
                var square = ((Brush)FindResource("Ink")).Clone();
                square.Opacity = .06;
                icon.Background = square;
                var glyph = Copy("GMYW"[i].ToString(), 6.5);
                glyph.FontWeight = FontWeights.Medium;
                glyph.HorizontalAlignment = HorizontalAlignment.Center;
                icon.Child = glyph;
            }
            var line = new Border { Height = 8, Width = side ? 33 : 24, Margin = new Thickness(3, 0, 0, 0), CornerRadius = new CornerRadius(3) };
            Design.Use(line, Border.BackgroundProperty, i == 0 ? "Wash" : "Hover");
            row.Children.Add(new StackPanel { Orientation = Orientation.Horizontal,
                Margin = new Thickness(0, 0, side ? 0 : 6, side && i < 3 ? 4 : 0), Children = { icon, line } });
        }
        var sample = new Border { Child = row, Height = 110, CornerRadius = new CornerRadius(8),
            BorderThickness = new Thickness(1), ClipToBounds = true };
        Design.Use(sample, Border.BackgroundProperty, "Ground");
        Design.Use(sample, Border.BorderBrushProperty, "Hairline");
        if (side)
        {
            var divider = new Border { Width = 1, Margin = new Thickness(62, 0, 0, 0), HorizontalAlignment = HorizontalAlignment.Left };
            Design.Use(divider, Border.BackgroundProperty, "Hairline");
            sample.Child = null;
            sample.Child = new Grid { Children = { row, divider } };
        }
        return sample;
    }

    private FrameworkElement Links()
    {
        var stack = new StackPanel();
        stack.Children.Add(Heading("Links from other apps.",
            "Windows opens links from other apps in your default browser. It can be Search."));
        var picker = new StackPanel { Orientation = Orientation.Horizontal };
        var message = Copy("", 12);
        message.Margin = new Thickness(0, 6, 0, 0);
        void Refresh()
        {
            picker.Children.Clear();
            if (DefaultBrowser.IsBrowserDefault)
            {
                picker.Children.Add(Copy("✓  Search is the default browser", 13, "Ink"));
                message.Text = "";
            }
            else picker.Children.Add(Big("Make Search the default", () =>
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
            }, true));
        }
        void Activated(object? sender, EventArgs args) => Refresh();
        picker.Loaded += (_, _) => { browser.Activated += Activated; Refresh(); };
        picker.Unloaded += (_, _) => browser.Activated -= Activated;
        stack.Children.Add(picker);
        stack.Children.Add(message);
        var guide = Copy("A FEW THINGS WORTH KNOWING", 11, "Faint");
        guide.FontWeight = FontWeights.Medium;
        guide.Margin = new Thickness(0, 22, 0, 0);
        stack.Children.Add(guide);
        var tabKeys = Prefs.UsesSpaces && Prefs.SpacesOnControl ? "Ctrl+Alt" : "Ctrl";
        foreach (var (key, hint) in new (string, string)[]
        {
            ("Ctrl+T", "A new tab. Type a place, or words to search."),
            ("Ctrl+K", "Every open tab, by name."),
            ("Ctrl+,", "Settings, including passwords and updates. Ctrl+F there finds any setting."),
            (Prefs.SpacesOnControl ? "Ctrl+1" : "Ctrl+Alt+1", "Keep sign-ins and tabs separate in Settings › Spaces & Pins."),
            ("Ctrl+Alt+N", "Split a page in two. Alt-click a tab to put it beside the page, or drag a tab onto a page. Press Ctrl+Alt+N again to put them apart."),
            ("Ctrl+O", "Keep a link from a small window as a tab. Settings › Browsing."),
            ("Ctrl+L", "Turn on suggestions from your search engine in Settings › Browsing."),
            (tabKeys, $"Hold to see tab numbers for {tabKeys}+1–9. Settings › Tabs."),
            ("Ctrl+,", "Choose a background for blank tabs in Settings › Themes."),
            (tabKeys + "+1", "Pressed again on its pin, back to where you were."),
            ("Ctrl+Shift+P", "Float a video over the page. Settings › Browsing."),
            ("Right-click", "Choose Open in Side Panel to keep a tab beside the page."),
            ("Ctrl+Q", "Search can ask before it quits. Settings › General."),
            ("Ctrl+,", "Manage saved sign-ins in Settings › Passwords."),
            ("Right-click", "Choose Translate Page to translate on this PC.")
        })
        {
            var row = new DockPanel { Margin = new Thickness(0, 8, 0, 0) };
            var label = Copy(key, 12, "Ink");
            label.FontWeight = FontWeights.Medium;
            var keycap = new Border
            {
                Child = label, CornerRadius = new CornerRadius(6), Padding = new Thickness(7, 3, 7, 3),
                HorizontalAlignment = HorizontalAlignment.Center
            };
            Design.Use(keycap, Border.BackgroundProperty, "Wash");
            row.Children.Add(new Grid { MinWidth = 44, VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 10, 0), Children = { keycap } });
            row.Children.Add(Copy(hint));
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
