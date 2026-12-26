using System.Net;
using System.Net.Sockets;
using System.Text;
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
        Check(window.IsVisible && !window.IsTucked && window.WindowState != WindowState.Minimized,
            "The pinned page has a visible browser window for composition.");
        for (var n = 0; n < 60; n++)
        {
            page.RememberPreview();
            if (page.PreviewImage is { } preview && HasGradient(preview)) break;
            await Task.Delay(35, token);
        }
        Check(page.PreviewImage is { } rendered && HasGradient(rendered),
            "The pinned page presented its gradient before switching tabs.");
        // A WPF frame can supersede an in-flight browser fallback. Explicitly
        // request another preview before the first capture completes.
        var firstCapture = page.CaptureBrowserPreview();
        var originalFrame = page.PreviewImage;
        page.RememberPreview();
        var composed = page.PreviewImage;
        var nextCapture = page.CaptureBrowserPreview();
        if (originalFrame != composed)
            Check(firstCapture != nextCapture, "A new frame invalidates the pending browser preview request.");
        await Task.WhenAll(firstCapture, nextCapture).WaitAsync(TimeSpan.FromSeconds(5), token);
        Check(page.PreviewImage is { } native && native != composed && HasGradient(native),
            "WebView2 can supply the pin preview without a WPF composition frame.");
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
            if (image.Format != PixelFormats.Pbgra32)
                image = new System.Windows.Media.Imaging.FormatConvertedBitmap(image, PixelFormats.Pbgra32, null, 0);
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
        Check(window.Active?.LinkOpener == home.Id &&
            await window.PutToSleep(home, manual: true).WaitAsync(token) == "the page on screen came from it" &&
            !page.Core!.IsSuspended, "A visible child keeps its pinned opener awake.");
        window.Select(pin);
        await Idle(window, token);
        var reason = await window.PutToSleep(home, manual: true).WaitAsync(token);
        Check(page.Core!.IsSuspended, $"The background fixture was suspended. Reason {reason}.");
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
        await ExercisePinRouting(app, token);
    }

    private static async Task ExercisePinRouting(App app, CancellationToken token)
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(45));
        var ct = timeout.Token;
        var port = ((IPEndPoint)listener.LocalEndpoint).Port;
        var origin = $"http://127.0.0.1:{port}";
        var away = $"http://localhost:{port}/pin-away";
        var server = ServePinLinks(listener, away, ct);
        var prefs = app.Prefs;
        var previous = (prefs.PinsGoHome, prefs.PinsPeek, prefs.PinLinksOpenTabs);
        (prefs.PinsGoHome, prefs.PinsPeek, prefs.PinLinksOpenTabs) = (true, true, false);
        var home = origin + "/pin-home";
        var pin = new Tab { Pinned = true, Url = home, PinHome = home };
        var workspace = new Workspace { Tabs = [pin, new Tab()], ActiveId = pin.Id };
        var window = app.OpenWindow(new WindowSession { Spaces = [workspace] }, show: false);
        window.ShowActivated = false;
        window.Show();
        try
        {
            var page = window.GetPage(pin);
            await WaitFor(page, home, ct);
            await Click("<a href='/pin-near'>Same site</a>");
            await WaitFor(page, "/pin-near", ct);
            Check(await page.Execute("document.referrer") == $"\"{home}\"" && window.FrontPeek == null,
                "A same-site click stays in the pin and keeps its native referrer.");

            await Click("<a href='/pin-hop'>Redirect chain</a>");
            await WaitUntil(() => window.FrontPeek != null, "The cross-site HTTP redirect opens a peek.");
            await WaitFor(window.FrontPeek!, away, ct);
            Check(page.Source?.AbsoluteUri == origin + "/pin-near" && window.Active == pin,
                "Two HTTP redirects leave the pin on the page where the link was clicked.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);

            const string blank = "<a href='/pin-hop' target='_blank'>New window</a>";
            await Click(blank);
            await WaitUntil(() => window.FrontPeek != null, "A target-blank link in a pin opens a peek.");
            await WaitFor(window.FrontPeek!, away, ct);
            Check(window.Active == pin, "A target-blank redirect keeps the active pin.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);

            const string popup = "<button onclick=\"window.pinChild = window.open('/pin-hop', '_blank')\">Scripted popup</button>";
            await Click(popup);
            await WaitUntil(() => window.FrontPeek != null, "A trusted scripted popup opens a peek.");
            await WaitFor(window.FrontPeek!, away, ct);
            Check(await page.Execute("Boolean(window.pinChild && !window.pinChild.closed)") == "true" &&
                await window.FrontPeek!.Execute("Boolean(window.opener)") == "true",
                "A scripted peek retains both the opener and the child window after redirecting.");
            window.RunShortcut(Key.Escape, ModifierKeys.None);

            prefs.PinLinksOpenTabs = true;
            window.RefreshPreferences();
            await Click(popup);
            await WaitUntil(() => window.Active != pin, "New tabs take priority over peeks for scripted popups.");
            var tab = window.Active!;
            var child = window.GetPage(tab);
            await WaitFor(child, away, ct);
            Check(window.FrontPeek == null && !tab.IsPin && tab.GroupId == null &&
                await child.Execute("Boolean(window.opener)") == "true",
                "The redirected scripted child is a loose tab and retains its opener.");

            window.Select(pin);
            await Click(blank);
            await WaitUntil(() => window.Active != pin, "New tabs take priority over peeks for target-blank links.");
            await WaitFor(window.GetPage(window.Active!), away, ct);
            Check(window.FrontPeek == null, "A target-blank link follows its redirect in the new tab.");

            window.Select(pin);
            await Click("<a href='/login'>Sign in</a>");
            await WaitFor(page, "/login", ct);
            Check(window.Active == pin && window.FrontPeek == null, "A sign-in link stays in the pin.");
            await Click("<a href='#details'>Fragment</a>");
            await WaitFor(page, "/login#details", ct);
            Check(window.Active == pin, "A fragment link stays in the pin.");
            await Click("<a href='/oauth/start'>Auth redirect</a>");
            await WaitUntil(() => window.Active != pin, "A link redirected from authentication to an article opens a tab.");
            await WaitFor(window.GetPage(window.Active!), "/pin-near", ct);
            Check(page.Source?.AbsolutePath == "/login" && window.FrontPeek == null,
                "The article redirect leaves the pin on the sign-in page.");

            window.Select(pin);
            window.Navigate(origin + "/pin-hop");
            await WaitFor(page, away, ct);
            Check(window.Active == pin && window.FrontPeek == null, "An address-bar redirect stays in the pin.");
            var restored = new Browser(window.Capture(), prefs);
            restored.Restore();
            Check(restored.Active?.Url == home, "Restoring an away pin with keep-site on starts at home.");
            Check(window.RunShortcut(Key.W, ModifierKeys.Control), "Ctrl+W handles an open pin.");
            await Idle(window, ct);
            Check(pin.PutDown && pin.Url == home,
                "Closing an away pin with keep-site on puts it down at home.");
            window.Select(pin);
            page = window.GetPage(pin);
            await WaitFor(page, home, ct);
            await page.Execute("location.assign('/pin-hop')").WaitAsync(ct);
            await WaitFor(page, away, ct);
            Check(window.Active == pin && window.FrontPeek == null, "A script-only redirect stays in the pin.");
            window.Navigate(home);
            await WaitFor(page, home, ct);

            (prefs.PinsGoHome, prefs.PinsPeek) = (false, false);
            window.RefreshPreferences();
            await Click("<a href='/pin-near'>Same-site article</a>");
            await WaitUntil(() => window.Active != pin, "New-tab links still work with keep-site off.");
            await WaitFor(window.GetPage(window.Active!), "/pin-near", ct);
            Check(page.Source?.AbsoluteUri == home, "A new loose tab leaves the pin on its original page.");
            window.Select(pin);
            prefs.PinLinksOpenTabs = false;
            window.RefreshPreferences();
            await Click("<a href='/pin-hop'>Redirect with both settings off</a>");
            await WaitFor(page, away, ct);
            Check(window.Active == pin && window.FrontPeek == null, "With both settings off, redirects stay in the pin.");
            restored = new Browser(window.Capture(), prefs);
            restored.Restore();
            Check(restored.Active?.Url == away, "Restoring a pin with keep-site off remembers the page it reached.");
            Check(window.RunShortcut(Key.W, ModifierKeys.Control), "Ctrl+W handles a pin with keep-site off.");
            await Idle(window, ct);
            Check(pin.PutDown && pin.Url == away,
                "Closing a pin with keep-site off remembers the page it reached.");
            window.Select(pin);
            await WaitFor(window.GetPage(pin), away, ct);

            async Task Click(string markup)
            {
                var html = System.Text.Json.JsonSerializer.Serialize(markup);
                await page.Execute($$"""
                    (() => {
                        document.getElementById('pin-routing')?.remove();
                        const fixture = document.createElement('div');
                        fixture.id = 'pin-routing';
                        fixture.style.cssText = 'position:fixed;inset:0;z-index:9999';
                        fixture.innerHTML = {{html}};
                        fixture.firstElementChild.style.cssText = 'display:block;width:100%;height:100%;background:white';
                        document.body.appendChild(fixture);
                    })()
                    """).WaitAsync(ct);
                await Idle(window, ct);
                foreach (var action in new[] { "mousePressed", "mouseReleased" })
                    await page.Core!.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent",
                        $$"""{"type":"{{action}}","x":25,"y":25,"button":"left","clickCount":1}""").WaitAsync(ct);
            }

            async Task WaitUntil(Func<bool> condition, string behavior)
            {
                for (var n = 0; n < 100 && !condition(); n++) await Task.Delay(50, ct);
                Check(condition(), behavior);
            }
        }
        finally
        {
            if (!window.IsClosed) window.CloseRequested();
            (prefs.PinsGoHome, prefs.PinsPeek, prefs.PinLinksOpenTabs) = previous;
            await timeout.CancelAsync();
            await server;
        }
    }

    private static async Task ServePinLinks(TcpListener listener, string away, CancellationToken token)
    {
        var clients = new List<Task>();
        try
        {
            while (!token.IsCancellationRequested)
            {
                var client = await listener.AcceptTcpClientAsync(token).ConfigureAwait(false);
                clients.RemoveAll(task => task.IsCompletedSuccessfully);
                clients.Add(ServeLink(client));
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        finally { await Task.WhenAll(clients).ConfigureAwait(false); }

        async Task ServeLink(TcpClient client)
        {
            using (client)
            try
            {
                using var stream = client.GetStream();
                using var reader = new StreamReader(stream, Encoding.ASCII, leaveOpen: true);
                var request = await reader.ReadLineAsync(token).ConfigureAwait(false);
                if (request?.StartsWith("GET ", StringComparison.Ordinal) != true) return;
                while (await reader.ReadLineAsync(token).ConfigureAwait(false) is { Length: > 0 }) { }
                var redirect = request.Split(' ', 3)[1] switch
                {
                    "/pin-hop" => "/pin-hop-again",
                    "/pin-hop-again" => away,
                    "/oauth/start" => "/pin-near",
                    _ => null
                };
                const string html = "<!doctype html><title>Pin routing</title><body>Pin routing fixture";
                var response = redirect == null
                    ? $"HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: {html.Length}\r\nConnection: close\r\n\r\n{html}"
                    : $"HTTP/1.1 302 Found\r\nLocation: {redirect}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                await stream.WriteAsync(Encoding.ASCII.GetBytes(response), token).ConfigureAwait(false);
            }
            catch (Exception error) when (error is IOException or OperationCanceledException) { }
        }
    }
}
