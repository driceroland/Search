using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;

namespace Search.Windows;

internal sealed class AgentBanner : Window
{
    private const int TextLimit = 8192;
    private static readonly TimeSpan LoadTimeout = TimeSpan.FromSeconds(25);
    private static readonly Regex WebAddresses = new(
        @"[a-z][a-z0-9+.-]*://\S+|//\S+|\b(?:about|blob|data|file|javascript|mailto|tel):\S+|\b(?:[\p{L}\p{N}-]+\.)+[\p{L}]{2,}(?::[0-9]+)?(?:[/?#]\S*)?",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);

    private readonly CancellationTokenSource lifetime = new();
    private readonly WebView2CompositionControl view = new()
    {
        Name = "AgentIsolatedPage", Focusable = false, IsHitTestVisible = false,
        AllowDrop = false, AllowExternalDrop = false
    };
    private readonly Border pageCover = new();
    private readonly TextBlock status = Design.Text("Waiting for a request from an unverified local coding agent.");
    private readonly TextBlock question = Design.Text("", "Ink", 16);
    private readonly TextBlock preview = new() { Name = "AgentApprovalPreview", TextWrapping = TextWrapping.Wrap };
    private readonly Border approval = new() { Visibility = Visibility.Collapsed };
    private readonly Button allow;
    private readonly Func<Uri, (int Status, string Headers, string Body)?>? fixture;
    private readonly bool offline;
    private readonly List<Uri> history = [];
    private int historyIndex = -1;
    private Task? initialization;
    private string? profileFolder;
    private CoreWebView2? core;
    private bool closed;
    private bool busy;
    private Uri? resourceOrigin;
    private string? loadedSource;
    private TaskCompletionSource<bool>? decision;
    private PendingNavigation? navigation;

    internal AgentBanner(App app, Window owner, Action stop) : this(app, owner, stop, null) { }

    internal AgentBanner(App app, Window owner, Action stop,
        Func<Uri, (int Status, string Headers, string Body)?>? fixture)
    {
        if (fixture is not null && !app.IsTest)
            throw new InvalidOperationException("Agent fixtures require the smoke-test app.");
        this.fixture = fixture;
        offline = app.IsTest;
        Owner = owner;
        Title = "Search — Coding Agent";
        Width = 820;
        Height = 680;
        MinWidth = 480;
        MinHeight = 440;
        ShowInTaskbar = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        FontFamily = new FontFamily("Segoe UI");
        Design.Apply(this, app.Prefs.Look);
        Design.Use(this, BackgroundProperty, "Ground");

        var layout = new DockPanel { Margin = new Thickness(16) };
        Content = layout;
        var heading = new DockPanel { Margin = new Thickness(0, 0, 0, 12) };
        DockPanel.SetDock(heading, Dock.Top);
        layout.Children.Add(heading);
        var stopButton = Design.Button("Stop", "Stop coding agent", Close, "Wash");
        stopButton.Name = "AgentStop";
        stopButton.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(stopButton, Dock.Right);
        heading.Children.Add(stopButton);
        var labels = new StackPanel { Margin = new Thickness(0, 0, 12, 0) };
        heading.Children.Add(labels);
        labels.Children.Add(Design.Text("Isolated agent browser", "Ink", 19));
        status.TextWrapping = TextWrapping.Wrap;
        labels.Children.Add(status);

        DockPanel.SetDock(approval, Dock.Top);
        approval.Margin = new Thickness(0, 0, 0, 12);
        approval.Padding = new Thickness(12);
        approval.CornerRadius = new CornerRadius(Design.CardRadius);
        Design.Use(approval, Border.BackgroundProperty, "Frame");
        layout.Children.Add(approval);
        var review = new StackPanel();
        approval.Child = review;
        question.TextWrapping = TextWrapping.Wrap;
        review.Children.Add(question);
        Design.Use(preview, TextBlock.ForegroundProperty, "Ink");
        review.Children.Add(new ScrollViewer
        {
            Content = preview, MaxHeight = 150, Margin = new Thickness(0, 8, 0, 8),
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto
        });
        var responses = new StackPanel { Orientation = Orientation.Horizontal };
        review.Children.Add(responses);
        var deny = Design.Button("Decline", "Decline request", () => decision?.TrySetResult(false), "Ground");
        deny.Name = "AgentDecline";
        responses.Children.Add(deny);
        allow = Design.Button("Open page", "Approve request", () =>
        {
            if (offline) decision?.TrySetResult(true);
        }, "Ground");
        allow.Margin = new Thickness(8, 0, 0, 0);
        allow.Name = "AgentApprove";
        // An automation invocation of the button's Click cannot approve a live request.
        allow.PreviewMouseLeftButtonUp += (_, _) =>
        {
            if (IsActive && allow.IsPressed && allow.IsMouseOver) decision?.TrySetResult(true);
        };
        allow.PreviewKeyDown += (_, args) =>
        {
            if (IsActive && allow.IsKeyboardFocused && !args.IsRepeat && args.Key is Key.Space or Key.Enter)
                args.Handled = decision?.TrySetResult(true) == true;
        };
        responses.Children.Add(allow);

        Design.Use(pageCover, Border.BackgroundProperty, "Ground");
        var viewport = new Grid();
        viewport.Children.Add(view);
        viewport.Children.Add(pageCover);
        var surface = new Border { Child = viewport, BorderThickness = new Thickness(1) };
        Design.Use(surface, Border.BorderBrushProperty, "Hairline");
        Design.Use(surface, Border.BackgroundProperty, "Ground");
        surface.MouseWheel += (_, args) =>
        {
            if (busy || loadedSource is null || core is not { } web) return;
            args.Handled = true;
            _ = ScrollPageAsync(web, args.Delta > 0);
        };
        layout.Children.Add(surface);
        PreviewKeyDown += (_, args) =>
        {
            if (args.Key != Key.Escape || decision is not { } pending) return;
            args.Handled = pending.TrySetResult(false);
        };
        Closed += (_, _) =>
        {
            closed = true;
            lifetime.Cancel();
            decision?.TrySetResult(false);
            core = null;
            try { view.Dispose(); }
            finally
            {
                if (profileFolder is { } folder)
                    Cleanup = Task.Run(() => RemoveProfileAsync(folder, initialization));
                lifetime.Dispose();
                stop();
            }
        };
    }

