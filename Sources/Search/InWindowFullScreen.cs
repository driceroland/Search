using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows.Interop;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Forms = System.Windows.Forms;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private FrameworkElement? fullScreenPlaceholder;

    internal void PresentFullScreen(Grid layer, Action bringBack, Action leave)
    {
        // Keep the tab, controller, profile and document alive. Only the
        // composition control moves, so redrawing split panes is harmless.
        container.Children.Remove(control);
        layer.Children.Insert(0, control);
        var actions = new StackPanel
        {
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
        };
        actions.Children.Add(Design.Button("Show full screen", "Show full screen", bringBack, "Tile"));
        actions.Children.Add(Design.Button("Return to tab", "Return to tab", leave));
        fullScreenPlaceholder = actions;
        container.Children.Add(actions);
    }

    internal void ReturnFromFullScreen(Grid layer)
    {
        layer.Children.Remove(control);
        if (fullScreenPlaceholder != null) container.Children.Remove(fullScreenPlaceholder);
        fullScreenPlaceholder = null;
        if (!disposed && control.Parent == null) container.Children.Insert(0, control);
    }

    internal void FocusFullScreen()
    {
        if (!app.IsTest && !disposed && control.IsVisible) control.Focus();
    }

    internal async Task LeaveDocumentFullScreen()
    {
        if (Core is not { ContainsFullScreenElement: true } core) return;
        var revision = currentNavigationId;
        try
        {
            // Use an isolated world. A site may replace its own exitFullscreen
            // function, but it does not get to intercept the browser's exit.
            using var tree = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.getFrameTree", "{}"));
            var frameId = tree.RootElement.GetProperty("frameTree").GetProperty("frame").GetProperty("id").GetString();
            if (disposed || revision != currentNavigationId || !core.ContainsFullScreenElement) return;
            using var world = JsonDocument.Parse(await core.CallDevToolsProtocolMethodAsync("Page.createIsolatedWorld",
                JsonSerializer.Serialize(new { frameId, worldName = "Search.FullScreen" })));
            var contextId = world.RootElement.GetProperty("executionContextId").GetInt32();
            if (disposed || revision != currentNavigationId || !core.ContainsFullScreenElement || owner.PageFillsScreen(this)) return;
            await core.CallDevToolsProtocolMethodAsync("Runtime.evaluate", JsonSerializer.Serialize(new
            {
                contextId,
                expression = "if (document.fullscreenElement) document.exitFullscreen().catch(() => {}); void 0"
            }));
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or JsonException or
            KeyNotFoundException or ArgumentException)
        {
            if (!disposed && revision == currentNavigationId && !owner.PageFillsScreen(this))
                await Execute("if (document.fullscreenElement) document.exitFullscreen().catch(() => {}); void 0");
        }
    }
}

internal sealed partial class BrowserWindow
{
    private TabPage? fullScreenPage;
    private Window? fullScreenVideo;
    private Grid? fullScreenLayer;
    private bool pageStartedWindowFullScreen;
    private bool routingVideoKey;

    internal bool PageFillsScreen(TabPage target) => fullScreenPage == target;

    internal void OnWebFullscreen(TabPage target, bool value)
    {
        if (closed || target.IsDisposed) return;
        // A composition controller may be in the middle of its own event.
        // Leave that callback before moving the control between visual trees.
        _ = Dispatcher.BeginInvoke(DispatcherPriority.Input, () =>
        {
            if (closed || target.IsDisposed) return;
            if (!value)
            {
                if (fullScreenPage == target) EndPageFullScreen(requestExit: false);
                return;
            }
            if (target.Core is not { ContainsFullScreenElement: true } || fullScreenPage == target) return;
            if ((peek ?? ActivePage) != target || !target.View.IsVisible || (!app.IsTest && !IsActive))
            {
                _ = target.LeaveDocumentFullScreen();
                return;
            }
            if (fullScreenPage != null) EndPageFullScreen(requestExit: true);
            EnterPageFullScreen(target);
        });
    }

