using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Data;
using System.Windows.Interop;
using System.Windows.Media.Animation;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class App
{
    private HotKey? launcherKey;
    internal Launcher? GlobalField { get; private set; }
    private string launcherDraft = "";

    private void ConfigureLauncher()
    {
        if (exiting || IsTest) return;
        var key = Prefs.GlobalLauncher ? LauncherKey.Parse(Prefs.LauncherShortcut) : null;
        if (key == null) GlobalField?.Dismiss(false, keepDraft: false);
        else GlobalField?.RefreshLook();
        var showing = windows.Any(window => window.IsActive && window.IsVisible && window.WindowState != WindowState.Minimized);
        if (GlobalField == null && Launcher.StandsAside(showing, Prefs)) key = null;
        if (key == null && launcherKey == null) return;
        launcherKey ??= new HotKey(ToggleLauncher);
        if (!launcherKey.Update(key))
            front?.Status($"Windows couldn't register {Prefs.LauncherShortcut}. It may already be in use.");
    }

    internal void ToggleLauncher()
    {
        if (GlobalField != null) { GlobalField.Dismiss(true); return; }
        if (!Prefs.GlobalLauncher || LauncherKey.Parse(Prefs.LauncherShortcut) == null ||
            Launcher.StandsAside(windows.Any(window => window.IsActive && window.IsVisible &&
                window.WindowState != WindowState.Minimized), Prefs)) return;
        var owner = NextRegularWindow();
        var field = new Launcher(this, owner?.CurrentProfile ?? "Default", launcherDraft, owner?.VisitLibrary);
        GlobalField = field;
        field.Closed += (_, _) =>
        {
            launcherDraft = field.Draft;
            GlobalField = null;
            Dispatcher.BeginInvoke(ConfigureLauncher);
        };
        field.Show();
        field.Activate();
    }

    internal void FromLauncher(string profile, string url)
    {
        if (!Address.IsInternal(url) && Prefs.LauncherLittle)
        {
            OpenLittle(url, profile);
            return;
        }
        if (GoToExistingPage(url, profile)) return;
        if (Uri.TryCreate(url, UriKind.Absolute, out var link) && RouteLink(link)) return;
        RegularWindow(profile).OpenTab(url);
    }

    internal void SelectLaunchedTab(BrowserWindow window, Tab tab)
    {
        if (window.IsClosed || !window.CurrentTabs.Contains(tab) || tab.Private) return;
        ShowFront(window);
        window.Select(tab);
    }
}

internal sealed class Launcher : Window
{
    private const double MarginSize = 32;
    private const double FieldHeight = 50;
    private const double CardGap = 8;
    private const double ScreenInset = .18;
    private readonly App app;
    private readonly string profile;
    private readonly Library? visitLibrary;
    private readonly nint previous;
    private readonly uint previousProcess;
    private readonly ListBox rows = new()
    {
        BorderThickness = new Thickness(0), Background = Brushes.Transparent, Padding = new Thickness(0),
        Focusable = false, IsTabStop = false
    };
    private readonly TextBox input;
    private readonly TextBlock placeholder;
    private readonly Border field;
    private readonly Border list;
    private readonly MenuItem pasteAndGo;
    private readonly TranslateTransform shake = new();
    private readonly record struct Offer(string Preview, Action Choose);
    private static readonly Lazy<ControlTemplate> RowFace = new(MakeRowFace);
    private History.Ending? ending;
    private string typed = "";
    private bool syncing;
    private bool pickedByTyping;
    private bool deleting;
    private bool closing;
    private bool keepDraft = true;
    private Library Library => app.Library(profile);
    internal string Draft => keepDraft ? typed : "";
    internal int Picked => rows.SelectedIndex;
    internal string Completed => !pickedByTyping && rows.SelectedItem is ListBoxItem { Tag: Offer row }
        ? row.Preview : typed + ending?.Suffix;
    internal string? FinishedPlace => ending?.Url;
    internal static bool StandsAside(bool activeWindow, Preferences prefs) =>
        activeWindow && !prefs.LauncherInSearch && !prefs.LauncherLittle;
    internal static bool HandsBack(bool dismissed, uint previous, uint own) =>
        dismissed && previous != 0 && previous != own;