    internal Task Cleanup { get; private set; } = Task.CompletedTask;

    internal async Task<AgentReply> HandleAsync(AgentRequest request, CancellationToken token)
    {
        Dispatcher.VerifyAccess();
        if (closed || token.IsCancellationRequested) return new(false, "The agent session ended.");
        if (request.Action == "stop")
        {
            Close();
            return new(true, "Agent session stopped.");
        }
        if (busy) return new(false, "An agent request is already in progress.");

        using var requestLifetime = CancellationTokenSource.CreateLinkedTokenSource(token, lifetime.Token);
        token = requestLifetime.Token;
        busy = true;
        try
        {
            return request.Action switch
            {
                "open" => await OpenAsync(request.Url, token),
                "read" => await ReadAsync(token),
                "back" => await StepAsync(-1, token),
                "forward" => await StepAsync(1, token),
                _ => new(false, "Unknown agent action.")
            };
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested)
        {
            return new(false, "The request was cancelled.");
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or
            TimeoutException or IOException or UnauthorizedAccessException or JsonException or WebView2RuntimeNotFoundException)
        {
            return new(false, "The isolated browser could not complete the request.");
        }
        finally
        {
            busy = false;
            status.Text = "Waiting for a request from an unverified local coding agent.";
        }
    }

    private async Task<AgentReply> OpenAsync(string? target, CancellationToken token)
    {
        if (HttpsAddress(target) is not { } uri)
            return new(false, "An absolute HTTPS address without credentials is required.");
        if (!await ReviewAsync("An unverified local coding agent wants to open this address.", uri.AbsoluteUri, "Open page", token))
            return new(false, "The page was not approved.");

        status.Text = "Opening the approved page…";
        var start = initialization ??= InitializeAsync(lifetime.Token);
        await start.WaitAsync(LoadTimeout, token);
        if (!await NavigateAsync(uri, token)) return new(false, "The approved page could not load.");
        history.RemoveRange(historyIndex + 1, history.Count - historyIndex - 1);
        history.Add(uri);
        historyIndex = history.Count - 1;
        return new(true, "Opened the approved page.");
    }

    private async Task<AgentReply> StepAsync(int offset, CancellationToken token)
    {
        var index = historyIndex + offset;
        if (index < 0 || index >= history.Count) return new(false, "There is no page in that direction.");
        status.Text = "Opening a previously approved page…";
        if (!await NavigateAsync(history[index], token)) return new(false, "The previously approved page could not load.");
        historyIndex = index;
        return new(true, "Opened a previously approved page.");
    }

