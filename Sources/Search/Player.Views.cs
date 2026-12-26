using System.Runtime.InteropServices;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private readonly HashSet<CoreWebView2Frame> mediaFrames = [];
    private readonly string heldMedia = "__searchHeld" + Guid.NewGuid().ToString("N");
    private bool noisy;
    private DateTimeOffset? lastHeard;
    private int playerRevision;
    private bool changingPlayer;

    private void MediaFrameCreated(object? sender, CoreWebView2FrameCreatedEventArgs args)
    {
        if (disposed || !mediaFrames.Add(args.Frame)) return;
        var frame = args.Frame;
        frame.Destroyed += (_, _) => mediaFrames.Remove(frame);
        try { frame.FrameCreated += MediaFrameCreated; }
        catch (Exception error) when (error is COMException or InvalidOperationException or NotImplementedException) { }
    }

    private void PlayerSoundChanged()
    {
        if (disposed || Tab.PlayingAudio == noisy) return;
        noisy = Tab.PlayingAudio;
        lastHeard = DateTimeOffset.UtcNow;
        app.MediaSoundChanged(this, noisy);
        owner.Players.Heard(Tab.Id, noisy);
        owner.RefreshPlayers();
    }

    internal bool LeftLongEnough(DateTimeOffset now, TimeSpan wait) =>
        Player.LeftLongEnough(Tab.LastUsed, lastHeard, now, wait);

    private void ForgetPlayer()
    {
        owner.ForgetFloatingVideo(this);
        playerRevision++;
        changingPlayer = false;
        noisy = false;
        app.ForgetMediaKeys(this);
        Tab.PlayingAudio = false;
        lastHeard = null;
        owner.Players.Forget(Tab.Id);
        owner.RefreshPlayers();
    }

    internal void PutAwayPlayer()
    {
        if (!owner.Players.IsPaused(Tab.Id)) return;
        playerRevision++;
        changingPlayer = false;
        owner.Players.PutAway(Tab.Id);
        // Detach the references without playing the page's paused media.
        _ = RunOnMediaFrames("delete window." + heldMedia);
        owner.RefreshPlayers();
    }

    internal async Task TogglePlayer()
    {
        if (disposed || changingPlayer || visible || !app.Prefs.ShowsPlayer || Core is not { IsSuspended: false }) return;
        var resume = owner.Players.IsPaused(Tab.Id);
        if (!resume && !noisy) return;
        changingPlayer = true;
        var request = ++playerRevision;
        if (!resume) owner.Players.Pause(Tab.Id);
        try
        {
            var script = (resume ? Player.Again : Player.Script).Replace("__officeStilled", heldMedia, StringComparison.Ordinal);
            var count = await RunOnMediaFrames(script);
            if (disposed || request != playerRevision) return;
            if (count == 0)
            {
                owner.Players.PutAway(Tab.Id);
                owner.Players.Heard(Tab.Id, noisy);
                owner.Status("Control this audio from its tab.");
            }
            else if (resume)
            {
                owner.Players.PutAway(Tab.Id);
                owner.Players.Heard(Tab.Id, true);
            }
            owner.RefreshPlayers();
        }
        finally
        {
            if (request == playerRevision) changingPlayer = false;
        }
    }

    private async Task<int> RunOnMediaFrames(string code)
    {
        if (Core is not { } core) return 0;
        var tasks = new List<Task<int>> { Run(core.ExecuteScriptAsync) };
        tasks.AddRange(mediaFrames.ToArray().Select(frame => Run(frame.ExecuteScriptAsync)));
        return (await Task.WhenAll(tasks)).Sum();

        async Task<int> Run(Func<string, Task<string>> script)
        {
            var response = await RunMediaScript(script, code);
            return int.TryParse(response, out var count) && count > 0 ? Math.Min(count, 100000) : 0;
        }
    }

    private static async Task<string?> RunMediaScript(Func<string, Task<string>> script, string code)
    {
        try { return await script(code).WaitAsync(TimeSpan.FromSeconds(3)); }
        catch (Exception error) when (error is COMException or InvalidOperationException or NotImplementedException
            or TimeoutException or OperationCanceledException) { return null; }
    }
}

internal sealed partial class BrowserWindow
{
    internal PlayerStack Players { get; } = new();
    private StackPanel? playerRows;
    private bool playerUpdatePending;

