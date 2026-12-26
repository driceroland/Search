using System.Net.Http;
using System.Windows.Automation;
using System.Windows.Data;
using System.Windows.Documents;
using System.Windows.Media.Effects;
using System.Windows.Threading;

namespace Search.Windows;

internal sealed partial class BrowserWindow
{
    private CancellationTokenSource? addressLookup;
    private ListBox? addressOffers;
    private bool switchMode;
    private bool cyclingRecent;
    private bool launching;
    private string launchDraft = "";
    private History.Ending? completion;
    private SearchSite? siteOffer, siteChip;
    private Button? siteButton, siteBadge;
    private TextBlock? addressPrompt, switcherNote;
    private Border? addressSurface;
    private StackPanel? addressStack;
    private string addressDraft = "";
    private bool previewingOffer;
    private bool deletingAddress;
    private CompletionText? hint;

    // Keep the suggested suffix outside TextBox.Text so selecting and copying never include it.
    private sealed class CompletionText(TextBox field) : Adorner(field)
    {
        internal string Suffix { get; set; } = "";

        protected override void OnRender(DrawingContext drawing)
        {
            if (Suffix.Length == 0 || !field.IsKeyboardFocused || field.SelectionLength != 0 ||
                field.CaretIndex != field.Text.Length) return;
            var caret = field.GetRectFromCharacterIndex(field.CaretIndex);
            if (caret.IsEmpty || caret.X >= field.ActualWidth) return;
            var text = new FormattedText(Suffix, System.Globalization.CultureInfo.CurrentUICulture,
                FlowDirection.LeftToRight, new Typeface(field.FontFamily, field.FontStyle, field.FontWeight, field.FontStretch),
                field.FontSize, field.Foreground, VisualTreeHelper.GetDpi(field).PixelsPerDip);
            drawing.PushClip(new RectangleGeometry(new Rect(0, 0, field.ActualWidth, field.ActualHeight)));
            drawing.PushOpacity(.48);
            drawing.DrawText(text, new Point(caret.X, caret.Y + (caret.Height - text.Height) / 2));
            drawing.Pop();
            drawing.Pop();
        }
    }

    private void SetCompletion(History.Ending? value)
    {
        completion = value;
        if (hint == null) return;
        hint.Suffix = value?.Suffix ?? "";
        hint.InvalidateVisual();
    }
    internal bool FloatingAddressVisible => address != null && addressFloating;
    internal bool Launching => launching;
    internal enum OfferKind { Place, Bookmark, Open, Pin, Search, Searched, Command, Blank, Extension }
    private record Offer(string Label, string Detail, Action Choose, OfferKind Kind = OfferKind.Place,
        string? Url = null, string? Preview = null);

    private string? WordsToCarry() => address != null && !string.IsNullOrWhiteSpace(addressDraft) &&
        (switchMode || launching || addressDraft != FieldAddress()) ? addressDraft : null;

    private string FieldAddress()
    {
        if (peek != null && Uri.TryCreate(peek.Tab.Url, UriKind.Absolute, out var shown)) return Address.Displayed(shown);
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
        var carry = WordsToCarry();
        switchMode = false;
        addressFloating = floating || !Prefs.AlwaysShowAddress || !Prefs.AddressAbovePage && (barHidden || icons) ||
            (PaneAddressAnchor ?? addressAnchor) is null;
        OpenAddressBox("Search or enter an address", carry ?? FieldAddress());
        peekInField = carry == null ? peek : null;
    }

    private void OpenSwitcher()
    {
        if (switchMode && address != null) { DismissOverlay(); (peek ?? ActivePage)?.FocusPage(); return; }
        var carry = WordsToCarry();
        addressFloating = true;
        OpenAddressBox("Switch tab", carry ?? "", switching: true);
    }