    private async Task<AgentReply> ReadAsync(CancellationToken token)
    {
        if (core is not { } web || loadedSource is not { } source || web.Source != source)
            return new(false, "Open a page before requesting its text.");
        var json = await web.ExecuteScriptAsync(ReadVisibleText).WaitAsync(LoadTimeout, token);
        var text = JsonSerializer.Deserialize<string>(json);
        if (string.IsNullOrWhiteSpace(text)) return new(false, "There is no visible page text to share.");
        var clean = new string(text.Where(c => c is '\n' or '\t' ||
            !char.IsControl(c) && char.GetUnicodeCategory(c) != System.Globalization.UnicodeCategory.Format).ToArray());
        var shared = WebAddresses.Replace(clean, "[web address removed]").Trim();
        if (shared.Length > TextLimit)
            shared = shared[..(char.IsHighSurrogate(shared[TextLimit - 1]) ? TextLimit - 1 : TextLimit)];
        if (shared.Length == 0) return new(false, "There is no visible page text to share.");
        if (!await ReviewAsync("Share this page text with the unverified local coding agent?", shared, "Share text", token))
            return new(false, "The page text was not shared.");
        if (web.Source != source) return new(false, "The page changed before its text could be shared.");
        return new(true, shared);
    }

    private async Task<bool> ReviewAsync(string title, string text, string action, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        var pending = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        decision = pending;
        question.Text = title;
        preview.Text = text;
        allow.Content = action;
        allow.ToolTip = action;
        System.Windows.Automation.AutomationProperties.SetName(allow, action);
        approval.Visibility = Visibility.Visible;
        if (!offline && !IsActive) Activate();
        try
        {
            var accepted = await pending.Task.WaitAsync(token);
            token.ThrowIfCancellationRequested();
            return accepted;
        }
        finally
        {
            decision = null;
            approval.Visibility = Visibility.Collapsed;
            preview.Text = "";
        }
    }

