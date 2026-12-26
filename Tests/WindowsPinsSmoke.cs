using System.Windows.Automation;

namespace Search.Windows;

internal static partial class SmokeTest
{
    private static async Task ExerciseFeed(BrowserWindow window, string origin, CancellationToken token)
    {
        var folder = await window.AddFeed(new Uri(origin + "/feed-site")).WaitAsync(token)
            ?? throw new InvalidOperationException("The linked RSS feed was not loaded.");
        await Idle(window, token);
        var post = folder.Items!.Single();
        Check(folder.Name == "Local news" && folder.FeedUrl == origin + "/feed.xml" &&
            post.Link == origin + "/from-feed", "HTML discovery follows an anonymous request and resolves the post.");
        Invoke(window, "Local news");
        await Idle(window, token);
        Check(folder.Collapsed && !VisualChildren(window).OfType<Button>().Any(button =>
            AutomationProperties.GetName(button) == "Feed article"), "Collapsing a feed hides its posts.");
        folder.Name = "Renamed";
        await window.RefreshFeed(folder).WaitAsync(token);
        Check(!folder.FeedFailed && folder.Name == "Renamed" && folder.Items!.Single() == post,
            "Refreshing preserves the post's identity and the custom folder name.");
        folder.FeedUrl = origin + "/not-a-feed";
        window.Prefs.PinFolders = false;
        await window.RefreshFeed(folder).WaitAsync(token);
        Check(!folder.FeedFailed, "Disabling pin folders stops refresh.");
        window.Prefs.PinFolders = true;
        await window.RefreshFeed(folder).WaitAsync(token);
        await Idle(window, token);
        Check(folder.FeedFailed && folder.Items!.Single() == post, "An unsuccessful refresh keeps cached items.");
        Invoke(window, "Renamed");
        await Idle(window, token);
        Invoke(window, "Feed article");
        await Idle(window, token);
        Check(window.Active is { IsPin: false, GroupId: null } tab && tab.Url == post.Link,
            "A post opens in a loose foreground tab.");
        await WaitFor(window.GetPage(window.Active!), "/from-feed", token);
    }

