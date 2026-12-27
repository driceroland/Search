using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Web.WebView2.Core;

namespace Search.Windows;

internal sealed partial class TabPage
{
    private sealed class MediaDocument(Func<string, Task<string>> Execute)
    {
        internal readonly Func<string, Task<string>> Run = Execute;
        internal MediaSnapshot? Snapshot;
        internal int Revision;
        internal int Started;
        internal bool Held;

        internal bool Reset()
        {
            var changed = Snapshot != null || Held;
            Revision++;
            Snapshot = null;
            Held = false;
            Started = 0;
            return changed;
        }
    }

    private sealed record MediaSnapshot(string DocumentId, bool Playing, bool Ready, string Title, string Artist,
        bool Previous, bool Next);
    internal readonly record struct PlayerTrack(string Title, string Artist, bool Previous, bool Next);

    private static readonly Lazy<string> PlayerScript = new(() =>
    {
        using var stream = typeof(TabPage).Assembly.GetManifestResourceStream("Search.Windows.Assets.Player.js")!;
        using var reader = new StreamReader(stream);
        return reader.ReadToEnd();
    });

    private readonly Dictionary<CoreWebView2Frame, MediaDocument> mediaFrames = [];
    private readonly string playerChannel = "__searchPlayer" + Guid.NewGuid().ToString("N");
    private MediaDocument? mainMedia;
    private bool noisy;
    private DateTimeOffset? lastHeard;
    private int playerRevision;
    private int mediaOrder;
    private bool changingPlayer;

    private IEnumerable<MediaDocument> MediaDocuments() =>
        mainMedia is { } main ? mediaFrames.Values.Prepend(main) : mediaFrames.Values;

    private async Task InstallPlayer(CoreWebView2 core)
    {
        var main = mainMedia = new(core.ExecuteScriptAsync);
        core.WebMessageReceived += (_, args) => ReadPlayer(main, args);
        core.FrameCreated += MediaFrameCreated;
        await core.AddScriptToExecuteOnDocumentCreatedAsync(
            PlayerScript.Value.Replace("__SEARCH_PLAYER_KEY__", playerChannel, StringComparison.Ordinal));
    }

    private void MediaFrameCreated(object? sender, CoreWebView2FrameCreatedEventArgs args)
    {
        var frame = args.Frame;
        var media = new MediaDocument(frame.ExecuteScriptAsync);
        if (disposed || !mediaFrames.TryAdd(frame, media)) return;
        frame.ContentLoading += (_, _) => ClearMediaDocument(media);
        frame.Destroyed += (_, _) =>
        {
            mediaFrames.Remove(frame);
            ClearMediaDocument(media);
        };
        frame.WebMessageReceived += (_, message) => ReadPlayer(media, message);
        try { frame.FrameCreated += MediaFrameCreated; }
        catch (Exception error) when (error is COMException or InvalidOperationException or NotImplementedException) { }
    }

    // Some WebView2 builds leave a detached srcdoc frame without sending Destroyed.
    private void PruneMediaFrames()
    {
        foreach (var frame in mediaFrames.Keys.Where(frame => frame.IsDestroyed() != 0).ToArray())
            if (mediaFrames.Remove(frame, out var media)) ClearMediaDocument(media);
    }

    private void ClearMediaDocument(MediaDocument document)
    {
        if (!document.Reset() || disposed || IsPeek) return;
        if (!changingPlayer && owner.Players.IsPaused(Tab.Id) && !MediaDocuments().Any(media => media.Held))
        {
            owner.Players.PutAway(Tab.Id);
            owner.Players.Heard(Tab.Id, noisy);
        }
        owner.RefreshPlayers();
    }

    private void ReadPlayer(MediaDocument media, CoreWebView2WebMessageReceivedEventArgs args)
    {
        if (disposed) return;
        var message = args.WebMessageAsJson;
        if (message.Length > 8192 || !message.StartsWith("\"" + playerChannel + ":", StringComparison.Ordinal)) return;
        try
        {
            var payload = JsonSerializer.Deserialize<string>(message);
            if (payload == null) return;
            using var json = JsonDocument.Parse(payload[(playerChannel.Length + 1)..]);
            var data = json.RootElement;
            if (data.ValueKind != JsonValueKind.Object || Text("documentId") is not { Length: > 0 } id) return;
            var snapshot = new MediaSnapshot(id, Flag("playing"), Flag("ready"), Text("title"), Text("artist"),
                Flag("previous"), Flag("next"));
            if (media.Snapshot == snapshot) return;
            var visible = !IsPeek && (noisy || owner.Players.IsPaused(Tab.Id));
            var before = visible ? CurrentPlayerTrack : default;
            if (snapshot.Playing && media.Snapshot?.Playing != true) media.Started = ++mediaOrder;
            media.Snapshot = snapshot;
            if (visible && before != CurrentPlayerTrack)
                owner.RefreshPlayers();

            bool Flag(string key) => data.TryGetProperty(key, out var value) && value.ValueKind == JsonValueKind.True;
            string Text(string key) => data.TryGetProperty(key, out var value) && value.ValueKind == JsonValueKind.String
                ? Address.Clean(value.GetString()!).Trim() : "";
        }
        catch (JsonException) { }
    }