    private void AddPlayerRows()
    {
        playerRows = null;
        if (icons || top || !Prefs.ShowsPlayer || Transient) return;
        var rows = new StackPanel();
        playerRows = rows;
        var scroller = new ScrollViewer
        {
            Content = rows, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto, MaxHeight = Math.Max(58, ActualHeight * .35)
        };
        DockPanel.SetDock(scroller, Dock.Bottom);
        sidebar.Children.Add(scroller);
        if (SpotifyPlayer.HasRoom(Prefs) && !PrivateWindow && Active?.Private != true && !app.IsTest)
        {
            IDisposable? subscription = null;
            rows.Loaded += (_, _) =>
            {
                if (rows == playerRows)
                    subscription ??= app.Spotify.Watch(RefreshPlayers, Prefs.SpotifyRowStyle == SpotifyRowStyle.AlbumArt);
            };
            rows.Unloaded += (_, _) => { subscription?.Dispose(); subscription = null; };
        }
        DrawPlayers();
    }

    internal void RefreshPlayers()
    {
        if (closed || playerUpdatePending || playerRows == null) return;
        playerUpdatePending = true;
        Dispatcher.BeginInvoke(DispatcherPriority.Background, () =>
        {
            playerUpdatePending = false;
            if (!closed && playerRows?.IsLoaded == true) DrawPlayers();
        });
    }

    private void DrawPlayers()
    {
        if (playerRows == null) return;
        playerRows.Children.Clear();
        foreach (var tab in Players.Rows(Prefs, SpaceRows, browser.Space, PrivateWindow || Active?.Private == true))
        {
            if (!web.TryGetValue(tab.Id, out var target) || target.IsDisposed || target.Profile != CurrentProfile) continue;
            var paused = Players.IsPaused(tab.Id);
            var contents = new DockPanel();
            var badge = MakeTabBadge(tab);
            badge.Margin = new Thickness(0, 0, 8, 0);
            DockPanel.SetDock(badge, Dock.Left);
            contents.Children.Add(badge);
            contents.Children.Add(Design.Text(tab.Label, "Muted", Prefs.RoomyTabs ? 14 : 12.5));
            var buttons = new StackPanel { Orientation = Orientation.Horizontal };
            Button? dismiss = null;
            if (paused)
            {
                dismiss = TransportButton("\uE711", "Put away " + tab.Label, target.PutAwayPlayer);
                buttons.Children.Add(dismiss);
            }
            buttons.Children.Add(TransportButton(paused ? "\uE768" : "\uE769",
                (paused ? "Play " : "Pause ") + tab.Label, () => _ = target.TogglePlayer()));
            var card = PlayerCard(contents, buttons, "Go to playing tab " + tab.Label, () => GoToPlayer(tab),
                Prefs.RoomyTabs ? 36 : 30);
            if (dismiss != null)
            {
                dismiss.Opacity = 0;
                card.MouseEnter += (_, _) => dismiss.Opacity = 1;
                card.MouseLeave += (_, _) => dismiss.Opacity = dismiss.IsKeyboardFocused ? 1 : 0;
                dismiss.IsKeyboardFocusedChanged += (_, _) =>
                    dismiss.Opacity = dismiss.IsKeyboardFocused || card.IsMouseOver ? 1 : 0;
            }
            playerRows.Children.Add(card);
        }
        if (!PrivateWindow && Active?.Private != true && SpotifyPlayer.HasRoom(Prefs) && app.Spotify.Player.ShowsRow)
            playerRows.Children.Add(SpotifyRow());
    }

    private void GoToPlayer(Tab tab)
    {
        var space = SpaceRows.FirstOrDefault(item => item.Tabs.Contains(tab));
        if (space == null || space.Profile != browser.Space.Profile || tab.Private != (PrivateWindow || Active?.Private == true)) return;
        if (space != browser.Space) ChangeSpace(space);
        Select(tab);
    }

    private static Button TransportButton(string glyph, string title, Action run)
    {
        var button = Design.Button(Design.Icon(glyph, "Muted", 9), title, run);
        button.Padding = new Thickness(0);
        button.MinHeight = button.Height = button.Width = 20;
        button.Tag = new CornerRadius(10);
        button.VerticalAlignment = VerticalAlignment.Center;
        return button;
    }