    private async Task InitializeAsync(CancellationToken token)
    {
        profileFolder = Directory.CreateTempSubdirectory("Search-agent-").FullName;
        var options = new CoreWebView2EnvironmentOptions
        {
            ExclusiveUserDataFolderAccess = true,
            AllowSingleSignOnUsingOSPrimaryAccount = false,
            AreBrowserExtensionsEnabled = false,
            AdditionalBrowserArguments =
                "--disable-background-networking --disable-component-update --disable-sync --no-proxy-server --auth-schemes=basic"
                + (offline ? " --host-resolver-rules=\"MAP * ~NOTFOUND\"" : "")
        };
        var environment = await CoreWebView2Environment.CreateAsync(userDataFolder: profileFolder, options: options);
        token.ThrowIfCancellationRequested();
        if (!string.Equals(environment.UserDataFolder, profileFolder, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("The agent browser profile was redirected.");
        var profile = environment.CreateCoreWebView2ControllerOptions();
        profile.ProfileName = "SearchAgent";
        profile.IsInPrivateModeEnabled = true;
        await view.EnsureCoreWebView2Async(environment, profile);
        token.ThrowIfCancellationRequested();
        if (view.CoreWebView2 is not { Profile.IsInPrivateModeEnabled: true } web ||
            web.Profile.ProfileName != profile.ProfileName)
            throw new InvalidOperationException("An isolated InPrivate controller is required.");

        web.Settings.IsScriptEnabled = false;
        web.Settings.AreHostObjectsAllowed = false;
        web.Settings.IsWebMessageEnabled = false;
        web.Settings.AreDevToolsEnabled = false;
        web.Settings.AreBrowserAcceleratorKeysEnabled = false;
        web.Settings.AreDefaultContextMenusEnabled = false;
        web.Settings.AreDefaultScriptDialogsEnabled = false;
        web.Settings.IsBuiltInErrorPageEnabled = false;
        web.Profile.IsGeneralAutofillEnabled = false;
        web.Profile.IsPasswordAutosaveEnabled = false;
        web.IsMuted = true;
        web.NavigationStarting += NavigationStarting;
        web.NavigationCompleted += NavigationCompleted;
        web.SourceChanged += (_, args) =>
        {
            if (!args.IsNewDocument && navigation is { Id: null } pending &&
                HttpsAddress(web.Source)?.AbsoluteUri == pending.Target.AbsoluteUri)
                pending.Completion.TrySetResult(true);
        };
        web.FrameNavigationStarting += (_, args) => args.Cancel = true;
        web.NewWindowRequested += (_, args) => args.Handled = true;
        web.LaunchingExternalUriScheme += (_, args) => args.Cancel = true;
        web.PermissionRequested += (_, args) =>
        {
            args.SavesInProfile = false;
            args.State = CoreWebView2PermissionState.Deny;
        };
        web.ScreenCaptureStarting += (_, args) => args.Cancel = true;
        web.DownloadStarting += (_, args) => { args.Cancel = true; args.Handled = true; };
        web.BasicAuthenticationRequested += (_, args) => args.Cancel = true;
        web.ClientCertificateRequested += (_, args) => { args.Handled = true; args.Cancel = true; };
        web.ServerCertificateErrorDetected += (_, args) => args.Action = CoreWebView2ServerCertificateErrorAction.Cancel;
        web.AddWebResourceRequestedFilter("*", CoreWebView2WebResourceContext.All,
            CoreWebView2WebResourceRequestSourceKinds.All);
        web.WebResourceRequested += (_, args) => Respond(environment, args);
        core = web;
    }

    private async Task<bool> NavigateAsync(Uri uri, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        if (core is not { } web) return false;
        web.CookieManager.DeleteAllCookies();
        loadedSource = null;
        resourceOrigin = uri;
        pageCover.Visibility = Visibility.Visible;
        var pending = new PendingNavigation(uri);
        navigation = pending;
        try
        {
            web.Navigate(uri.AbsoluteUri);
            if (!await pending.Completion.Task.WaitAsync(LoadTimeout, token))
                return false;
            token.ThrowIfCancellationRequested();
            loadedSource = web.Source;
            pageCover.Visibility = Visibility.Collapsed;
            return true;
        }
        finally
        {
            navigation = null;
            if (loadedSource is null)
            {
                resourceOrigin = null;
                if (!closed) web.Stop();
            }
        }
    }

    private void NavigationStarting(object? sender, CoreWebView2NavigationStartingEventArgs args)
    {
        if (closed || navigation is not { } pending)
        {
            args.Cancel = true;
            return;
        }
        var target = HttpsAddress(args.Uri);
        if (pending.Id is null && !args.IsRedirected && target?.AbsoluteUri == pending.Target.AbsoluteUri)
        {
            pending.Id = args.NavigationId;
            return;
        }
        if (pending.Id == args.NavigationId && args.IsRedirected && target is not null && SameOrigin(target, pending.Target))
            return;

        args.Cancel = true;
        if (pending.Id == args.NavigationId) pending.Completion.TrySetResult(false);
    }

    private void NavigationCompleted(object? sender, CoreWebView2NavigationCompletedEventArgs args)
    {
        if (navigation is { } pending && pending.Id == args.NavigationId && core is { } web)
            pending.Completion.TrySetResult(args.IsSuccess && HttpsAddress(web.Source) is { } source &&
                SameOrigin(source, pending.Target));
    }

    private void Respond(CoreWebView2Environment environment, CoreWebView2WebResourceRequestedEventArgs args)
    {
        var request = args.Request;
        if (!closed && resourceOrigin is { } origin && HttpsAddress(request.Uri) is { } target &&
            SameOrigin(origin, target) && request.Method == "GET" &&
            args.ResourceContext is CoreWebView2WebResourceContext.Document or CoreWebView2WebResourceContext.Stylesheet
                or CoreWebView2WebResourceContext.Image or CoreWebView2WebResourceContext.Font)
        {
            foreach (var header in new[] { "Cookie", "Authorization", "Proxy-Authorization", "Referer" })
                if (request.Headers.Contains(header)) request.Headers.RemoveHeader(header);
            if (!offline) return;
            if (fixture?.Invoke(target) is { } response)
            {
                args.Response = environment.CreateWebResourceResponse(
                    new MemoryStream(Encoding.UTF8.GetBytes(response.Body), writable: false),
                    response.Status, "Agent fixture", response.Headers);
                return;
            }
        }
        args.Response = environment.CreateWebResourceResponse(null, 403, "Forbidden", "");
    }

    private static Uri? HttpsAddress(string? text)
    {
        if (text is null || text.Length > 8192 || text.Any(c => char.IsWhiteSpace(c) || char.IsControl(c) || c == '\\') ||
            !text.StartsWith("https://", StringComparison.OrdinalIgnoreCase) ||
            !Uri.TryCreate(text, UriKind.Absolute, out var address) || !address.IsWellFormedOriginalString() ||
            address.Scheme != Uri.UriSchemeHttps || address.UserInfo.Length != 0 ||
            address.HostNameType is not (UriHostNameType.Dns or UriHostNameType.IPv4 or UriHostNameType.IPv6))
            return null;
        // Show and navigate to the same canonical spelling, including IDN labels.
        try { return new UriBuilder(address) { Host = address.IdnHost }.Uri; }
        catch (UriFormatException) { return null; }
    }

    private static bool SameOrigin(Uri left, Uri right) =>
        left.Port == right.Port && string.Equals(left.IdnHost, right.IdnHost, StringComparison.OrdinalIgnoreCase);

    private static async Task ScrollPageAsync(CoreWebView2 web, bool up)
    {
        try
        {
            await web.ExecuteScriptAsync(up ? "window.scrollBy(0, -120)" : "window.scrollBy(0, 120)");
        }
        catch (Exception error) when (error is COMException or InvalidOperationException) { }
    }

    private static async Task RemoveProfileAsync(string folder, Task? initialization)
    {
        if (initialization is not null)
        {
            try { await initialization.ConfigureAwait(false); }
            catch (Exception) { }
        }
        for (var attempt = 0; attempt < 20; attempt++)
        {
            try
            {
                if (!Directory.Exists(folder) || (File.GetAttributes(folder) & FileAttributes.ReparsePoint) != 0) return;
                Directory.Delete(folder, recursive: true);
                return;
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException)
            {
                await Task.Delay(250).ConfigureAwait(false);
            }
        }
    }

    private sealed class PendingNavigation(Uri target)
    {
        internal Uri Target { get; } = target;
        internal ulong? Id { get; set; }
        internal TaskCompletionSource<bool> Completion { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
    }

    // The WebView runs no page scripts. These fixed host scripts accept no agent or page input.
    private const string ReadVisibleText = """
        (() => {
            if (!document.body || !['text/html', 'text/plain'].includes(document.contentType)) return '';
            const excluded = 'a,area,button,input,select,textarea,option,label,form,details,summary,iframe,object,embed,' +
                'video,audio,canvas,svg,script,style,template,[hidden],[inert],[contenteditable],[tabindex],[aria-hidden="true"],' +
                '[role="button"],[role="link"],[role="textbox"],[role="combobox"],[role="checkbox"],[role="radio"],' +
                '[role="switch"],[role="menu"],[role="listbox"],[role="slider"],[role="spinbutton"]';
            const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
            const range = document.createRange();
            const lines = [];
            let length = 0;
            for (let node, visited = 0; visited < 8000 && (node = walker.nextNode()); visited++) {
                const element = node.parentElement;
                if (!element || element.closest(excluded) || node.length > 12000 ||
                    !element.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true, contentVisibilityAuto: true }))
                    continue;
                const line = node.data.replace(/\s+/g, ' ').trim();
                if (!line) continue;
                const style = getComputedStyle(element);
                if (style.webkitTextSecurity !== 'none' || /^rgba\(.*,\s*0\)$|\/\s*0\)$/.test(style.webkitTextFillColor))
                    continue;
                let obscured = false;
                for (let ancestor = element; ancestor && !obscured; ancestor = ancestor.parentElement) {
                    const css = getComputedStyle(ancestor);
                    obscured = css.filter !== 'none' || css.clipPath !== 'none' || css.maskImage !== 'none';
                }
                if (obscured) continue;
                range.selectNodeContents(node);
                const boxes = [...range.getClientRects()];
                if (!boxes.length || !boxes.every(box => {
                    if (box.width <= 0 || box.height <= 0 || box.left < 0 || box.top < 0 ||
                        box.right > document.documentElement.clientWidth || box.bottom > document.documentElement.clientHeight)
                        return false;
                    const insetX = Math.min(1, box.width / 2), insetY = Math.min(1, box.height / 2);
                    const center = [(box.left + box.right) / 2, (box.top + box.bottom) / 2];
                    return [center, [box.left + insetX, box.top + insetY], [box.right - insetX, box.top + insetY],
                        [box.left + insetX, box.bottom - insetY], [box.right - insetX, box.bottom - insetY]]
                        .every(([x, y]) => document.elementFromPoint(x, y) === element);
                })) continue;
                if (length + line.length + 1 > 12000) break;
                lines.push(line);
                length += line.length + 1;
            }
            return lines.join('\n');
        })()
        """;
}
