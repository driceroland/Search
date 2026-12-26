using System.Net.Http;
using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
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
    private Button? siteButton;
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
    private record Offer(string Label, string Detail, Action Choose);

    private string? WordsToCarry() => address is { } field && !string.IsNullOrWhiteSpace(field.Text) &&
        (switchMode || launching || field.Text != FieldAddress()) ? field.Text : null;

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
        peekInField = peek;
    }

    private void OpenSwitcher()
    {
        var carry = WordsToCarry();
        switchMode = true;
        addressFloating = true;
        OpenAddressBox("Switch tab", carry ?? "");
    }

    private void OpenAddressBox(string title, string initial, bool newTab = false)
    {
        DismissOverlay();
        launching = newTab;
        var box = Design.Entry(title, initial);
        box.BorderThickness = new Thickness(0);
        box.Background = Brushes.Transparent;
        box.FontSize = addressFloating ? 17 : 13;
        box.Padding = addressFloating ? new Thickness(10, 7, 10, 7) : new Thickness(6, 3, 6, 3);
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
        var stack = new StackPanel();
        siteButton = Design.Button(Design.Text(""), "Search a site", () =>
        {
            if (siteChip != null) ClearSiteSearch();
            else TakeSiteOffer();
        }, "Tile");
        siteButton.HorizontalAlignment = HorizontalAlignment.Left;
        siteButton.Visibility = Visibility.Collapsed;
        stack.Children.Add(siteButton);
        stack.Children.Add(box);
        var offers = new ListBox
        {
            BorderThickness = new Thickness(0), Background = Brushes.Transparent, MaxHeight = 330,
            Focusable = false, Padding = new Thickness(0), Margin = new Thickness(0, 3, 0, 0)
        };
        AutomationProperties.SetName(offers, switchMode ? "Open tabs" : "Address suggestions");
        addressOffers = offers;
        InstallHomeSites(stack, box);
        stack.Children.Add(offers);
        var barAnchor = PaneAddressAnchor ?? addressAnchor;
        var anchored = !addressFloating && barAnchor is { IsLoaded: true };
        if (anchored)
        {
            stack.Children.Remove(box);
            ShowInlineAddress(barAnchor!, box, stack);
        }
        else ShowCard(stack, null, addressFloating ? Omnibox.FieldWidth : 345, addressFloating);
        var editing = !switchMode && Active?.Url == Address.Blank ? Active : null;
        box.TextChanged += async (_, _) =>
        {
            if (editing != null && editing == Active && editing.Url == Address.Blank) editing.Draft = box.Text;
            await LoadOffers(box.Text);
        };
        box.PreviewKeyDown += (_, args) => args.Handled = AddressKey(args.Key, Keyboard.Modifiers);
        offers.PreviewMouseLeftButtonUp += (_, args) =>
        {
            if (ItemsControl.ContainerFromElement(offers, args.OriginalSource as DependencyObject) is ListBoxItem { Tag: Offer item })
            {
                item.Choose();
                args.Handled = true;
            }
        };
        // A restored draft was assigned before TextChanged was attached.
        if (switchMode || initial.Length == 0 || newTab || editing != null || initial != FieldAddress())
            _ = LoadOffers(initial);
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (address != box || closed) return;
            box.Focus();
            box.SelectAll();
        });
    }

    private void TakeSiteOffer()
    {
        if (siteOffer == null || address == null) return;
        siteChip = siteOffer;
        address.Clear();
        address.Focus();
    }

    private void ClearSiteSearch()
    {
        siteChip = null;
        if (address == null) return;
        _ = LoadOffers(address.Text);
        address.Focus();
    }

    internal bool AddressKey(Key key, ModifierKeys modifiers = ModifierKeys.None)
    {
        if (address is not { } box || addressOffers is not { } offers) return false;
        if (FocusHomeSite(key, modifiers)) return true;
        if (key == Key.Tab && modifiers == ModifierKeys.None && siteOffer != null) { TakeSiteOffer(); return true; }
        if (key == Key.Back && box.CaretIndex == 0 && box.SelectionLength == 0 && siteChip != null)
        {
            ClearSiteSearch();
            return true;
        }
        if (completion is { } ending && box.SelectionLength == 0 && box.CaretIndex == box.Text.Length)
        {
            if (key is Key.Tab or Key.Right && modifiers == ModifierKeys.None)
            {
                box.Text += ending.Suffix;
                box.CaretIndex = box.Text.Length;
                return true;
            }
            if (key == Key.Delete) { SetCompletion(null); return true; }
        }
        if (key is Key.Down or Key.Up || key == Key.Tab && (switchMode || offers.Items.Count > 0))
        {
            MoveOffer(key == Key.Up || key == Key.Tab && modifiers.HasFlag(ModifierKeys.Shift) ? -1 : 1);
            return true;
        }
        if (key != Key.Enter) return false;
        if (!switchMode && modifiers.HasFlag(ModifierKeys.Control))
            SubmitAddress(box.Text, forceSearch: false, aside: true);
        else if (!switchMode && modifiers.HasFlag(ModifierKeys.Shift) && SubmitAlternateSearch(box.Text))
            return true;
        else if (offers.SelectedItem is ListBoxItem { Tag: Offer item }) item.Choose();
        else if (completion != null && box.SelectionLength == 0 && box.CaretIndex == box.Text.Length)
            CommitAddress(completion.Url);
        else if (!switchMode) SubmitAddress(box.Text, forceSearch: false);
        return true;
    }

    internal void SubmitAddress(string value, bool forceSearch, bool aside = false)
    {
        if (aside && launching && string.IsNullOrWhiteSpace(value)) return;
        if (siteChip != null)
        {
            if (siteChip.Url(value) is { } site) CommitAddress(site.AbsoluteUri, aside);
            return;
        }
        if (!aside && !forceSearch && Prefs.AddressBarCommands && AddressCommands.Exact(value, Prefs.UsesSpaces) is { } command)
        {
            launching = false;
            DismissOverlay();
            ExecuteCommand(command.Id);
            return;
        }
        if (!forceSearch && Address.OtherApp(value, _ => true) is { } protocol)
        {
            _ = HandOffTyped(protocol, value, aside);
            return;
        }
        var destination = forceSearch ? Address.Resolve(value, Prefs.Engine, true) :
            Address.Destination(value, Prefs.Engine, Library.SiteSearches);
        CommitAddress(destination.AbsoluteUri, aside, !forceSearch && HTTPSGuess.WasGuessed(value, destination) ? destination : null);
        (peek ?? ActivePage)?.FocusPage();
    }

    private async Task HandOffTyped(Uri protocol, string value, bool aside)
    {
        var editor = address;
        var page = Active;
        var opened = await App.OpenTypedProtocol(protocol);
        if (closed || page != Active || address != editor || editor?.Text != value) return;
        if (!opened) { SubmitAddress(value, forceSearch: true, aside); return; }
        launching = false;
        DismissOverlay();
    }

    private void CommitAddress(string url, bool aside = false, Uri? guess = null)
    {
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
        launching = false;
        launchDraft = "";
        var isPrivate = Active?.Private == true;
        DismissOverlay();
        var tab = aside ? browser.Open(url, isPrivate) : browser.LaunchTab(url, isPrivate);
        if (guess != null) MarkHTTPSGuess(tab, guess);
        tab.Title = MarkdownFileName(url);
        Draw();
        app.Dirty();
    }

    internal bool SubmitAlternateSearch(string input)
    {
        if (Prefs.AlternateSearchEngine is not { } alternate) return false;
        CommitAddress(alternate.Search(input).AbsoluteUri);
        (peek ?? ActivePage)?.FocusPage();
        return true;
    }

    private async Task LoadOffers(string text)
    {
        SetCompletion(null);
        addressLookup?.Cancel();
        var cancellation = new CancellationTokenSource();
        addressLookup = cancellation;
        var token = cancellation.Token;
        try
        {
            siteOffer = switchMode || siteChip != null ? null : SiteSearch.Match(text, Library.SiteSearches,
                Active?.Private == true ? null : Library.History, Active?.Private == true ? null : Library.LearnedSearches);
            if (siteButton != null)
            {
                siteButton.Visibility = siteChip != null || siteOffer != null ? Visibility.Visible : Visibility.Collapsed;
                siteButton.Content = Design.Text(siteChip != null ? siteChip.Name + "   ×" : $"Search {siteOffer?.Name}   Tab");
            }
            if (siteChip is { } chip)
            {
                var offers = new List<Offer>();
                if (chip.Url(text) is { } query)
                    offers.Add(new Offer(text.Trim(), chip.Name, () => CommitAddress(query.AbsoluteUri)));
                if (Active?.Private != true)
                    foreach (var past in SiteSearch.Past(chip, Library.History).Where(word =>
                        word.StartsWith(text.Trim(), StringComparison.OrdinalIgnoreCase) &&
                        !word.Equals(text.Trim(), StringComparison.OrdinalIgnoreCase)).Take(text.Trim().Length == 0 ? 5 : 3))
                        if (chip.Url(past) is { } url) offers.Add(new Offer(past, chip.Name, () => CommitAddress(url.AbsoluteUri)));
                SetOffers(offers);
                await SuggestWords(offers, text, token);
                return;
            }
            if (!switchMode && text.TrimStart().StartsWith('>'))
            {
                var terms = Fuzzy.Words(text.TrimStart()[1..].Trim());
                var commands = Shortcuts.Where(OfferCommand).Select(command => (Command: command, Rank: Fuzzy.Rank(terms, command.Title)))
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
                    .Where(entry => !browser.Hides(entry.Tab) && entry.Tab.Private == (Active?.Private == true) &&
                        TidyTitles.Relevance(entry.Tab, text.Trim(), terms, fuzzy: true) > 0)
                    .OrderByDescending(entry => entry.Tab.LastUsed)
                    .Take(30)
                    .Select(entry => new Offer(entry.Tab.Label, entry.Space.Name, () =>
                    {
                        DismissOverlay();
                        browser.SwitchSpace(entry.Space);
                        TakeLiveTwin(entry.Tab);
                        browser.Select(entry.Tab.SharedPinUrl is { } home
                            ? entry.Space.Tabs.First(tab => tab.SharedPinUrl == home) : entry.Tab);
                        Draw();
                        ActivePage?.FocusPage();
                        app.Dirty();
                    })).ToList();
                SetOffers(tabs, selectFirst: true);
                return;
            }

            if (string.IsNullOrWhiteSpace(text))
            {
                var start = new List<Offer>();
                if (launching)
                {
                    start.Add(new Offer("Open blank tab", "", () => ExecuteCommand("blankTab")));
                    if (Prefs.RecentInNewTab && Active?.Private != true)
                    {
                        foreach (var visit in History.Recent(Library.History, browser.Space.Tabs, isPrivate: false))
                            start.Add(new Offer(Address.Pretty(visit.Url), visit.Title, () => CommitAddress(visit.Url)));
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
                    if (matches.Count == 0 && exact == null && text.Length < pretty.Length &&
                        pretty.StartsWith(text, StringComparison.OrdinalIgnoreCase))
                        SetCompletion(new(pretty[text.Length..], tab.Url));
                    matches.Add(new Offer(tab.Label, (tab.IsPin ? "Pin · " : "Switch · ") + Address.Pretty(tab.Url), () =>
                    {
                        if (!browser.Space.Tabs.Contains(tab)) return;
                        launching = false;
                        launchDraft = "";
                        Select(tab);
                    }));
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
                            matches.Add(new Offer(past.Words, past.Name, () => CommitAddress(place.Url)));
                            continue;
                        }
                        candidates.Add((place.Url, bookmark || text.Length == 1 &&
                            !Library.History.Any(visit => visit.Key == History.Identity(place.Url))));
                        matches.Add(new Offer(place.Label, Address.Pretty(place.Url), () => CommitAddress(place.Url)));
                    }
            if (!hasTab && exact == null) SetCompletion(History.Completion(text, candidates));
            var isAddress = Address.TryNavigate(text.Trim(), out _);
            var pick = hasTab || Prefs.ReturnTakesTop && matches.Count > 0 && !isAddress && completion == null;
            if (!isAddress)
                matches.Add(new Offer(Address.Clean(text), Prefs.Engine.Name, () => SubmitAddress(text, false)));
            if (Prefs.AddressBarCommands)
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

    private async Task SuggestWords(List<Offer> matches, string text, CancellationToken token)
    {
        if (EngineSuggest.Question(text, Prefs, Active?.Private == true, Library.SiteSearches, siteChip, app.IsTest)
            is not { } target) return;
        var phrases = await EngineSuggest.Ask(target, text, token);
        if (token.IsCancellationRequested || addressOffers is not { } current || address?.Text != text ||
            phrases.Count == 0 || !Prefs.SearchSuggestions) return;
        var shown = matches.Select(match => match.Label).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var phrase in phrases)
            if (shown.Add(phrase))
                matches.Add(new Offer(Address.Clean(phrase), Prefs.Engine.Name, () => SubmitAddress(phrase, true)));
        // A late response must preserve a selection the user has moved or cleared.
        var selected = current.SelectedIndex;
        SetOffers(matches);
        current.SelectedIndex = selected;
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
            "back" => page?.Core?.CanGoBack == true,
            "forward" => page?.Core?.CanGoForward == true,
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
            var offer = new Offer(known.Title, Prefs.Shortcuts.GetValueOrDefault(known.Id, hint), () => Run(known.Id));
            if (exact is not null) items.Insert(0, offer); else items.Add(offer);
        }
        var commands = Shortcuts.Where(shortcut => shortcut.Id != known?.Id && OfferCommand(shortcut))
            .Select(shortcut => (shortcut.Id, Row: new Offer(shortcut.Title,
                Prefs.Shortcuts.GetValueOrDefault(shortcut.Id, shortcut.Default), () => Run(shortcut.Id))));
        var pages = WpfSettings.PageNames.Select(page => (Id: "", Row: new Offer(page + " Settings", "", () =>
            {
                launching = false;
                DismissOverlay();
                ShowSettingsCategory(page);
            })));
        items.AddRange(AddressCommands.Listed(text, commands.Concat(pages), item => item.Row.Label, item => item.Id)
            .Select(item => item.Row));
        if (ExtensionButtonsVisible)
        {
            var library = Library;
            foreach (var (id, entry) in AddressCommands.Extensions(text, library.ExtensionPages))
            {
                items.Add(new Offer("Open " + entry.Name, "Extension", () =>
                {
                    if (!ExtensionButtonsVisible || Library != library || !entry.Enabled ||
                        !ReferenceEquals(entry, library.ExtensionPages.GetValueOrDefault(id))) return;
                    launching = false;
                    DismissOverlay();
                    OpenExtension(id, entry, null);
                }));
            }
        }

        void Run(string id)
        {
            launching = false;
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
            var row = new ListBoxItem { Tag = item, Content = labels, Padding = new Thickness(7, 5, 7, 5),
                HorizontalContentAlignment = HorizontalAlignment.Stretch, Focusable = false };
            AutomationProperties.SetName(row, item.Label);
            AutomationProperties.SetHelpText(row, item.Detail);
            list.Items.Add(row);
        }
        list.Visibility = list.Items.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (selectFirst && list.Items.Count > 0) list.SelectedIndex = 0;
    }

    private void MoveOffer(int direction)
    {
        if (addressOffers is not { } list || list.Items.Count == 0)
            return;
        SetCompletion(null);
        var current = list.SelectedIndex < 0 && direction < 0 ? list.Items.Count : list.SelectedIndex;
        var next = current + direction;
        list.SelectedIndex = cyclingRecent || switchMode ? (next + list.Items.Count) % list.Items.Count :
            next < 0 || next >= list.Items.Count ? -1 : next;
        if (list.SelectedItem != null) list.ScrollIntoView(list.SelectedItem);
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
                if (blank && !switchMode) TuneHomeCard(card, left, right);
            }
            void Resize(object? sender, SizeChangedEventArgs args) => PlaceField();
            card.Loaded += (_, _) => { PlaceField(); SizeChanged += Resize; sidebar.SizeChanged += Resize; stage.SizeChanged += Resize; };
            card.Unloaded += (_, _) => { SizeChanged -= Resize; sidebar.SizeChanged -= Resize; stage.SizeChanged -= Resize; };
            PlaceField();
        }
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
        if (args.OriginalSource == overlay) { DismissOverlay(); ActivePage?.FocusPage(); }
    }

    private void DismissOverlay()
    {
        DismissInlineAddress();
        EndSwitcher();
        peekInField = null;
        bookmarkRead?.Cancel();
        bookmarkRead = null;
        CloseExtensionPopup();
        if (launching) launchDraft = address?.Text ?? "";
        launching = false;
        cancelSpaceLook = null;
        addressLookup?.Cancel();
        cyclingRecent = false;
        if (address != null && hint != null) AdornerLayer.GetAdornerLayer(address)?.Remove(hint);
        hint = null;
        siteChip = siteOffer = null;
        siteButton = null;
        completion = null;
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