    private static Border PlayerCard(FrameworkElement content, FrameworkElement controls, string title,
        Action select, double height, bool artwork = false)
    {
        var row = new DockPanel { Margin = new Thickness(0, 0, artwork ? 4 : 6, 0) };
        DockPanel.SetDock(controls, Dock.Right);
        row.Children.Add(controls);
        var visit = Design.Button(content, title, select);
        visit.Padding = new Thickness(artwork ? 3 : 8, 0, 2, 0);
        visit.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        visit.MinHeight = 0;
        row.Children.Add(visit);
        var card = new Border
        {
            CornerRadius = new CornerRadius(9), BorderThickness = new Thickness(1),
            Height = height, Margin = new Thickness(2, 4, 3, 3), Child = row
        };
        Design.Use(card, Border.BorderBrushProperty, "Hairline");
        return card;
    }

    private FrameworkElement SpotifyRow()
    {
        var spotify = app.Spotify;
        var player = spotify.Player;
        var track = player.Track!;
        var tall = Prefs.SpotifyRowStyle == SpotifyRowStyle.AlbumArt;
        var art = tall && LiveColumnWidth >= 192;
        var side = art ? Prefs.RoomyTabs ? 42 : 36 : 15;
        var content = new DockPanel();
        var icon = new Border
        {
            Height = side, Width = side, CornerRadius = new CornerRadius(4),
            VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 7, 0),
            Child = art && spotify.Cover != null
                ? new Image { Source = spotify.Cover, Stretch = Stretch.UniformToFill }
                : Design.Icon("\uE8D6", "Muted", 13)
        };
        DockPanel.SetDock(icon, Dock.Left);
        content.Children.Add(icon);
        var labels = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        if (LiveColumnWidth >= 165)
        {
            labels.Children.Add(Marquee(art ? track.Title : player.Label, Prefs.RoomyTabs ? 14 : 12.5));
            if (art) labels.Children.Add(Marquee(track.Artist, Prefs.RoomyTabs ? 12.5 : 11));
        }
        content.Children.Add(labels);
        var buttons = new StackPanel { Orientation = Orientation.Horizontal };
        void Add(string glyph, string text, SpotifyCommand command) =>
            buttons.Children.Add(TransportButton(glyph, text + " in Spotify", () => _ = spotify.Send(command)));
        Add("\uE892", "Previous", SpotifyCommand.Previous);
        if (player.PausedFromHere) Add("\uE768", "Play", SpotifyCommand.Play);
        else Add("\uE769", "Pause", SpotifyCommand.Pause);
        Add("\uE893", "Next", SpotifyCommand.Next);
        var card = PlayerCard(content, buttons, "Go to Spotify", () =>
        {
            if (!spotify.Activate()) Status("Spotify is not available in a desktop window.");
        }, tall ? Prefs.RoomyTabs ? 50 : 44 : Prefs.RoomyTabs ? 36 : 30, tall);
        var container = new Grid();
        container.Children.Add(card);
        var dismiss = TransportButton("\uE711", "Put away Spotify", spotify.Hide);
        dismiss.HorizontalAlignment = HorizontalAlignment.Right;
        dismiss.VerticalAlignment = VerticalAlignment.Top;
        dismiss.MinHeight = dismiss.Height = dismiss.Width = 15;
        Design.Use(dismiss, Control.BackgroundProperty, "Tile");
        if (!player.PausedFromHere)
        {
            dismiss.Opacity = 0;
            container.MouseEnter += (_, _) => dismiss.Opacity = 1;
            container.MouseLeave += (_, _) => dismiss.Opacity = dismiss.IsKeyboardFocused ? 1 : 0;
            dismiss.IsKeyboardFocusedChanged += (_, _) =>
                dismiss.Opacity = dismiss.IsKeyboardFocused || container.IsMouseOver ? 1 : 0;
        }
        container.Children.Add(dismiss);
        return container;
    }

    private FrameworkElement Marquee(string text, double size)
    {
        var label = Design.Text(text, "Muted", size);
        label.TextTrimming = TextTrimming.None;
        var shift = new TranslateTransform();
        label.RenderTransform = shift;
        var slide = new StackPanel { Orientation = Orientation.Horizontal, ClipToBounds = true };
        slide.Children.Add(label);
        slide.MouseEnter += (_, _) =>
        {
            var distance = label.ActualWidth - slide.ActualWidth;
            if (distance <= 1 || Prefs.InstantMotion || !SystemParameters.ClientAreaAnimation) return;
            shift.BeginAnimation(TranslateTransform.XProperty,
                new DoubleAnimation(0, -distance, TimeSpan.FromSeconds(Math.Max(2, distance / 28)))
                {
                    BeginTime = TimeSpan.FromSeconds(.4), AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever
                });
        };
        slide.MouseLeave += (_, _) => shift.BeginAnimation(TranslateTransform.XProperty, null);
        return slide;
    }
}