    internal static (double Width, double X, double Y, double ListHeight) Placement(Size work)
    {
        var width = Math.Max(1, Math.Min(Omnibox.FieldWidth, work.Width - MarginSize * 2));
        var top = work.Height * ScreenInset;
        var room = Math.Max(1, work.Height - top - MarginSize * 2 - FieldHeight - CardGap);
        return (width, (work.Width - width - MarginSize * 2) / 2, top, Math.Min(338, room));
    }

    internal Launcher(App app, string profile, string draft, Library? visitLibrary = null)
    {
        this.app = app;
        this.profile = profile;
        this.visitLibrary = visitLibrary;
        previous = GetForegroundWindow();
        GetWindowThreadProcessId(previous, out previousProcess);
        Title = "Search";
        ShowInTaskbar = false;
        Topmost = true;
        ResizeMode = ResizeMode.NoResize;
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        SizeToContent = SizeToContent.Height;
        var cursor = Forms.Cursor.Position;
        var area = Forms.Screen.FromPoint(cursor).WorkingArea;
        var monitor = MonitorFromPoint(cursor, 2);
        var dpi = GetDpiForMonitor(monitor, 0, out var xDpi, out var yDpi) == 0
            ? new DpiScale(xDpi / 96d, yDpi / 96d) : VisualTreeHelper.GetDpi(this);
        var geometry = Placement(new Size(area.Width / dpi.DpiScaleX, area.Height / dpi.DpiScaleY));
        Width = geometry.Width + MarginSize * 2;
        Left = area.Left / dpi.DpiScaleX + geometry.X;
        Top = area.Top / dpi.DpiScaleY + geometry.Y;
        rows.MaxHeight = Math.Max(1, geometry.ListHeight - 14);
        void Place()
        {
            const uint noSizeZOrderOrActivation = 0x0001 | 0x0004 | 0x0010;
            SetWindowPos(new WindowInteropHelper(this).Handle, 0,
                area.Left + (int)Math.Round(geometry.X * dpi.DpiScaleX),
                area.Top + (int)Math.Round(geometry.Y * dpi.DpiScaleY), 0, 0, noSizeZOrderOrActivation);
        }
        SourceInitialized += (_, _) => Place();
        FontFamily = new FontFamily("Segoe UI");
        UseLayoutRounding = true;
        RefreshLook();
        var panel = new StackPanel { Margin = new Thickness(MarginSize) };
        Content = new Border { Child = panel, Background = Brushes.Transparent };
        input = Design.Entry("Address, opened in Search");
        input.MinHeight = 0;
        input.Background = Brushes.Transparent;
        input.BorderThickness = new Thickness(0);
        input.FontSize = 15.5;
        input.Padding = new Thickness(0);
        input.FlowDirection = FlowDirection.LeftToRight;
        input.SelectionOpacity = SystemParameters.HighContrast ? 1 : .15;
        if (SystemParameters.HighContrast)
        {
            input.SelectionBrush = SystemColors.HighlightBrush;
            input.SelectionTextBrush = SystemColors.HighlightTextBrush;
        }
        else Design.Use(input, TextBox.SelectionBrushProperty, "Ink");
        placeholder = Design.Text("Search or enter a web address", "Ink", input.FontSize);
        placeholder.Opacity = SystemParameters.HighContrast ? 1 : .3;
        placeholder.IsHitTestVisible = false;
        var line = new Grid { ClipToBounds = true, Height = 22 };
        line.Children.Add(input);
        line.Children.Add(placeholder);

        field = AddressMotion.Card(line, 0, 24, .16, 8);
        field.Padding = new Thickness(21, 13, 21, 13);
        field.Height = FieldHeight;
        field.RenderTransform = shake;
        AutomationProperties.SetAutomationId(field, "LauncherField");
        panel.Children.Add(field);
        AutomationProperties.SetName(rows, "Launcher suggestions");
        ScrollViewer.SetHorizontalScrollBarVisibility(rows, ScrollBarVisibility.Disabled);
        list = AddressMotion.Card(rows, 5, 20, .14, 6);
        list.Margin = new Thickness(0, CardGap, 0, 0);
        list.Visibility = Visibility.Collapsed;
        AutomationProperties.SetAutomationId(list, "LauncherSuggestions");
        panel.Children.Add(list);

        pasteAndGo = new MenuItem { Header = "Paste and Go" };
        pasteAndGo.Click += (_, _) =>
        {
            if (ClipboardTarget() is { } target) Go(target.AbsoluteUri);
        };
        var menu = new ContextMenu();
        foreach (var command in new[] { ApplicationCommands.Cut, ApplicationCommands.Copy, ApplicationCommands.Paste })
            menu.Items.Add(new MenuItem { Command = command, CommandTarget = input });
        menu.Items.Add(pasteAndGo);
        menu.Items.Add(new Separator());
        menu.Items.Add(new MenuItem { Command = ApplicationCommands.SelectAll, CommandTarget = input });
        input.ContextMenu = menu;
        input.ContextMenuOpening += (_, _) => pasteAndGo.IsEnabled = ClipboardTarget() != null;
        input.TextChanged += (_, _) =>
        {
            if (syncing) return;
            if (input.CaretIndex < input.Text.Length) deleting = true;
            Type(input.Text);
        };
        input.PreviewKeyDown += (_, args) =>
        {
            var key = args.Key == Key.System ? args.SystemKey : args.Key;
            args.Handled = Take(key, Keyboard.Modifiers);
        };
        rows.PreviewMouseLeftButtonUp += (_, args) =>
        {
            if (ItemsControl.ContainerFromElement(rows, args.OriginalSource as DependencyObject) is ListBoxItem { Tag: Offer row })
            {
                args.Handled = true;
                row.Choose();
            }
        };
        PreviewMouseDown += (_, args) =>
        {
            if (field.IsMouseOver || list.IsMouseOver) return;
            args.Handled = true;
            Dismiss(true);
        };
        Loaded += (_, _) =>
        {
            Place();
            input.Focus();
            input.SelectAll();
        };
        Activated += (_, _) =>
        {
            if (IsLoaded && !closing) input.Focus();
        };
        Deactivated += (_, _) =>
        {
            if (!closing && !menu.IsOpen) Dismiss(false);
        };
        Closing += (_, _) => closing = true;
        Type(draft);
    }