    private void EnterPageFullScreen(TabPage target)
    {
        ForgetFloatingVideo(target);
        ResetFullScreenEscape();
        CancelPageCapture();
        DismissOverlay();
        if (findTerm != null) CloseFind();
        target.CancelPicker();
        fullScreenPage = target;
        RefreshLoadingLine();
        RefreshFullScreenMenuBar();
        videoKeepsBrowser = Prefs.KeepsWindow;
        var layer = fullScreenLayer = new Grid { Background = Brushes.Black };
        var inWindow = Prefs.FullScreenInWindow;
        pageStartedWindowFullScreen = inWindow && !fullScreen;
        try
        {
            if (inWindow)
            {
                if (pageStartedWindowFullScreen) EnterWindowFullScreen();
                root.Children.Add(layer);
                Panel.SetZIndex(layer, 150);
            }
            else
            {
                var screen = Forms.Screen.FromHandle(new WindowInteropHelper(this).Handle);
                var video = fullScreenVideo = new Window
                {
                    Title = FullScreenTitle.label(target.Tab.Title, target.Source), Background = Brushes.Black,
                    WindowStyle = WindowStyle.None, ResizeMode = ResizeMode.NoResize, ShowActivated = !app.IsTest,
                    WindowStartupLocation = WindowStartupLocation.Manual, Content = layer, Icon = Icon,
                    ShowInTaskbar = !app.IsTest
                };
                Design.Apply(video, Prefs.Look);
                video.PreviewKeyDown += VideoKeyDown;
                video.PreviewKeyUp += VideoKeyUp;
                video.PreviewMouseMove += (_, args) => RevealFullScreenExit(args.GetPosition(video));
                video.SourceInitialized += (_, _) => WindowCorners.DisableFrame(new WindowInteropHelper(video).Handle);
                video.Closing += (_, _) =>
                {
                    if (fullScreenVideo == video) EndPageFullScreen(requestExit: true, closeVideo: false);
                };
                // Place it on the correct monitor (or offscreen in smoke tests)
                // before creating its HWND, avoiding a flash on another display.
                var dpi = VisualTreeHelper.GetDpi(this);
                video.Left = app.IsTest ? -30000 : screen.Bounds.Left / dpi.DpiScaleX;
                video.Top = app.IsTest ? -30000 : screen.Bounds.Top / dpi.DpiScaleY;
                video.Width = screen.Bounds.Width / dpi.DpiScaleX;
                video.Height = screen.Bounds.Height / dpi.DpiScaleY;
                video.Show();
                CoverMonitor(video, screen);
                if (!target.ReparentWebView(video))
                    throw new InvalidOperationException("The live page could not move to the full-screen window.");
            }

            target.PresentFullScreen(layer, () => FrontFullScreenPage(target.Tab), () => EndPageFullScreen(requestExit: true));
            if (!inWindow && !videoKeepsBrowser && IsVisible)
            {
                // Hiding the original HWND disables subsequent Fullscreen
                // API requests in WebView2. Minimize it while the video owns
                // the screen, and restore exactly the state it had on entry.
                stateBehindVideo = WindowState;
                WindowState = WindowState.Minimized;
            }
            ShowFullScreenMessage();
            target.FocusFullScreen();
        }
        catch (Exception error) when (error is InvalidOperationException or COMException or ArgumentException)
        {
            EndPageFullScreen(requestExit: true);
            if (!closed) Status("Couldn’t open full screen.");
        }
    }

    private void EndPageFullScreen(bool requestExit, bool closeVideo = true)
    {
        if (fullScreenPage is not { } target || fullScreenLayer is not { } layer) return;
        var video = fullScreenVideo;
        var restoreWindow = pageStartedWindowFullScreen;
        var savedState = stateBehindVideo;
        fullScreenPage = null;
        RefreshLoadingLine();
        RefreshFullScreenMenuBar();
        fullScreenLayer = null;
        fullScreenVideo = null;
        pageStartedWindowFullScreen = false;
        stateBehindVideo = null;
        videoKeepsBrowser = false;
        ResetFullScreenEscape();
        if (requestExit && !closed) _ = target.LeaveDocumentFullScreen();
        var returned = closed || video == null || target.IsDisposed || target.ReparentWebView(this);
        target.ReturnFromFullScreen(layer);
        root.Children.Remove(layer);
        if (video != null)
        {
            video.PreviewKeyDown -= VideoKeyDown;
            video.PreviewKeyUp -= VideoKeyUp;
            video.Content = null;
            if (closeVideo) video.Close();
        }
        if (closed) return;
        if (savedState.HasValue && WindowState == WindowState.Minimized) WindowState = savedState.Value;
        if (restoreWindow) LeaveWindowFullScreen();
        if (!returned)
        {
            if (web.GetValueOrDefault(target.Tab.Id) == target)
            {
                web.Remove(target.Tab.Id);
                target.Dispose();
                RenderPanes();
            }
            else if (target == peek) DismissPeek();
            return;
        }
        if (!target.IsDisposed)
        {
            target.SetVisible(target == peek || SplitPaneIsVisible(target.Tab.Id));
            if ((peek ?? ActivePage) == target) target.FocusPage();
        }
    }

    internal void ForgetFullScreen(TabPage target)
    {
        if (fullScreenPage == target) EndPageFullScreen(requestExit: false);
    }

    private void SyncPageFullScreen()
    {
        if (fullScreenPage != null && !videoKeepsBrowser && fullScreenPage != (peek ?? ActivePage))
            EndPageFullScreen(requestExit: true);
    }

    private void VideoKeyDown(object sender, KeyEventArgs args)
    {
        var key = args.Key == Key.System ? args.SystemKey : args.Key;
        if (args.IsRepeat)
        {
            if (key == Key.Escape) args.Handled = true;
            return;
        }
        routingVideoKey = true;
        try { args.Handled = RunShortcut(key, Keyboard.Modifiers); }
        finally { routingVideoKey = false; }
    }

    private void VideoKeyUp(object sender, KeyEventArgs args)
    {
        if (KeepFullScreenKeyUp(args.Key)) args.Handled = true;
    }

    private bool HandlePageFullScreenKey(Key key, ModifierKeys mods)
    {
        if (fullScreenPage is not { } target || fullScreenVideo != null && !routingVideoKey) return false;
        if (key == Key.Escape)
        {
            if (switchMode || cyclingRecent) DismissOverlay();
            if (target.ReleasePointer()) return true;
            if (escapeSequence.ShouldLeave(target, Environment.TickCount64, Prefs.EscapeTwice))
                EndPageFullScreen(requestExit: true);
            else ShowFullScreenMessage(target);
            return true;
        }
        if (key == Key.F11 && mods == ModifierKeys.None && !Prefs.Shortcuts.ContainsKey("fullscreen"))
        {
            EndPageFullScreen(requestExit: true);
            return true;
        }
        // Switching tabs from the player's keyboard returns the video to its
        // tab. A user browsing the other window can keep the video running.
        if (mods.HasFlag(ModifierKeys.Control) && key is Key.Tab or Key.T or >= Key.D1 and <= Key.D9)
            EndPageFullScreen(requestExit: true);
        return false;
    }
}