    private void OpenAddressBox(string title, string initial, bool newTab = false, bool switching = false)
    {
        DismissOverlay();
        launching = newTab;
        switchMode = switching;
        addressDraft = initial;
        var barAnchor = PaneAddressAnchor ?? addressAnchor;
        var anchored = !addressFloating && barAnchor is { IsLoaded: true, IsVisible: true };
        addressFloating = !anchored;
        var box = Design.Entry(title, initial);
        box.BorderThickness = new Thickness(0);
        box.Background = Brushes.Transparent;
        box.MinHeight = 0;
        box.FontSize = anchored ? 12 : Omnibox.FieldFontSize;
        box.FontFamily = Design.SmallText;
        if (!anchored && !SystemParameters.HighContrast)
            box.CaretBrush = new SolidColorBrush(Design.IsDark(Prefs.Look) ? Color.FromRgb(10, 132, 255) : Color.FromRgb(0, 122, 255));
        box.Padding = new Thickness(2, 0, 4, 0);
        box.FlowDirection = FlowDirection.LeftToRight;
        box.SelectionOpacity = SystemParameters.HighContrast ? 1 : .15;
        if (SystemParameters.HighContrast)
        {
            box.SelectionBrush = SystemColors.HighlightBrush;
            box.SelectionTextBrush = SystemColors.HighlightTextBrush;
        }
        else Design.Use(box, TextBox.SelectionBrushProperty, "Ink");
        AutomationProperties.SetAutomationId(box, "AddressEditor");
        address = box;
        UpdateHomeField();
        box.Loaded += (_, _) =>
        {
            if (address != box || AdornerLayer.GetAdornerLayer(box) is not { } layer) return;
            hint = new CompletionText(box) { IsHitTestVisible = false, Suffix = completion?.Suffix ?? "" };
            layer.Add(hint);
        };
        box.SelectionChanged += (_, _) => hint?.InvalidateVisual();
        box.IsKeyboardFocusedChanged += (_, _) => hint?.InvalidateVisual();
        box.PreviewMouseWheel += (_, args) =>
        {
            if (!box.IsKeyboardFocused || box.ExtentWidth <= box.ViewportWidth) return;
            box.ScrollToHorizontalOffset(Math.Clamp(box.HorizontalOffset - args.Delta / 3d, 0, box.ExtentWidth - box.ViewportWidth));
            args.Handled = true;
        };
        DataObject.AddCopyingHandler(box, (_, args) =>
        {
            if (switchMode || launching || args.IsDragDrop ||
                !Uri.TryCreate((peekInField?.Tab ?? Active)?.Url, UriKind.Absolute, out var link)) return;
            if (Address.Copied(box.Text, box.SelectionStart, box.SelectionLength, link, fullField: true) is { } original)
            {
                args.DataObject.SetData(DataFormats.UnicodeText, original);
                args.DataObject.SetData(DataFormats.Text, original);
            }
        });
        AddAddressContextMenu(box);
        var stack = new StackPanel();
        addressStack = stack;
        var editor = new DockPanel { LastChildFill = true };
        siteBadge = Design.Button("", "Stop searching this site", ClearSiteSearch, "Wash");
        siteBadge.MinHeight = siteBadge.Height = 22;
        siteBadge.Padding = new Thickness(8, 0, 8, 0);
        siteBadge.Margin = new Thickness(0, 0, 6, 0);
        siteBadge.Tag = new CornerRadius(7);
        siteBadge.MaxWidth = 160;
        siteBadge.Focusable = false;
        siteBadge.Visibility = Visibility.Collapsed;
        AutomationProperties.SetAutomationId(siteBadge, "AddressSiteChip");
        DockPanel.SetDock(siteBadge, Dock.Left);
        editor.Children.Add(siteBadge);
        var entry = new Grid { ClipToBounds = true };
        editor.Children.Add(entry);
        entry.Children.Add(box);
        addressPrompt = Design.Text("", "Ink");
        addressPrompt.FontFamily = box.FontFamily;
        addressPrompt.Margin = new Thickness(2, 0, 4, 0);
        addressPrompt.Opacity = SystemParameters.HighContrast ? 1 : .3;
        addressPrompt.VerticalAlignment = VerticalAlignment.Center;
        addressPrompt.IsHitTestVisible = false;
        addressPrompt.SetBinding(TextBlock.FontSizeProperty, new Binding(nameof(FontSize)) { Source = box });
        entry.Children.Add(addressPrompt);

        var suggestions = new StackPanel();
        siteButton = Design.Button(Design.Text(""), "Search a site", () =>
            TakeSiteOffer());
        siteButton.Padding = new Thickness(12, 9, 12, 9);
        siteButton.Tag = new CornerRadius(9);
        siteButton.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        siteButton.Focusable = false;
        siteButton.Visibility = Visibility.Collapsed;
        AutomationProperties.SetAutomationId(siteButton, "AddressSiteOffer");
        suggestions.Children.Add(siteButton);
        var offers = new ListBox
        {
            BorderThickness = new Thickness(0), Background = Brushes.Transparent, MaxHeight = 330,
            Focusable = false, IsTabStop = false, Padding = new Thickness(0), Visibility = Visibility.Collapsed
        };
        ScrollViewer.SetHorizontalScrollBarVisibility(offers, ScrollBarVisibility.Disabled);
        ScrollViewer.SetVerticalScrollBarVisibility(offers, ScrollBarVisibility.Auto);
        AutomationProperties.SetName(offers, switchMode ? "Open tabs" : "Address suggestions");
        addressOffers = offers;
        suggestions.Children.Add(offers);
        var note = Design.Text("", "Muted", 13);
        note.Margin = new Thickness(12, 9, 12, 9);
        note.Visibility = Visibility.Collapsed;
        suggestions.Children.Add(note);
        switcherNote = switching ? note : null;
        var popup = MakeAddressSuggestions(suggestions, anchored);
        if (anchored)
            ShowInlineAddress(barAnchor!, box, editor, popup);
        else
            ShowFloatingAddress(stack, box, editor, popup);
        var editing = !switchMode && !newTab && Active?.Url == Address.Blank ? Active : null;
        box.TextChanged += (_, _) =>
        {
            UpdateAddressPrompt();
            if (previewingOffer || address != box) return;
            addressDraft = box.Text;
            if (editing != null && editing == Active && editing.Url == Address.Blank) editing.Draft = box.Text;
            _ = LoadOffers(box.Text, !deletingAddress);
        };
        if (!anchored) InstallHomeSites(stack, box);
        box.PreviewKeyDown += (_, args) =>
        {
            deletingAddress = args.Key is Key.Back or Key.Delete;
            var key = args.Key == Key.System ? args.SystemKey : args.Key;
            args.Handled = AddressKey(key, Keyboard.Modifiers);
            if (deletingAddress)
                _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () => deletingAddress = false);
        };
        offers.PreviewMouseLeftButtonDown += (_, args) =>
        {
            if (ItemsControl.ContainerFromElement(offers, args.OriginalSource as DependencyObject) is ListBoxItem)
                args.Handled = true;
        };
        offers.PreviewMouseLeftButtonUp += (_, args) =>
        {
            if (ItemsControl.ContainerFromElement(offers, args.OriginalSource as DependencyObject) is ListBoxItem { Tag: Offer item })
            {
                item.Choose();
                args.Handled = true;
            }
        };
        UpdateAddressPrompt();
        // A restored draft was assigned before TextChanged was attached.
        if (switchMode || initial.Length == 0 || newTab || editing != null || initial != FieldAddress())
            _ = LoadOffers(initial);
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (address != box || closed) return;
            box.Focus();
            if (editing != null && initial == editing.Draft && initial.Length > 0) box.CaretIndex = box.Text.Length;
            else box.SelectAll();
        });
    }

    private void TakeSiteOffer()
    {
        if (siteOffer == null || address == null) return;
        siteChip = siteOffer;
        if (address.Text.Length == 0) _ = LoadOffers("");
        else address.Clear();
        address.Focus();
    }

    private void ClearSiteSearch()
    {
        siteChip = null;
        if (address == null) return;
        ShowOfferPreview(null);
        _ = LoadOffers(addressDraft);
        address.Focus();
    }

    private void UpdateAddressPrompt()
    {
        if (addressPrompt == null || address == null) return;
        addressPrompt.Text = siteChip is { } site ? "Search " + site.Name :
            switchMode ? "Switch to an open tab" : !addressFloating || Active?.Url == Address.Blank ? "Enter a web address" :
            launching ? "New tab: enter a web address" : "This tab: enter a web address";
        addressPrompt.Visibility = address.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        AutomationProperties.SetItemStatus(address, addressPrompt.Text);
    }

    private void AddAddressContextMenu(TextBox box)
    {
        var menu = new ContextMenu();
        var pasteAndGo = new MenuItem { Header = "Paste and Go" };
        menu.Opened += (_, _) => pasteAndGo.Visibility =
            address == box && ClipboardAddress() != null ? Visibility.Visible : Visibility.Collapsed;
        pasteAndGo.Click += (_, _) =>
        {
            if (address != box || ClipboardAddress() is not { } target) return;
            if (switchMode && Active?.Url != Address.Blank) launching = true;
            CommitAddress(target.AbsoluteUri);
        };
        foreach (var command in new[] { ApplicationCommands.Cut, ApplicationCommands.Copy, ApplicationCommands.Paste })
            menu.Items.Add(new MenuItem { Command = command, CommandTarget = box });
        menu.Items.Add(pasteAndGo);
        menu.Items.Add(new Separator());
        menu.Items.Add(new MenuItem { Command = ApplicationCommands.SelectAll, CommandTarget = box });
        box.ContextMenu = menu;

        static Uri? ClipboardAddress()
        {
            try
            {
                return Address.TryNavigate(Clipboard.GetText(), out var target) && target.Scheme is "http" or "https" ? target : null;
            }
            catch (System.Runtime.InteropServices.COMException) { return null; }
        }
    }

    internal bool AddressKey(Key key, ModifierKeys modifiers = ModifierKeys.None)
    {
        if (address is not { } box || addressOffers is not { } offers) return false;
        if (FocusHomeSite(key, modifiers)) return true;
        if (key == Key.Tab && modifiers == ModifierKeys.None && siteOffer != null) { TakeSiteOffer(); return true; }
        if (key == Key.Back && box.Text.Length == 0 && siteChip != null)
        {
            ClearSiteSearch();
            return true;
        }
        if (box.Text != addressDraft && box.SelectionLength > 0 &&
            box.SelectionStart + box.SelectionLength == box.Text.Length)
        {
            if (key is Key.Back or Key.Delete)
            {
                offers.SelectedIndex = -1;
                ShowOfferPreview(null);
                if (modifiers == ModifierKeys.None) return true;
            }
            if (key == Key.Right && modifiers == ModifierKeys.None)
            {
                addressDraft = box.Text;
                box.CaretIndex = box.Text.Length;
                _ = LoadOffers(addressDraft);
                return true;
            }
        }
        if (completion is { } ending && box.SelectionLength == 0 && box.CaretIndex == box.Text.Length)
        {
            if (key is Key.Tab or Key.Right && modifiers == ModifierKeys.None)
            {
                box.Text += ending.Suffix;
                box.CaretIndex = box.Text.Length;
                return true;
            }
            if (key == Key.Delete && modifiers == ModifierKeys.None) { SetCompletion(null); return true; }
        }
        if (key is Key.Down or Key.Up && modifiers == ModifierKeys.None ||
            key == Key.Tab && modifiers is ModifierKeys.None or ModifierKeys.Shift && (switchMode || offers.Items.Count > 0))
        {
            MoveOffer(key == Key.Up || key == Key.Tab && modifiers.HasFlag(ModifierKeys.Shift) ? -1 : 1);
            return true;
        }
        if (key != Key.Enter) return false;
        if (!switchMode && modifiers.HasFlag(ModifierKeys.Control))
            SubmitAddress(addressDraft, forceSearch: false, aside: true, front: modifiers.HasFlag(ModifierKeys.Shift));
        else if (!switchMode && modifiers.HasFlag(ModifierKeys.Shift) && SubmitAlternateSearch(addressDraft))
            return true;
        else if (offers.SelectedItem is ListBoxItem { Tag: Offer item }) item.Choose();
        else if (completion != null && box.SelectionLength == 0 && box.CaretIndex == box.Text.Length)
            CommitAddress(completion.Url);
        else if (!switchMode) SubmitAddress(addressDraft, forceSearch: false);
        else if (string.IsNullOrWhiteSpace(addressDraft)) { DismissOverlay(); (peek ?? ActivePage)?.FocusPage(); }
        else SubmitSwitcherFallback(addressDraft);
        return true;
    }

    private void SubmitSwitcherFallback(string words)
    {
        if (Active?.Url != Address.Blank) launching = true;
        SubmitAddress(words, forceSearch: false);
    }

    internal void SubmitAddress(string value, bool forceSearch, bool aside = false, bool front = false)
    {
        if (address != null && string.IsNullOrWhiteSpace(value))
        {
            RefuseAddress("Enter a web address or search first.");
            return;
        }
        if (siteChip != null)
        {
            if (siteChip.Url(value) is { } site) CommitAddress(site.AbsoluteUri, aside, front: front);
            return;
        }
        if (!aside && !switchMode && !forceSearch && Prefs.AddressBarCommands &&
            AddressCommands.Exact(value, Prefs.UsesSpaces) is { } command)
        {
            RunAddressCommand(command.Id);
            return;
        }
        if (!forceSearch && Address.OtherApp(value, _ => true) is { } protocol)
        {
            _ = HandOffTyped(protocol, value, aside, front);
            return;
        }
        var destination = forceSearch ? Address.Resolve(value, Prefs.Engine, true) :
            Address.Destination(value, Prefs.Engine, Library.SiteSearches);
        CommitAddress(destination.AbsoluteUri, aside,
            !forceSearch && HTTPSGuess.WasGuessed(value, destination) ? destination : null, front);
        (peek ?? ActivePage)?.FocusPage();
    }

    private async Task HandOffTyped(Uri protocol, string value, bool aside, bool front)
    {
        var editor = address;
        var page = Active;
        var opened = await App.OpenTypedProtocol(protocol);
        if (closed || page != Active || address != editor || editor != null && addressDraft != value) return;
        if (!opened) { SubmitAddress(value, forceSearch: true, aside, front); return; }
        launching = false;
        DismissOverlay();
    }

    private void CommitAddress(string url, bool aside = false, Uri? guess = null, bool front = false)
    {
        if (Address.IsInternal(url))
        {
            launching = false;
            launchDraft = "";
            DismissOverlay();
            Navigate(url);
            return;
        }
        if (!launching && !aside && peekInField != null && peekInField == peek &&
            Uri.TryCreate(url, UriKind.Absolute, out var link) && link.Scheme is "http" or "https")
        {
            DismissOverlay();
            if (guess != null) MarkHTTPSGuess(peek.Tab, guess);
            peek.Navigate(Address.WithoutCredentials(link));
            peek.FocusPage();
            return;
        }
        if (!launching && !aside) { Navigate(url, guess); return; }
        var newTab = launching;
        launching = false;
        launchDraft = "";
        var isPrivate = Active?.Private == true;
        DismissOverlay();
        if (aside && !newTab)
        {
            OpenTab(url, isPrivate, foreground: front, guess: guess);
            return;
        }
        var tab = browser.LaunchTab(url, isPrivate);
        if (guess != null) MarkHTTPSGuess(tab, guess);
        tab.Title = MarkdownFileName(url);
        Draw();
        app.Dirty();
    }

    internal bool SubmitAlternateSearch(string input)
    {
        if (Prefs.AlternateSearchEngine is not { } alternate) return false;
        if (SearchEngine.Expand(alternate.Template, input.Trim()) is not { } destination)
        {
            RefuseAddress("This search engine could not open the search.");
            return true;
        }
        CommitAddress(destination.AbsoluteUri);
        (peek ?? ActivePage)?.FocusPage();
        return true;
    }

    private async Task LoadOffers(string text, bool complete = true)
    {
        SetCompletion(null);
        if (address != null) AutomationProperties.SetHelpText(address, "");
        if (addressSurface != null)
            Design.Use(addressSurface, Border.BorderBrushProperty, addressFloating ? "Hairline" : "Hover");
        addressLookup?.Cancel();
        var cancellation = new CancellationTokenSource();
        addressLookup = cancellation;
        var token = cancellation.Token;
        try
        {
            siteOffer = switchMode || siteChip != null ? null : SiteSearch.Match(text, Library.SiteSearches,
                Active?.Private == true ? null : Library.History, Active?.Private == true ? null : Library.LearnedSearches);
            PaintAddressSite();
            if (siteChip is { } chip)
            {
                var offers = new List<Offer>();
                if (chip.Url(text) is { } query)
                    offers.Add(new Offer(text.Trim(), "", () => CommitAddress(query.AbsoluteUri), OfferKind.Search, query.AbsoluteUri));
                if (Active?.Private != true)
                    foreach (var past in SiteSearch.Past(chip, Library.History).Where(word =>
                        word.StartsWith(text.Trim(), StringComparison.OrdinalIgnoreCase) &&
                        !word.Equals(text.Trim(), StringComparison.OrdinalIgnoreCase)).Take(text.Trim().Length == 0 ? 5 : 3))
                        if (chip.Url(past) is { } url)
                            offers.Add(new Offer(past, "", () => CommitAddress(url.AbsoluteUri), OfferKind.Searched, url.AbsoluteUri));
                SetOffers(offers);
                await SuggestWords(offers, text, token);
                return;
            }
            if (!switchMode && Prefs.AddressBarCommands && text.TrimStart().StartsWith('>'))
            {
                var terms = Fuzzy.Words(text.TrimStart()[1..].Trim());
                var commands = Shortcuts.Where(OfferCommand).Select(command => (Command: command, Rank: Fuzzy.Rank(terms, command.Title)))
                    .Where(item => item.Rank >= 0).OrderByDescending(item => item.Rank).Take(12)
                    .Select(item => new Offer(item.Command.Title, Prefs.Shortcuts.GetValueOrDefault(item.Command.Id, item.Command.Default),
                        () => RunAddressCommand(item.Command.Id), OfferKind.Command));
                SetOffers(commands, selectFirst: true);
                return;
            }
            if (switchMode)
            {
                var words = text.Trim();
                var tabs = browser.Session.Spaces.SelectMany(space => space.Tabs.Select(tab => (Space: space, Tab: tab)))
                    .Where(entry => entry.Tab != Active && entry.Tab.Url != Address.Blank &&
                        !browser.Hides(entry.Tab) && entry.Tab.Private == (Active?.Private == true) &&
                        MatchesSwitcher(entry.Tab, words))
                    .OrderByDescending(entry => entry.Tab.LastUsed)
                    .Take(words.Length == 0 ? 6 : 3)
                    .Select(entry => new Offer(entry.Tab.Label, Address.Pretty(entry.Tab.Url), () =>
                    {
                        DismissOverlay();
                        browser.SwitchSpace(entry.Space);
                        TakeLiveTwin(entry.Tab);
                        browser.Select(entry.Tab.SharedPinUrl is { } home
                            ? entry.Space.Tabs.First(tab => tab.SharedPinUrl == home) : entry.Tab);
                        Draw();
                        ActivePage?.FocusPage();
                        app.Dirty();
                    }, entry.Tab.IsPin ? OfferKind.Pin : OfferKind.Open, entry.Tab.Url)).ToList();
                if (words.Length != 0 && MakeSwitcherFallback(words) is { } fallback) tabs.Add(fallback);
                if (switcherNote != null)
                {
                    switcherNote.Text = words.Length == 0 ? "No other tabs open" : "No open tab matches";
                    switcherNote.Visibility = tabs.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
                }
                SetOffers(tabs, selectFirst: true);
                return;
            }

            if (string.IsNullOrWhiteSpace(text))
            {
                var start = new List<Offer>();
                if (launching)
                {
                    start.Add(new Offer("Open blank tab", "", () => RunAddressCommand("blankTab"), OfferKind.Blank));
                    if (Prefs.RecentInNewTab && Active?.Private != true)
                    {
                        foreach (var visit in History.Recent(Library.History, browser.Space.Tabs, isPrivate: false))
                            start.Add(Place(visit.Title, visit.Url));
                    }
                }
                SetOffers(start, selectFirst: launching);
                return;
            }

            var matches = new List<Offer>();
            var candidates = new List<(string Url, bool Bookmark)>();
            var exact = Prefs.AddressBarCommands ? AddressCommands.Exact(text, Prefs.UsesSpaces) : null;
            var shown = new HashSet<string>(StringComparer.Ordinal);
            if (launching && Prefs.FindOpenTabsOnLaunch)
            {
                foreach (var tab in History.TabOffers(text, browser.DrawnTabs, Active))
                {
                    shown.Add(History.Identity(tab.Url));
                    var pretty = Address.Pretty(tab.Url);
                    if (complete && matches.Count == 0 && exact == null && text.Length < pretty.Length &&
                        pretty.StartsWith(text, StringComparison.OrdinalIgnoreCase))
                        SetCompletion(new(pretty[text.Length..], tab.Url));
                    matches.Add(new Offer(tab.Label, pretty, () =>
                    {
                        if (!browser.Space.Tabs.Contains(tab)) return;
                        launching = false;
                        launchDraft = "";
                        Select(tab);
                    }, tab.IsPin ? OfferKind.Pin : OfferKind.Open, tab.Url));
                }
            }
            var hasTab = matches.Count > 0;
            var searches = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (Active?.Private != true)
                foreach (var place in Library.Offers(text, Prefs.BookmarksAfterHistory))
                    if (shown.Add(History.Identity(place.Url)))
                    {
                        var bookmark = Library.Bookmarks.Any(item => item.Url == place.Url);
                        if (!bookmark && PriorSearch(place.Url) is { } past)
                        {
                            if (past.Template == Prefs.Engine.Template && past.Words.Equals(text.Trim(), StringComparison.OrdinalIgnoreCase) ||
                                !searches.Add(past.Template + " " + past.Words)) continue;
                            matches.Add(new Offer(past.Words, past.Name, () => CommitAddress(place.Url), OfferKind.Searched, place.Url));
                            continue;
                        }
                        candidates.Add((place.Url, bookmark || text.Length == 1 &&
                            !Library.History.Any(visit => visit.Key == History.Identity(place.Url))));
                        matches.Add(Place(place.Label, place.Url, bookmark));
                    }
            if (complete && !hasTab && exact == null) SetCompletion(History.Completion(text, candidates));
            var isAddress = Address.TryNavigate(text.Trim(), out _);
            var pick = hasTab || Prefs.ReturnTakesTop && matches.Count > 0 && !isAddress && completion == null;
            if (!isAddress)
                AddSearchOffers(matches, text);
            if (Prefs.AddressBarCommands && (matches.Count != 0 || exact != null))
                AddCommandOffers(matches, text, exact);
            SetOffers(matches, selectFirst: exact == null && pick);
            if (exact == null) await SuggestWords(matches, text, token);
        }
        catch (Exception error) when (error is HttpRequestException or OperationCanceledException or IOException) { }
        finally
        {
            if (addressLookup == cancellation) addressLookup = null;
            cancellation.Dispose();
        }
    }

    private static bool MatchesSwitcher(Tab tab, string words) =>
        words.Length == 0 || tab.Label.Contains(words, StringComparison.OrdinalIgnoreCase) ||
        (string.IsNullOrEmpty(tab.Name) && tab.Title?.Contains(words, StringComparison.OrdinalIgnoreCase) == true) ||
        Address.Pretty(tab.Url).Contains(words, StringComparison.OrdinalIgnoreCase);

    private Offer? MakeSwitcherFallback(string words)
    {
        var isAddress = Address.TryNavigate(words, out var link);
        var target = isAddress ? link : SearchEngine.Expand(Prefs.Engine.Template, words);
        if (target == null) return null;
        var where = Active?.Url == Address.Blank ? "this tab" : "a new tab";
        return new Offer(Address.Clean(words), (isAddress ? "Open in " : "Search in ") + where, () => SubmitSwitcherFallback(words),
            isAddress ? OfferKind.Place : OfferKind.Search, target.AbsoluteUri);
    }

    private async Task SuggestWords(List<Offer> matches, string text, CancellationToken token)
    {
        if (EngineSuggest.Question(text, Prefs, Active?.Private == true, Library.SiteSearches, siteChip, app.IsTest)
            is not { } target) return;
        var phrases = await EngineSuggest.Ask(target, text, token);
        if (token.IsCancellationRequested || addressOffers is not { } current || addressDraft != text ||
            phrases.Count == 0 || !Prefs.SearchSuggestions) return;
        var shown = matches.Select(match => match.Label).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var phrase in phrases)
            if (shown.Add(phrase))
            {
                var targetUrl = siteChip is { } chip ? chip.Url(phrase) : SearchEngine.Expand(Prefs.Engine.Template, phrase);
                if (targetUrl != null)
                    current.Items.Add(MakeOfferRow(new Offer(Address.Clean(phrase), "",
                        () => CommitAddress(targetUrl.AbsoluteUri), OfferKind.Search, targetUrl.AbsoluteUri)));
            }
        current.Visibility = current.Items.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
    }

    private Offer Place(string title, string url, bool bookmarked = false)
    {
        var (lead, detail) = Omnibox.PlaceWords(title, Address.Pretty(url));
        var preview = Uri.TryCreate(url, UriKind.Absolute, out var address) ? Address.Editable(address) : url;
        return new Offer(lead, detail, () => CommitAddress(url), bookmarked ? OfferKind.Bookmark : OfferKind.Place, url, preview);
    }

    private void AddSearchOffers(List<Offer> matches, string text)
    {
        var words = Address.Clean(text);
        if (Keyword.Match(text, Library.SiteSearches) is { } keyword &&
            SearchEngine.Expand(keyword.Template, keyword.Words) is { } destination)
        {
            var prefix = text.TrimStart().Split((char[]?)null, 2)[0] + " ";
            var name = prefix.TrimEnd();
            var site = SiteSearch.Shortcuts(Library.SiteSearches).FirstOrDefault(candidate =>
                candidate.Aliases.Contains(name, StringComparer.OrdinalIgnoreCase)) ??
                new SearchSite(name, SiteSearch.BareHost(keyword.Template) ?? name, keyword.Template);
            matches.Add(new Offer(words, site.Name, () => CommitAddress(destination.AbsoluteUri), OfferKind.Search, destination.AbsoluteUri));
            if (Active?.Private == true) return;
            foreach (var past in SiteSearch.Past(site, Library.History).Where(word =>
                word.StartsWith(keyword.Words, StringComparison.OrdinalIgnoreCase) &&
                !word.Equals(keyword.Words, StringComparison.OrdinalIgnoreCase)).Take(3))
                if (site.Url(past) is { } found)
                    matches.Add(new Offer(prefix + past, "", () => CommitAddress(found.AbsoluteUri), OfferKind.Searched, found.AbsoluteUri));
            return;
        }
        matches.Add(new Offer(words, Prefs.Engine.Name, () => SubmitAddress(text, false), OfferKind.Search,
            SearchEngine.Expand(Prefs.Engine.Template, text.Trim())?.AbsoluteUri));
    }

    private (string Words, string Name, string Template)? PriorSearch(string url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var link)) return null;
        if (SiteSearch.Words(link, Prefs.Engine.Template) is { } query) return (query, Prefs.Engine.Name, Prefs.Engine.Template);
        foreach (var site in SiteSearch.Shortcuts(Library.SiteSearches).Concat(SiteSearch.BuiltIn).Concat(Library.LearnedSearches))
            if (SiteSearch.Words(link, site.Template) is { } words) return (words, site.Name, site.Template);
        return null;
    }

    private bool OfferCommand(Shortcut command)
    {
        var id = command.Id;
        if (id.StartsWith("spaces.", StringComparison.Ordinal) && (!Prefs.UsesSpaces || PrivateWindow)) return false;
        if (id.StartsWith("profiles.", StringComparison.Ordinal) &&
            (PrivateWindow || app.OneWindowSpaces(this).Select(space => space.Profile).Distinct().Take(2).Count() < 2)) return false;
        var page = peek ?? ActivePage;
        var web = page?.Core != null && page.Source is { Scheme: "http" or "https" };
        if (AddressCommands.RequiresPage(id) && !web) return false;
        return id switch
        {
            "address" or "switch" or "nextTab" or "previousTab" or "edit.findNext" or "edit.findPrevious" or
                "toggleDownloadsPanel" => false,
            "paneLeft" or "paneRight" => browser.Space.Panes.Count > 1,
            "tabs.sleep" => browser.Space.Panes.Count == 1,
            "view.style" => Active?.Private == false && Prefs.SitesStyles,
            "view.sitePanel" => CanUseWebPanel,
            "view.capture" => Prefs.CapturesPages,
            "spaces.spread" => Prefs.ShowsSpacesSpread && !top,
            "history.archive" => Prefs.CloseAfterHours != 0,
            "developer" => Prefs.EnableDeveloperTools && page?.Core != null,
            "back" => CanStep(true),
            "forward" => CanStep(false),
            "view.translate" or "pip" or "hide" or "site" => page?.Core != null,
            _ => true
        };
    }

    private void AddCommandOffers(List<Offer> items, string text, AddressCommands.Alias? exact)
    {
        var known = exact ?? AddressCommands.Near(text, Prefs.UsesSpaces);
        if (known is not null)
        {
            var hint = Shortcuts.FirstOrDefault(shortcut => shortcut.Id == known.Id)?.Default ?? "";
            var offer = new Offer(known.Title, Prefs.Shortcuts.GetValueOrDefault(known.Id, hint), () => RunAddressCommand(known.Id),
                OfferKind.Command);
            if (exact is not null) items.Insert(0, offer); else items.Add(offer);
        }
        var commands = Shortcuts.Where(shortcut => shortcut.Id != known?.Id && OfferCommand(shortcut))
            .Select(shortcut => (shortcut.Id, Row: new Offer(shortcut.Title,
                Prefs.Shortcuts.GetValueOrDefault(shortcut.Id, shortcut.Default), () => RunAddressCommand(shortcut.Id), OfferKind.Command)));
        var pages = WpfSettings.PageNames.Select(page => (Id: "", Row: new Offer(page + " Settings", "", () =>
            {
                launching = false;
                DismissOverlay();
                ShowSettingsCategory(page);
            }, OfferKind.Command)));
        items.AddRange(AddressCommands.Listed(text, commands.Concat(pages), item => item.Row.Label, item => item.Id)
            .Select(item => item.Row));
        if (ExtensionButtonsVisible)
        {
            var library = Library;
            foreach (var (id, entry) in AddressCommands.Extensions(text, library.ExtensionPages))
            {
                items.Add(new Offer("Open " + entry.Name, "", () =>
                {
                    if (!ExtensionButtonsVisible || Library != library || !entry.Enabled ||
                        !ReferenceEquals(entry, library.ExtensionPages.GetValueOrDefault(id))) return;
                    launching = false;
                    DismissOverlay();
                    OpenExtension(id, entry, null);
                }, OfferKind.Extension));
            }
        }

    }

    private void RunAddressCommand(string id)
    {
        launching = false;
        DismissOverlay();
        ExecuteCommand(id);
    }

    private void SetOffers(IEnumerable<Offer> items, bool selectFirst = false)
    {
        if (addressOffers is not { } list) return;
        list.Items.Clear();
        foreach (var item in items) list.Items.Add(MakeOfferRow(item));
        list.Visibility = list.Items.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (list.Items.Count == 0) return;
        if (selectFirst) list.SelectedIndex = 0;
        list.ScrollIntoView(list.Items[0]);
    }

    private void MoveOffer(int direction)
    {
        if (addressOffers is not { } list || list.Items.Count == 0)
            return;
        SetCompletion(null);
        var current = list.SelectedIndex < 0 && direction < 0 ? list.Items.Count : list.SelectedIndex;
        var next = current + direction;
        list.SelectedIndex = cyclingRecent ? (next + list.Items.Count) % list.Items.Count :
            next < 0 || next >= list.Items.Count ? -1 : next;
        ShowOfferPreview((list.SelectedItem as ListBoxItem)?.Tag as Offer);
        if (list.SelectedItem != null) list.ScrollIntoView(list.SelectedItem);
    }

    private void ShowOfferPreview(Offer? offer)
    {
        if (address is not { } field) return;
        var text = offer?.Preview ?? offer?.Label ?? addressDraft;
        if (field.Text == text) return;
        previewingOffer = true;
        try
        {
            field.SetCurrentValue(TextBox.TextProperty, text);
            var start = text.StartsWith(addressDraft, StringComparison.OrdinalIgnoreCase) ? addressDraft.Length :
                offer == null ? text.Length : 0;
            field.Select(start, text.Length - start);
            field.ScrollToHorizontalOffset(0);
        }
        finally { previewingOffer = false; }
    }

    private void ShowCard(FrameworkElement content, FrameworkElement? anchor = null, double width = 400, bool dim = false,
        bool trailing = false)
    {
        bookmarkRead?.Cancel();
        bookmarkRead = null;
        CloseExtensionPopup();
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
            Effect = new DropShadowEffect { BlurRadius = 21, ShadowDepth = 5, Opacity = .17 }
        };
        Design.Use(card, Border.BackgroundProperty, "Ground");
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        if (anchor?.IsLoaded == true && anchor.IsDescendantOf(root))
        {
            var origin = anchor.TranslatePoint(new Point(trailing ? anchor.ActualWidth - card.Width : 0,
                anchor.ActualHeight + 3), root);
            card.HorizontalAlignment = HorizontalAlignment.Left;
            card.Margin = new Thickness(Math.Clamp(origin.X, 5, Math.Max(5, ActualWidth - card.Width - 8)),
                Math.Clamp(origin.Y, 5, Math.Max(5, ActualHeight - 185)), 0, 0);
        }
        overlay.Children.Add(card);
    }

    private void OutsideCard(object sender, MouseButtonEventArgs args)
    {
        if (args.OriginalSource == overlay) { DismissOverlay(); (peek ?? ActivePage)?.FocusPage(); }
    }

    private void DismissOverlay()
    {
        var returnKeys = address?.IsKeyboardFocusWithin == true;
        DismissInlineAddress();
        EndSwitcher();
        peekInField = null;
        bookmarkRead?.Cancel();
        bookmarkRead = null;
        CloseExtensionPopup();
        if (launching) launchDraft = addressDraft;
        launching = false;
        switchMode = false;
        cancelSpaceLook = null;
        addressLookup?.Cancel();
        cyclingRecent = false;
        if (address != null && hint != null) AdornerLayer.GetAdornerLayer(address)?.Remove(hint);
        hint = null;
        siteChip = siteOffer = null;
        siteButton = siteBadge = null;
        addressPrompt = switcherNote = null;
        addressSurface = null;
        addressStack = null;
        addressDraft = "";
        deletingAddress = false;
        completion = null;
        address = null;
        UpdateHomeField();
        addressOffers = null;
        overlay.Visibility = Visibility.Collapsed;
        overlay.Children.Clear();
        if (returnKeys)
            _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
            {
                if (!closed && IsActive && address == null && overlay.Visibility == Visibility.Collapsed &&
                    Keyboard.FocusedElement is null or Window or FrameworkElement { IsLoaded: false })
                    (peek ?? ActivePage)?.FocusPage();
            });
    }

    private void UpdateHomeField()
    {
        if (Active is not { Url: Address.Blank } tab ||
            paneBorders.FirstOrDefault(pane => Equals(pane.Tag, tab.Id))?.Child is not Grid
                { Tag: Button { Content: TextBlock label } resting }) return;
        resting.Visibility = FloatingAddressVisible ? Visibility.Hidden : Visibility.Visible;
        label.Text = tab.Draft.Length > 0 ? tab.Draft : "Enter a web address";
        label.Opacity = tab.Draft.Length > 0 || SystemParameters.HighContrast ? 1 : .3;
        ShowRestingSites(tab, !FloatingAddressVisible);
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