    internal void RefreshLook() => Design.Apply(this, app.Prefs.Look);

    private static Uri? ClipboardTarget()
    {
        try { return Address.TryNavigate(Clipboard.GetText(), out var target) ? target : null; }
        catch (COMException) { return null; }
    }

    internal void Type(string text)
    {
        typed = text;
        Design.Use(field, Border.BorderBrushProperty, "Hairline");
        AutomationProperties.SetHelpText(input, "");
        Guess();
        SyncField();
        deleting = false;
    }

    private void SyncField()
    {
        var old = input.Text;
        var caret = input.CaretIndex;
        var completed = Completed;
        placeholder.Visibility = completed.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        if (completed == old) return;
        syncing = true;
        try
        {
            input.SetCurrentValue(TextBox.TextProperty, completed);
            if (completed != typed)
            {
                var start = completed.StartsWith(typed, StringComparison.OrdinalIgnoreCase) ? typed.Length : 0;
                input.Select(start, completed.Length - start);
                input.ScrollToHorizontalOffset(0);
            }
            else input.CaretIndex = old == typed ? caret : typed.Length;
        }
        finally
        {
            syncing = false;
        }
    }

    private void Guess()
    {
        pickedByTyping = false;
        ending = null;
        if (string.IsNullOrWhiteSpace(typed))
        {
            rows.SelectedIndex = -1;
            SetListVisible(false, fade: true);
            return;
        }
        rows.Items.Clear();
        var exact = app.Prefs.AddressBarCommands ? AddressCommands.Exact(typed, app.Prefs.UsesSpaces) : null;
        if (exact != null) Add(exact.Title, "", new(typed, () => Run(exact.Id)), "command");
        var visited = new HashSet<string>(StringComparer.Ordinal);
        var terms = Fuzzy.Words(typed.Trim());
        foreach (var (window, tab) in app.VisibleTabs(profile)
            .Where(item => Fuzzy.Rank(terms, item.Tab.Label + " " + Address.Pretty(item.Tab.Url)) >= 0).Take(3))
        {
            visited.Add(History.Identity(tab.Url));
            Add(tab.Label, "Switch to Tab", new(Editable(tab.Url), () =>
            {
                Finish();
                app.SelectLaunchedTab(window, tab);
            }), url: tab.Url);
        }
        var places = History.Places(Library, typed, app.Prefs.BookmarksAfterHistory, visitLibrary).ToList();
        if (exact == null && !deleting)
            ending = History.Completion(typed, places.Select(place => (place.Url, Library.Bookmarks.Any(item => item.Url == place.Url))));
        foreach (var place in places)
            if (visited.Add(History.Identity(place.Url)))
                Add(place.Label, Address.Pretty(place.Url), new(Editable(place.Url), () => Go(place.Url)), url: place.Url,
                    bookmarked: Library.Bookmarks.Any(item => item.Url == place.Url));
        var isAddress = Address.TryNavigate(typed, out _);
        if (exact == null && app.Prefs.ReturnTakesTop && ending == null && !isAddress && rows.Items.Count != 0)
        {
            rows.SelectedIndex = 0;
            pickedByTyping = true;
        }
        if (!isAddress) Add(typed, app.Prefs.Engine.Name, new(typed, SubmitWords), "search",
            url: SearchEngine.Expand(app.Prefs.Engine.Template, typed)?.AbsoluteUri);
        if (app.Prefs.AddressBarCommands && AddressCommands.Near(typed, app.Prefs.UsesSpaces) is { } near)
            Add(near.Title, "", new(near.Title, () => Run(near.Id)), "command");
        SetListVisible(rows.Items.Count != 0);

        static string Editable(string address) => Uri.TryCreate(address, UriKind.Absolute, out var uri)
            ? Address.Editable(uri) : address;
    }