    private static async Task ExercisePins(BrowserWindow window, App app, string origin, CancellationToken token)
    {
        var studio = window.SpaceRows.Single(row => row.Name == "Studio");
        var prefs = app.Prefs;
        prefs.Shortcuts["spaces.3"] = "Ctrl+Shift+F8";
        Check(!window.RunShortcut(Key.D3, ModifierKeys.Control), "A custom space binding frees its default.");
        Check(window.RunShortcut(Key.F8, ModifierKeys.Control | ModifierKeys.Shift) &&
            window.Active == window.SpaceRows[2].Active, "An individual space accepts an override.");
        prefs.SpacesOnControl = false;
        Check(window.RunShortcut(Key.D2, ModifierKeys.Control | ModifierKeys.Alt) && window.Active == studio.Active,
            "The Windows modifier swap is reversible.");
        Check(window.RunShortcut(Key.F8, ModifierKeys.Control | ModifierKeys.Shift) &&
            window.Active == window.SpaceRows[2].Active, "Custom space shortcuts survive a number swap.");
        window.ChangeSpace(studio);
        prefs.ListPins = true;
        prefs.PinSlash = true;
        window.OpenSettings();
        await Idle(window, token);
        var settings = VisualChildren(window).OfType<WpfSettings>().Single();
        var search = VisualChildren(settings).OfType<TextBox>().Single(box => AutomationProperties.GetName(box) == "Find a setting");
        foreach (var (words, label) in new[] {
            ("zen tiles", "Pinned square size"), ("essentials", "Pinned square size"),
            ("pin corners", "Pinned square corners"), ("boxy", "Pinned square corners"),
            ("zen essentials", "Listed pins as tiles"), ("bare tile", "Listed pins as tiles"),
            ("arc pinned row", "A slash on a pinned row away from its page"),
            ("ctrl 1 toggle", "Number shortcuts always stay on the tab"),
            ("glance thumbnail", "Preview pins on hover"), ("whatsapp", "Show counts on pins"),
            ("collapsed recent", "Peek into folded folders and groups")
        })
        {
            search.Text = words;
            await WaitForSettingsSearch(window, settings, search.Text, token);
            await Idle(window, token);
            Check(VisualChildren(settings).OfType<TextBlock>().Any(text => text.Text == label), "Settings search for " + words);
        }
        search.Clear();
        foreach (var layout in new[] { TabLayout.AcrossTop, TabLayout.Sidebar })
        {
            prefs.Layout = layout;
            window.RefreshPreferences();
            settings.SwitchTo("Appearance");
            await Idle(window, token);
            Check(VisualChildren(settings).OfType<Button>().Single(button =>
                AutomationProperties.GetName(button) == "Pinned square size").IsEnabled == (layout == TabLayout.Sidebar),
                "Pin sizes apply only in the column.");
            settings.SwitchTo("Spaces & Pins");
            await Idle(window, token);
            Check(VisualChildren(settings).OfType<CheckBox>().Single(toggle =>
                AutomationProperties.GetName(toggle) == "Listed pins as tiles").IsEnabled == (layout == TabLayout.Sidebar),
                "Listed tiles require pinned rows in the column.");
        }
        var pin = studio.Tabs.Single(tab => tab.Pinned);
        var untouched = window.PreviewCard(pin);
        Check(!VisualChildren(untouched).OfType<Image>().Any() && !window.HasLivePage(pin),
            "An unopened pin is previewed by name without creating a web view.");
        var before = window.Active;
        Check(window.RunShortcut(Key.D1, ModifierKeys.Control) && window.Active == pin, "Ctrl+1 selects the first pin.");
        await WaitFor(window.GetPage(pin), "/inbox", token);
        Check(window.RunShortcut(Key.D1, ModifierKeys.Control) && window.Active == before, "Repeating the pin number returns to Settings.");
        window.Select(pin);
        prefs.TabNumberStays = true;
        Check(window.RunShortcut(Key.D1, ModifierKeys.Control) && window.Active == pin, "Number stays overrides pin toggle.");
        var live = window.GetPage(pin);
        window.Navigate(origin + "/article");
        await WaitFor(live, "/article", token);
        await Idle(window, token);
        Check(VisualChildren(window).OfType<TextBlock>().Any(text => text.Text == " /"), "A row away from home shows a slash.");
        await live.Execute("window.searchPreserved = 73");
        window.ControlClickPin(pin);
        var home = window.Active!;
        Check(home != pin && home.Pinned && !pin.IsPin, "The page is now loose and the original pin has a fresh tab.");
        var page = window.GetPage(home);
        await WaitFor(page, "/inbox", token);
        Check(await live.Execute("window.searchPreserved") == "73", "The moved page retains its running WebView.");
        prefs.PinLinksOpenTabs = true;
        window.RefreshPreferences();
        await Idle(window, token);
        await page.Execute("""
            (() => {
              const anchor = document.createElement('a');
              anchor.href = '/from-pin';
              anchor.style.cssText = 'position:fixed;inset:0;z-index:9999;background:linear-gradient(to right,#203080,#80b0ff)';
              anchor.textContent = 'Open article';
              document.body.appendChild(anchor);
            })()
            """);
        // The DOM can be ready before WebView2 has presented its first frame to WPF.
        for (var n = 0; n < 60; n++)
        {
            page.RememberPreview();
            if (page.PreviewImage is { } preview && HasGradient(preview)) break;
            await Task.Delay(35, token);
        }
        foreach (var action in new[] { "mousePressed", "mouseReleased" })
            await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                $$"""{"type":"{{action}}","x":25,"y":25,"button":"left","clickCount":1}""").WaitAsync(token);
        for (var n = 0; n < 80 && window.Active == home; n++) await Task.Delay(50, token);
        Check(window.Active != home && home.Url == origin + "/inbox" && window.Active?.Url == origin + "/from-pin",
            "A trusted left-click in a pin opens a loose tab without navigating the pin.");
        await WaitFor(window.GetPage(window.Active!), "/from-pin", token);
        await page.Execute("document.title = '(12) Test mailbox'").WaitAsync(token);
        for (var n = 0; n < 60 && home.Title != "(12) Test mailbox"; n++) await Task.Delay(50, token);
        await Idle(window, token);
        Check(VisualChildren(window).OfType<Border>().Any(mark => AutomationProperties.GetName(mark) == "12 unread"),
            "The unread badge follows a background page title.");
        var card = window.PreviewCard(home);
        var bitmap = (System.Windows.Media.Imaging.BitmapSource)VisualChildren(card).OfType<Image>().Single().Source;
        Check(HasGradient(bitmap), "The preview contains the rendered page gradient.");
        static bool HasGradient(System.Windows.Media.Imaging.BitmapSource image)
        {
            var row = new byte[image.PixelWidth * 4];
            image.CopyPixels(new Int32Rect(0, image.PixelHeight / 2, image.PixelWidth, 1), row, row.Length, 0);
            return Enumerable.Range(0, image.PixelWidth).Where(i => row[i * 4 + 3] != 0)
                .Select(i => row[i * 4]).Distinct().Take(20).Count() == 20;
        }
        Check(VisualChildren(card).OfType<Image>().Any(image => image.Source != null) &&
            VisualChildren(card).OfType<TextBlock>().Any(label => label.Text.Contains("12 unread")),
            "A live preview contains a scaled WebView2 picture and unread count.");
        await ExerciseTabSpeaker(window, live, token);
        await ExercisePinSpeaker(window, page, token);
        await page.Suspend().WaitAsync(token);
        Check(page.Core!.IsSuspended, "The background fixture was suspended.");
        var asleep = window.PreviewCard(home);
        Check(page.Core.IsSuspended && VisualChildren(asleep).OfType<Image>().Any() &&
            VisualChildren(asleep).OfType<TextBlock>().Any(label => label.Text.Contains("Asleep")),
            "A sleeping tab reuses its picture without waking the page.");
        var folder = studio.Groups.Single(group => group.Id == home.GroupId);
        prefs.PinFolderPeek = true;
        folder.Collapsed = true;
        window.RefreshPreferences();
        await Idle(window, token);
        var peek = window.FolderCard(folder) ?? throw new InvalidOperationException("The folded folder should have a list.");
        peek.Measure(new Size(260, 400));
        peek.Arrange(new Rect(peek.DesiredSize));
        VisualChildren(peek).OfType<Button>().Single(button => AutomationProperties.GetName(button) == home.Label)
            .RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        await Idle(window, token);
        Check(folder.Collapsed && window.Active == home && !page.Core.IsSuspended,
            "Selecting the previewed row wakes only the selected page and keeps its folder folded.");
        window.Select(home);
        Check(window.RunShortcut(Key.W, ModifierKeys.Control), "Close tab is available for an active pin.");
        await Idle(window, token);
        Check(studio.Tabs.Contains(home) && home.PutDown && page.IsDisposed, "Ctrl+W releases the page and retains the pin.");
        prefs.ListPins = false;
        prefs.PinCorner = PinCorner.Round;
        window.RefreshPreferences();
        await Idle(window, token);
        var square = VisualChildren(window).OfType<Button>().Single(button => button.Content is DockPanel &&
            AutomationProperties.GetName(button) == home.Label && button.Tag is CornerRadius radius && radius.TopLeft > 10);
        Check(Math.Abs(square.Height - 34) < .1, "The native square uses the measured height and rounded corner preference.");
    }
}
