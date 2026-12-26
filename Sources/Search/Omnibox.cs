using System.Net.Http;
using System.Text.Json;
using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private static readonly HttpClient suggestionClient = new(new HttpClientHandler
    {
        UseCookies = false, AllowAutoRedirect = false
    }) { Timeout = TimeSpan.FromSeconds(4), MaxResponseContentBufferSize = 512 * 1024 };
    private CancellationTokenSource? addressLookup;
    private ListBox? addressOffers;
    private bool switchMode;
    private bool cyclingRecent;
    private bool launching;
    private string launchDraft = "";
    internal bool FloatingAddressVisible => address != null && addressFloating;
    internal bool Launching => launching;
    private record Offer(string Label, string Detail, Action Choose);

    private string? WordsToCarry() => address is { } field && !string.IsNullOrWhiteSpace(field.Text) &&
        (switchMode || launching || field.Text != FieldAddress()) ? field.Text : null;

    private string FieldAddress()
    {
        if (Active?.Url == Address.Blank) return Active.Draft;
        return Uri.TryCreate(Active?.Url, UriKind.Absolute, out var link) ? Address.Displayed(link) : "";
    }

    internal void LaunchNewTab()
    {
        if (launching) { DismissOverlay(); return; }
        var privateLaunch = Prefs.NewTabsPrivate && Active?.Private != true;
        if (!Prefs.FloatingNewTab || privateLaunch || Active is not { Url: not Address.Blank } || peek != null)
        {
            var home = Prefs.HomePage.Length == 0 ? Address.Blank : Address.Resolve(Prefs.HomePage, Prefs.Engine).AbsoluteUri;
            var fromDraft = privateLaunch && WordsToCarry() == null ? launchDraft : "";
            var opened = OpenTab(home, Active?.Private == true, focus: true);
            if (fromDraft.Length > 0 && opened.Url == Address.Blank)
            {
                opened.Draft = fromDraft;
                launchDraft = "";
            }
            return;
        }
        var words = WordsToCarry() ?? launchDraft;
        launchDraft = "";
        switchMode = false;
        addressFloating = true;
        OpenAddressBox("Search or enter an address", words, newTab: true);
    }

    internal void FocusAddress(bool floating)
    {
        if (peek is not null && !Prefs.KeepPeeksOpen) ClosePeek();
        var carry = WordsToCarry();
        switchMode = false;
        addressFloating = floating || !Prefs.AlwaysShowAddress || !Prefs.AddressAbovePage && (barHidden || icons) || addressAnchor is null;
        OpenAddressBox("Search or enter an address", carry ?? FieldAddress());
    }

    private void OpenSwitcher()
    {
        var carry = WordsToCarry();
        switchMode = true;
        addressFloating = true;
        OpenAddressBox("Switch tab", carry ?? "");
    }

    private void CycleRecent(int direction)
    {
        switchMode = true;
        addressFloating = true;
        OpenAddressBox("Switch tab", "", recent: true);
        if (direction < 0 || !Prefs.SwitcherLeavesOutPins || Active?.IsPin != true) MoveOffer(direction);
    }

    private void AcceptSwitcher()
    {
        if (addressOffers?.SelectedItem is ListBoxItem { Tag: Offer item }) item.Choose();
        else DismissOverlay();
    }

    private void OpenAddressBox(string title, string initial, bool recent = false, bool newTab = false)
    {
        DismissOverlay();
        cyclingRecent = recent;
        launching = newTab;
        var box = Design.Entry(title, initial);
        box.BorderThickness = new Thickness(0);
        box.Background = Brushes.Transparent;
        box.FontSize = addressFloating ? 17 : 13;
        box.Padding = addressFloating ? new Thickness(10, 7, 10, 7) : new Thickness(6, 3, 6, 3);
        address = box;
        UpdateHomeField();
        DataObject.AddCopyingHandler(box, (_, args) =>
        {
            if (switchMode || launching || args.IsDragDrop || !Uri.TryCreate(Active?.Url, UriKind.Absolute, out var link)) return;
            if (Address.Copied(box.Text, box.SelectionStart, box.SelectionLength, link, fullField: true) is { } original)
            {
                args.DataObject.SetData(DataFormats.UnicodeText, original);
                args.DataObject.SetData(DataFormats.Text, original);
            }
        });
        var stack = new StackPanel();
        stack.Children.Add(box);
        var offers = new ListBox
        {
            BorderThickness = new Thickness(0), Background = Brushes.Transparent, MaxHeight = 330,
            Focusable = false, Padding = new Thickness(0), Margin = new Thickness(0, 3, 0, 0)
        };
        AutomationProperties.SetName(offers, switchMode ? "Open tabs" : "Address suggestions");
        addressOffers = offers;
        stack.Children.Add(offers);
        var anchored = !addressFloating && addressAnchor is { IsLoaded: true };
        ShowCard(stack, anchored ? addressAnchor : null, addressFloating ? Omnibox.FieldWidth : 345, addressFloating, overAnchor: anchored);
        var editing = !switchMode && Active?.Url == Address.Blank ? Active : null;
        box.TextChanged += async (_, _) =>
        {
            if (editing != null && editing == Active && editing.Url == Address.Blank) editing.Draft = box.Text;
            await LoadOffers(box.Text);
        };
        box.PreviewKeyDown += (_, args) =>
        {
            if (args.Key is Key.Down or Key.Up || switchMode && args.Key == Key.Tab)
            {
                MoveOffer(args.Key == Key.Up || args.Key == Key.Tab && Keyboard.Modifiers.HasFlag(ModifierKeys.Shift) ? -1 : 1);
                args.Handled = true;
            }
            else if (args.Key == Key.Enter)
            {
                if (!switchMode && Keyboard.Modifiers.HasFlag(ModifierKeys.Control))
                {
                    SubmitAddress(box.Text, forceSearch: false, aside: true);
                    args.Handled = true;
                    return;
                }
                var shift = Keyboard.Modifiers.HasFlag(ModifierKeys.Shift);
                if (!switchMode && shift && SubmitAlternateSearch(box.Text))
                {
                    args.Handled = true;
                    return;
                }
                if (offers.SelectedItem is ListBoxItem { Tag: Offer item }) item.Choose();
                else if (!switchMode) SubmitAddress(box.Text, forceSearch: false);
                args.Handled = true;
            }
            else if (args.Key == Key.Tab && offers.Items.Count > 0 && !switchMode)
            {
                MoveOffer(1);
                args.Handled = true;
            }
        };
        offers.PreviewMouseLeftButtonUp += (_, args) =>
        {
            if (ItemsControl.ContainerFromElement(offers, args.OriginalSource as DependencyObject) is ListBoxItem { Tag: Offer item })
            {
                item.Choose();
                args.Handled = true;
            }
        };
        if (switchMode || initial.Length == 0 || newTab) _ = LoadOffers(initial);
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (address != box || closed) return;
            box.Focus();
            box.SelectAll();
        });
    }

    internal void SubmitAddress(string value, bool forceSearch, bool aside = false)
    {
        if (!aside && !forceSearch && Prefs.AddressBarCommands && AddressCommands.Exact(value) is { } command)
        {
            launching = false;
            DismissOverlay();
            ExecuteCommand(command.Id);
            return;
        }
        var index = value.IndexOf(' ');
        if (!forceSearch && index > 0 && Library.SiteSearches.TryGetValue(value[..index].Trim(), out var template) &&
            SearchEngine.Expand(template, value[(index + 1)..].Trim()) is { } site)
            CommitAddress(site.AbsoluteUri, aside);
        else
            CommitAddress(Address.Resolve(value, Prefs.Engine, forceSearch).AbsoluteUri, aside);
        ActivePage?.FocusPage();
    }

    private void CommitAddress(string url, bool aside = false)
    {
        if (!launching && !aside) { Navigate(url); return; }
        launching = false;
        launchDraft = "";
        var isPrivate = Active?.Private == true;
        DismissOverlay();
        var tab = aside ? browser.Open(url, isPrivate) : browser.LaunchTab(url, isPrivate);
        tab.Title = MarkdownFileName(url);
        Draw();
        app.Dirty();
    }

    internal bool SubmitAlternateSearch(string input)
    {
        if (Prefs.AlternateSearchEngine is not { } alternate) return false;
        CommitAddress(alternate.Search(input).AbsoluteUri);
        ActivePage?.FocusPage();
        return true;
    }

    private async Task LoadOffers(string text)
    {
        addressLookup?.Cancel();
        var cancellation = new CancellationTokenSource();
        addressLookup = cancellation;
        var token = cancellation.Token;
        try
        {
            if (!switchMode && text.TrimStart().StartsWith('>'))
            {
                var terms = Fuzzy.Words(text.TrimStart()[1..].Trim());
                var commands = Shortcuts.Select(command => (Command: command, Rank: Fuzzy.Rank(terms, command.Title)))
                    .Where(item => item.Rank >= 0).OrderByDescending(item => item.Rank).Take(12)
                    .Select(item => new Offer(item.Command.Title, Prefs.Shortcuts.GetValueOrDefault(item.Command.Id, item.Command.Default),
                        () => { DismissOverlay(); ExecuteCommand(item.Command.Id); }));
                SetOffers(commands, selectFirst: true);
                return;
            }
            if (switchMode)
            {
                var terms = Fuzzy.Words(text.Trim());
                var tabs = browser.Session.Spaces.SelectMany(space => space.Tabs.Select(tab => (Space: space, Tab: tab)))
                    .Where(entry => entry.Tab.Private == (Active?.Private == true) &&
                        (!cyclingRecent || !Prefs.SwitcherLeavesOutPins || !entry.Tab.IsPin) &&
                        (Fuzzy.Rank(terms, entry.Tab.Label) >= 0 || entry.Tab.Url.Contains(text, StringComparison.OrdinalIgnoreCase)))
                    .OrderByDescending(entry => entry.Tab.LastUsed)
                    .Take(30)
                    .Select(entry => new Offer(entry.Tab.Label, entry.Space.Name, () =>
                    {
                        DismissOverlay();
                        browser.SwitchSpace(entry.Space);
                        browser.Select(entry.Tab.SharedPinUrl is { } home
                            ? entry.Space.Tabs.First(tab => tab.SharedPinUrl == home) : entry.Tab);
                        Draw();
                        ActivePage?.FocusPage();
                        app.Dirty();
                    })).ToList();
                SetOffers(tabs, selectFirst: true);
                return;
            }

            var matches = Active?.Private == true ? [] : Library.Offers(text)
                .Select(match => new Offer(match.Label, Address.Display(match.Url), () => CommitAddress(match.Url))).ToList();
            var exact = Prefs.AddressBarCommands ? AddressCommands.Exact(text) : null;
            if (Prefs.AddressBarCommands)
                AddCommandOffers(matches, text, exact);
            SetOffers(matches);
            if (exact is not null || !Prefs.SearchSuggestions || Active?.Private == true || !Address.CanSuggest(text) ||
                SearchEngine.Expand(Prefs.Engine.Suggestions, text.Trim()) is not { } target ||
                target.Scheme != "https")
                return;

            await Task.Delay(250, token);
            using var response = await suggestionClient.GetAsync(target, token);
            if (!response.IsSuccessStatusCode) return;
            await using var stream = await response.Content.ReadAsStreamAsync(token);
            using var json = await JsonDocument.ParseAsync(stream, cancellationToken: token);
            var result = json.RootElement;
            if (result.ValueKind != JsonValueKind.Array || result.GetArrayLength() < 2 ||
                result[1].ValueKind != JsonValueKind.Array || token.IsCancellationRequested)
                return;
            foreach (var item in result[1].EnumerateArray().Where(item => item.ValueKind == JsonValueKind.String).Take(5))
            {
                var phrase = item.GetString()!;
                if (phrase.Length > 250) continue;
                matches.Add(new Offer(Address.Clean(phrase), Prefs.Engine.Name, () => SubmitAddress(phrase, true)));
            }
            if (!token.IsCancellationRequested) SetOffers(matches);
        }
        catch (Exception error) when (error is HttpRequestException or JsonException or OperationCanceledException) { }
        finally
        {
            if (addressLookup == cancellation) addressLookup = null;
            cancellation.Dispose();
        }
    }

    private void AddCommandOffers(List<Offer> items, string text, AddressCommands.Alias? exact)
    {
        var known = exact ?? AddressCommands.Near(text);
        if (known is not null)
        {
            var hint = Shortcuts.FirstOrDefault(shortcut => shortcut.Id == known.Id)?.Default ?? "";
            var offer = new Offer(known.Title, Prefs.Shortcuts.GetValueOrDefault(known.Id, hint), () => Run(known.Id));
            if (exact is not null) items.Insert(0, offer); else items.Add(offer);
        }
        var pageAvailable = ActivePage?.Core is not null;
        var commands = Shortcuts.Where(shortcut => shortcut.Id != known?.Id &&
            shortcut.Id is not ("address" or "switch" or "nextTab" or "previousTab") &&
            (pageAvailable || shortcut.Id is not ("reader" or "pip" or "find" or "hide" or "hidden" or "site" or "print" or "back" or "forward")) &&
            AddressCommands.MatchesMenuTitle(text, shortcut.Title))
            .Select(shortcut => new Offer(shortcut.Title, Prefs.Shortcuts.GetValueOrDefault(shortcut.Id, shortcut.Default),
                () => Run(shortcut.Id)));
        var pages = WpfSettings.PageNames
            .Where(page => AddressCommands.MatchesMenuTitle(text, page + " Settings"))
            .Select(page => new Offer(page + " Settings", "", () =>
            {
                DismissOverlay();
                ShowSettingsCategory(page);
            }));
        items.AddRange(commands.Concat(pages).Take(4));

        void Run(string id)
        {
            DismissOverlay();
            ExecuteCommand(id);
        }
    }

    private void SetOffers(IEnumerable<Offer> items, bool selectFirst = false)
    {
        if (addressOffers is not { } list) return;
        list.Items.Clear();
        foreach (var item in items)
        {
            var labels = new DockPanel();
            var detail = Design.Text(item.Detail, "Muted", 11.5);
            detail.MaxWidth = 160;
            detail.Margin = new Thickness(10, 0, 0, 0);
            DockPanel.SetDock(detail, Dock.Right);
            labels.Children.Add(detail);
            labels.Children.Add(Design.Text(item.Label));
            list.Items.Add(new ListBoxItem { Tag = item, Content = labels, Padding = new Thickness(7, 5, 7, 5),
                HorizontalContentAlignment = HorizontalAlignment.Stretch, Focusable = false });
        }
        list.Visibility = list.Items.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (selectFirst && list.Items.Count > 0) list.SelectedIndex = 0;
    }

    private void MoveOffer(int direction)
    {
        if (addressOffers is not { } list || list.Items.Count == 0)
            return;
        var current = list.SelectedIndex < 0 && direction < 0 ? 0 : list.SelectedIndex;
        list.SelectedIndex = (current + direction + list.Items.Count) % list.Items.Count;
        list.ScrollIntoView(list.SelectedItem);
    }

    private void ShowCard(FrameworkElement content, FrameworkElement? anchor = null, double width = 400, bool dim = false,
        bool overAnchor = false)
    {
        overlay.Children.Clear();
        overlay.Visibility = Visibility.Visible;
        overlay.Background = dim && Active?.Url != Address.Blank
            ? new SolidColorBrush(Color.FromArgb(29, 0, 0, 0)) : Brushes.Transparent;
        overlay.MouseDown -= OutsideCard;
        overlay.MouseDown += OutsideCard;
        var card = new Border
        {
            CornerRadius = new CornerRadius(11), BorderThickness = new Thickness(1), Padding = new Thickness(7),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top,
            Width = Math.Min(width, Math.Max(240, ActualWidth - 30)), MaxHeight = Math.Max(180, ActualHeight - 35),
            Margin = new Thickness(0, dim ? Math.Min(ActualHeight * .20, 130) : 33, 0, 0), Child = content,
            Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 21, ShadowDepth = 5, Opacity = .17 }
        };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        if (dim && address != null && anchor == null)
        {
            void PlaceField()
            {
                var column = !top && !barHidden && scene.ColumnDefinitions.Count == 3
                    ? scene.ColumnDefinitions[Grid.GetColumn(sidebar)].ActualWidth : 0;
                var blank = Active?.Url == Address.Blank;
                var onWindow = Prefs.FieldOnWindow && !blank;
                var inset = onWindow && Omnibox.ClearsColumn(ActualWidth, column) ? 0 : column;
                var left = Prefs.SidebarOnRight ? 0 : inset;
                var right = Prefs.SidebarOnRight ? inset : 0;
                var y = Omnibox.FieldTop(ActualHeight, blank ? Prefs.NewTabFieldHigh : onWindow);
                if ((blank || paneBorders.Count > 1 && !onWindow) &&
                    paneBorders.FirstOrDefault(pane => Equals(pane.Tag, Active?.Id))?.Child is FrameworkElement { IsLoaded: true } activePane)
                {
                    left = activePane.TranslatePoint(new Point(), root).X;
                    right = Math.Max(0, ActualWidth - left - activePane.ActualWidth);
                    y = activePane.TranslatePoint(new Point(), root).Y +
                        Omnibox.FieldTop(activePane.ActualHeight, blank && Prefs.NewTabFieldHigh);
                }
                card.Width = Omnibox.Width(ActualWidth - left - right);
                card.Margin = new Thickness(left, y, right, 0);
                card.MaxHeight = Math.Max(Omnibox.FieldHeight, ActualHeight - y - 10);
            }
            void Resize(object? sender, SizeChangedEventArgs args) => PlaceField();
            card.Loaded += (_, _) => { PlaceField(); SizeChanged += Resize; sidebar.SizeChanged += Resize; stage.SizeChanged += Resize; };
            card.Unloaded += (_, _) => { SizeChanged -= Resize; sidebar.SizeChanged -= Resize; stage.SizeChanged -= Resize; };
            PlaceField();
        }
        if (anchor?.IsLoaded == true && anchor.IsDescendantOf(root))
        {
            var origin = anchor.TranslatePoint(new Point(0, overAnchor ? -3 : anchor.ActualHeight + 3), root);
            card.HorizontalAlignment = HorizontalAlignment.Left;
            card.Margin = new Thickness(Math.Clamp(origin.X, 5, Math.Max(5, ActualWidth - card.Width - 8)),
                Math.Clamp(origin.Y, 5, Math.Max(5, ActualHeight - 185)), 0, 0);
        }
        overlay.Children.Add(card);
    }

    private void OutsideCard(object sender, MouseButtonEventArgs args)
    {
        if (args.OriginalSource == overlay) { DismissOverlay(); ActivePage?.FocusPage(); }
    }

    private void DismissOverlay()
    {
        if (launching) launchDraft = address?.Text ?? "";
        launching = false;
        cancelSpaceLook = null;
        addressLookup?.Cancel();
        cyclingRecent = false;
        address = null;
        UpdateHomeField();
        addressOffers = null;
        overlay.Visibility = Visibility.Collapsed;
        overlay.Children.Clear();
    }

    private void UpdateHomeField()
    {
        if (Active is not { Url: Address.Blank } tab ||
            paneBorders.FirstOrDefault(pane => Equals(pane.Tag, tab.Id))?.Child is not Grid
                { Tag: Button { Content: TextBlock label } resting }) return;
        resting.Visibility = FloatingAddressVisible ? Visibility.Hidden : Visibility.Visible;
        label.Text = tab.Draft.Length > 0 ? tab.Draft : "Search or enter an address";
    }

    internal string? AskText(string title, string initial, bool multiline = false)
    {
        var dialog = new Window
        {
            Owner = this, Title = title, Width = multiline ? 540 : 390, SizeToContent = SizeToContent.Height, ResizeMode = ResizeMode.NoResize,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, ShowInTaskbar = false
        };
        Design.Apply(dialog, Prefs.Look);
        Design.Use(dialog, BackgroundProperty, "Ground");
        var form = new StackPanel { Margin = new Thickness(15) };
        var input = Design.Entry(title, initial);
        if (multiline)
        {
            input.MinHeight = 165;
            input.MaxHeight = 380;
            input.AcceptsReturn = true;
            input.TextWrapping = TextWrapping.Wrap;
            input.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
            input.VerticalContentAlignment = VerticalAlignment.Top;
        }
        form.Children.Add(input);
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right,
            Margin = new Thickness(0, 9, 0, 0) };
        var cancel = Design.Button("Cancel", "Cancel", () => dialog.DialogResult = false);
        cancel.IsCancel = true;
        var save = Design.Button("Save", "Save", () => dialog.DialogResult = true, "Wash");
        save.IsDefault = true;
        buttons.Children.Add(cancel);
        buttons.Children.Add(save);
        form.Children.Add(buttons);
        dialog.Content = form;
        dialog.Loaded += (_, _) => { input.Focus(); input.SelectAll(); };
        return dialog.ShowDialog() == true ? input.Text.Trim() : null;
    }
}