    private void SetListVisible(bool visible, bool fade = false)
    {
        if (visible)
        {
            if (list.Visibility == Visibility.Visible && list.IsHitTestVisible) return;
            list.IsHitTestVisible = true;
            list.Visibility = Visibility.Visible;
            list.BeginAnimation(OpacityProperty, null);
            if (IsLoaded) AddressMotion.Appear(list, app.Prefs);
        }
        else if (fade && IsLoaded && list.Visibility == Visibility.Visible && AddressMotion.Animates(app.Prefs))
        {
            list.IsHitTestVisible = false;
            var transition = AddressMotion.Tween(list.Opacity, 0);
            transition.Completed += (_, _) =>
            {
                if (list.IsHitTestVisible) return;
                list.Visibility = Visibility.Collapsed;
                rows.Items.Clear();
            };
            list.BeginAnimation(OpacityProperty, transition);
        }
        else
        {
            list.IsHitTestVisible = false;
            list.Visibility = Visibility.Collapsed;
            rows.Items.Clear();
        }
    }

    private void Add(string label, string detail, Offer offer, string? glyph = null, string? url = null, bool bookmarked = false)
    {
        var row = new DockPanel();
        var mark = new Grid { Width = 14, Height = 14, Margin = new Thickness(0, 0, 10, 0) };
        if (Uri.TryCreate(url, UriKind.Absolute, out var address) && address.Scheme is "http" or "https" &&
            app.TileIcons.Cached(profile, address, Library) is { } icon)
            mark.Children.Add(new Image { Source = icon });
        else if (glyph != null) mark.Children.Add(AddressMotion.Glyph(glyph, 10));
        else
        {
            var plate = new Border { CornerRadius = new CornerRadius(3) };
            Design.Use(plate, Border.BackgroundProperty, "Tile");
            var initial = Design.Text(label.Length == 0 ? "" : System.Globalization.StringInfo.GetNextTextElement(label).ToUpperInvariant(),
                "Muted", 9);
            initial.HorizontalAlignment = HorizontalAlignment.Center;
            plate.Child = initial;
            mark.Children.Add(plate);
        }
        DockPanel.SetDock(mark, Dock.Left);
        row.Children.Add(mark);
        if (bookmarked)
        {
            var bookmark = Symbols.Draw("bookmark", size: 10);
            bookmark.Margin = new Thickness(10, 0, 0, 0);
            DockPanel.SetDock(bookmark, Dock.Right);
            row.Children.Add(bookmark);
        }
        if (detail.Length != 0)
        {
            var secondary = Design.Text(detail, "Muted", 12);
            secondary.MaxWidth = 210;
            secondary.Margin = new Thickness(10, 0, 0, 0);
            DockPanel.SetDock(secondary, Dock.Right);
            row.Children.Add(secondary);
        }
        row.Children.Add(Design.Text(label, "Ink", 13));
        var item = new ListBoxItem
        {
            Content = row, Template = RowFace.Value, Focusable = false, IsTabStop = false,
            HorizontalContentAlignment = HorizontalAlignment.Stretch, MinHeight = 34,
            Padding = new Thickness(12, 9, 12, 9), Tag = offer
        };
        AutomationProperties.SetName(item, detail.Length == 0 ? label : label + ", " + detail);
        rows.Items.Add(item);
    }

