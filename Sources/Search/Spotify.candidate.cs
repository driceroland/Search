// Generated from Sources/Search/Spotify.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct SpotifyTrack
{
    public readonly string title;

    public readonly string artist;

    public readonly string? artworkURL;

    public SpotifyTrack(string title, string artist, string? artworkURL = null)
    {
        this.title = title;
        this.artist = artist;
        this.artworkURL = artworkURL;
    }

    public string label
    {
        get
        {
            return (artist.isEmpty ? title : $"{(title)} · {(artist)}");
        }
    }
}

internal enum SpotifyCommand
{
    previous,
    pause,
    play,
    next,
}

internal static class SpotifyCommandRawValues
{
    public static string RawValue(SpotifyCommand value) => value switch
    {
        SpotifyCommand.previous => "previous track",
        SpotifyCommand.pause => "pause",
        SpotifyCommand.play => "play",
        SpotifyCommand.next => "next track",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum SpotifyPermissionReply
{
    allowed,
    denied,
    notRunning,
    undetermined,
    failed,
}

internal record struct SpotifySource(Func<pid_t?> running, Func<pid_t, bool, SpotifyPermissionReply> permission, Func<SpotifyReply> query, Action<SpotifyCommand> send, Action activate, bool polls = true)
{
}

internal sealed class SpotifyPlayer : ObservableObject
{
    public enum State
    {
        notRunning,
        stopped,
        playing,
        paused,
    }

    public enum Permission
    {
        unknown,
        allowed,
        denied,
    }

    public State state = State.notRunning;

    public SpotifyTrack? track;

    public Permission permission = Permission.unknown;

    public bool pausedByUs = false;

    private SpotifyTrack? hiddenTrack;

    private readonly SpotifySource source;

    private Task<void, Never>? task;

    private Task<void, Never>? nudge;

    private bool enabled = false;

    private long look = 0;

    public SpotifyPlayer(SpotifySource source)
    {
        this.source = source;
    }

    public string label
    {
        get
        {
            return (track?.label ?? "Spotify");
        }
    }

    public static bool hasRoom(Preferences @in)
    {
        return ((((@in.showsSpotifyPlayer && @in.showsPlayer) && @in.sidebar) && (!@in.iconColumn)) && (!@in.iconsOpened));
    }

    public bool shows(Preferences @in)
    {
        return (Self.hasRoom(@in: @in) && showsRow);
    }

    public void setEnabled(bool on)
    {
        if (!((on != enabled)))
        {
            return;
        }
        enabled = on;
        if (on)
        {
            if (source.polls)
            {
                start();
            }
        }
        else
        {
            task?.cancel();
            task = null;
            nudge?.cancel();
            nudge = null;
            reset();
        }
    }

    private void setPermission(Permission value)
    {
        if ((permission != value))
        {
            permission = value;
        }
    }

    public void activate()
    {
        source.activate();
    }
}

internal struct SpotifyRow : View
{
    public SpotifyRow() { }

    public Preferences prefs;

    public SpotifyPlayer player;

    private bool hovering = false;

    private bool hoveringTitle = false;

    private bool hoveringArtist = false;

    private bool hoveringLabel = false;

    private double coverSide
    {
        get
        {
            return (prefs.roomyTabs ? 42 : 36);
        }
    }

    private Color titleColour
    {
        get
        {
            return (hovering ? Palette.ink.opacity(0.7) : Palette.muted);
        }
    }

    private Color artistColour
    {
        get
        {
            return (hovering ? Palette.ink.opacity(0.55) : Palette.muted.opacity(0.8));
        }
    }

    private View compactLine
    {
        get
        {
            return new HStack(spacing: 0, () => { new Mark(icon: Self.icon, letter: "S", size: (prefs.roomyTabs ? 17 : 15)); new Spacer(minLength: 4); transport; });
        }
    }

    private View transport
    {
        get
        {
            return new HStack(spacing: 1, () => { new SpotifyControlButton(symbol: "backward.fill", help: "Previous", () => player.previousFromRow()); new SpotifyControlButton(symbol: (player.pausedFromHere ? "play.fill" : "pause.fill"), help: (player.pausedFromHere ? "Play" : "Pause"), () => { if (player.pausedFromHere) {     player.playFromRow(); } else {     player.pauseFromRow(); } }); new SpotifyControlButton(symbol: "forward.fill", help: "Next", () => player.nextFromRow()); });
        }
    }
}

private record struct SpotifyControlButton(string symbol, string help, Action act) : View
{
    public string symbol { get; init; } = symbol;
    public string help { get; init; } = help;
    public Action act { get; init; } = act;
    private bool hovering = false;
}

private record struct SpotifyCloseBadge(Action action) : View
{
    public Action action { get; init; } = action;
    private bool hovering = false;
}

internal record struct SpotifyArtworkView(string? urlString, double side) : View
{
    public string? urlString { get; init; } = urlString;
    public double side { get; init; } = side;
    private NSImage? image;
}

internal sealed class SpotifyArtwork
{
    private Dictionary<string, Task<NSImage?, Never>> tasks = new Dictionary<string, Task<NSImage?, Never>> {  };
}

internal record struct MarqueeText(string text, double size, Font.Weight weight, Color colour, bool hovering) : View
{
    public string text { get; init; } = text;
    public double size { get; init; } = size;
    public Color colour { get; init; } = colour;
    public bool hovering { get; init; } = hovering;
    private double textWidth = 0;

    private double boxWidth = 0;

    private double offset = 0;

    private bool showsSliding = false;

    private Task<void, Never>? backTask;

    private double overflow
    {
        get
        {
            return Math.Max(0, (textWidth - boxWidth));
        }
    }

    private bool slides
    {
        get
        {
            return ((hovering && (overflow > 0.5)) && (!Motion.reduced));
        }
    }
}