    private MediaDocument? CurrentPlayer() => MediaDocuments()
        .Where(media => media.Snapshot is { } snapshot && (snapshot.Playing || media.Held || noisy && snapshot.Ready))
        .MaxBy(media => (media.Snapshot!.Playing || media.Held, media.Started));

    internal PlayerTrack CurrentPlayerTrack =>
        CurrentPlayer()?.Snapshot is { } snapshot
            ? new(snapshot.Title, snapshot.Artist, snapshot.Previous, snapshot.Next)
            : new("", "", false, false);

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
        foreach (var media in MediaDocuments()) media.Reset();
        owner.RefreshPlayers();
    }

    internal void PutAwayPlayer()
    {
        if (!owner.Players.IsPaused(Tab.Id)) return;
        playerRevision++;
        changingPlayer = false;
        owner.Players.PutAway(Tab.Id);
        foreach (var media in MediaDocuments().Where(media => media.Held))
        {
            media.Held = false;
            _ = RunMediaScript(media.Run, PlayerCommand("discard", media));
        }
        owner.RefreshPlayers();
    }

    internal async Task TogglePlayer()
    {
        if (disposed || changingPlayer || !app.Prefs.ShowsPlayer || Core is not { IsSuspended: false }) return;
        var resume = owner.Players.IsPaused(Tab.Id);
        if (!resume && !noisy) return;
        changingPlayer = true;
        var request = ++playerRevision;
        if (!resume) owner.Players.Pause(Tab.Id);
        try
        {
            var primary = CurrentPlayer();
            var results = await Task.WhenAll(MediaDocuments().Where(media => !resume || media.Held).Select(async media =>
            {
                var revision = media.Revision;
                var result = await RunMediaScript(media.Run, PlayerCommand(resume ? "play" : "pause", media, media == primary));
                return (media, revision, accepted: int.TryParse(result, out var count) && count > 0);
            }));
            if (disposed || request != playerRevision) return;
            foreach (var result in results)
                if (result.revision == result.media.Revision) result.media.Held = !resume && result.accepted;
            if (resume || !MediaDocuments().Any(media => media.Held))
            {
                owner.Players.PutAway(Tab.Id);
                owner.Players.Heard(Tab.Id, noisy);
                if (!results.Any(result => result.accepted))
                    owner.Status("Control this audio from its tab.");
            }
            else if (!noisy && !owner.Players.IsPaused(Tab.Id))
            {
                // Audio notifications can clear the pending pause while frames answer.
                owner.Players.Heard(Tab.Id, true);
                owner.Players.Pause(Tab.Id);
            }
            owner.RefreshPlayers();
        }
        finally
        {
            if (request == playerRevision) changingPlayer = false;
        }
    }

    internal async Task StepPlayer(bool next)
    {
        if (disposed || changingPlayer || !app.Prefs.ShowsPlayer || Core is not { IsSuspended: false } ||
            CurrentPlayer() is not { Snapshot: { } state } media || !(next ? state.Next : state.Previous)) return;
        var action = next ? "nexttrack" : "previoustrack";
        await RunMediaScript(media.Run, PlayerCommand(action, media));
    }

    private string PlayerCommand(string action, MediaDocument document, bool primary = false)
    {
        var id = JsonSerializer.Serialize(document.Snapshot?.DocumentId);
        var fallback = action switch
        {
            "pause" => Player.Script,
            "play" => Player.Again,
            "discard" => "delete window.__officeStilled",
            _ => "0"
        };
        fallback = fallback.Replace("__officeStilled", playerChannel + "Held", StringComparison.Ordinal);
        return $"window.{playerChannel} ? window.{playerChannel}(\"{action}\",{id},{(primary ? "true" : "false")}) : ({fallback})";
    }

    private Task RunOnMediaFrames(string code) => Core is { } core
        ? Task.WhenAll(mediaFrames.Values.Select(media => RunMediaScript(media.Run, code))
            .Prepend(RunMediaScript(core.ExecuteScriptAsync, code)))
        : Task.CompletedTask;

    private static async Task<string?> RunMediaScript(Func<string, Task<string>> script, string code)
    {
        try { return await script(code).WaitAsync(TimeSpan.FromSeconds(3)); }
        catch (Exception error) when (error is COMException or InvalidOperationException or NotImplementedException
            or TimeoutException or OperationCanceledException) { return null; }
    }
}