    private static ControlTemplate MakeRowFace()
    {
        var surface = new FrameworkElementFactory(typeof(Border), "Row");
        surface.SetValue(Border.BackgroundProperty, Brushes.Transparent);
        surface.SetValue(Border.CornerRadiusProperty, new CornerRadius(9));
        surface.SetBinding(Border.PaddingProperty,
            new Binding(nameof(Padding)) { RelativeSource = RelativeSource.TemplatedParent });
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        surface.AppendChild(presenter);
        var template = new ControlTemplate(typeof(ListBoxItem)) { VisualTree = surface };
        AddState(IsMouseOverProperty, "Hover");
        AddState(ListBoxItem.IsSelectedProperty, "Wash");
        return template;

        void AddState(DependencyProperty property, string key)
        {
            var trigger = new Trigger { Property = property, Value = true };
            trigger.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension(key), "Row"));
            template.Triggers.Add(trigger);
        }
    }

    internal bool Take(Key key, ModifierKeys modifiers = ModifierKeys.None)
    {
        if (key == Key.Escape || key == Key.W && modifiers == ModifierKeys.Control)
        {
            Dismiss(true);
            return true;
        }
        deleting = key is Key.Back or Key.Delete;
        if (deleting && modifiers == ModifierKeys.None && Completed != typed &&
            input.SelectionStart == (Completed.StartsWith(typed, StringComparison.OrdinalIgnoreCase) ? typed.Length : 0) &&
            input.SelectionStart + input.SelectionLength == input.Text.Length)
        {
            Type(typed);
            return true;
        }
        if (key is Key.Down or Key.Up or Key.Tab && rows.Items.Count > 0 && list.IsHitTestVisible &&
            modifiers is ModifierKeys.None or ModifierKeys.Shift)
        {
            var step = key == Key.Up || key == Key.Tab && modifiers == ModifierKeys.Shift ? -1 : 1;
            var next = rows.SelectedIndex == -1 && step == -1 ? rows.Items.Count - 1 : rows.SelectedIndex + step;
            pickedByTyping = false;
            rows.SelectedIndex = next < 0 || next >= rows.Items.Count ? -1 : next;
            if (rows.SelectedItem != null) rows.ScrollIntoView(rows.SelectedItem);
            SyncField();
            return true;
        }
        if (key == Key.Right && modifiers == ModifierKeys.None && Completed != typed &&
            input.SelectionStart > 0 && input.SelectionStart + input.SelectionLength == input.Text.Length)
        {
            Type(Completed);
            return true;
        }
        if (deleting && modifiers != ModifierKeys.None && input.Text != typed && input.SelectionLength > 0)
        {
            Type(typed);
            deleting = true;
        }
        if (key != Key.Enter) return false;
        if (string.IsNullOrWhiteSpace(typed)) return true;
        if (modifiers == ModifierKeys.Shift && app.Prefs.AlternateSearchEngine is { } shift)
        {
            if (SearchEngine.Expand(shift.Template, typed.Trim()) is { } destination) Go(destination.AbsoluteUri);
            else RefuseSearch();
        }
        else if (rows.SelectedItem is ListBoxItem { Tag: Offer row }) row.Choose();
        else if (app.Prefs.AddressBarCommands && AddressCommands.Exact(typed, app.Prefs.UsesSpaces) is { } exact) Run(exact.Id);
        else if (FinishedPlace is { } finished) Go(finished);
        else SubmitWords();
        return true;
    }

    private void RefuseSearch()
    {
        field.BorderBrush = SystemParameters.HighContrast ? SystemColors.HighlightBrush :
            new SolidColorBrush(Color.FromArgb(89, 255, 0, 0));
        AutomationProperties.SetHelpText(input, "This search engine could not open the search.");
        if (!AddressMotion.Animates(app.Prefs)) return;
        var animation = new DoubleAnimationUsingKeyFrames { FillBehavior = FillBehavior.Stop };
        double[] positions = [0, -6, 5, -4, 3, -2, 1, 0];
        for (var index = 0; index < positions.Length; index++)
            animation.KeyFrames.Add(new LinearDoubleKeyFrame(positions[index],
                KeyTime.FromTimeSpan(TimeSpan.FromMilliseconds(index * 70))));
        shake.BeginAnimation(TranslateTransform.XProperty, animation);
    }

    private void SubmitWords()
    {
        var value = typed.Trim();
        if (Address.OtherApp(value, _ => true) is { } protocol)
        {
            _ = HandOffTyped(protocol, value);
            return;
        }
        Go(Address.Destination(value, app.Prefs.Engine, Library.SiteSearches).AbsoluteUri);
    }

    private async Task HandOffTyped(Uri protocol, string value)
    {
        var opened = await App.OpenTypedProtocol(protocol);
        if (closing || typed.Trim() != value) return;
        if (opened) Finish();
        else Go(app.Prefs.Engine.Search(value).AbsoluteUri);
    }

    private void Run(string command)
    {
        Finish();
        app.RegularWindow(profile).ExecuteCommand(command);
    }

    private void Go(string url)
    {
        Finish();
        app.FromLauncher(profile, url);
    }

    private void Finish() => Dismiss(false, keepDraft: false);

    internal void Dismiss(bool handBack, bool keepDraft = true)
    {
        if (closing) return;
        this.keepDraft = keepDraft;
        closing = true;
        Close();
        if (handBack && HandsBack(true, previousProcess, (uint)Environment.ProcessId) &&
            GetWindowThreadProcessId(previous, out var current) != 0 && current == previousProcess)
            SetForegroundWindow(previous);
    }

    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(nint window, out uint process);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(nint window);
    [DllImport("user32.dll")] private static extern nint MonitorFromPoint(System.Drawing.Point point, uint flags);
    [DllImport("shcore.dll")] private static extern int GetDpiForMonitor(nint monitor, int type, out uint x, out uint y);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(nint window, nint after, int x, int y, int width, int height, uint flags);
}
