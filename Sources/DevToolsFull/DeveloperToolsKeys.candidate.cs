// Generated from Sources/DevToolsFull/DeveloperToolsKeys.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperToolsKeyFocus
{
    panel,
    field,
    editor,
    code,
}

internal record struct DeveloperToolsKeyState(bool commandMenuOpen = false, bool paused = false, bool picking = false, DeveloperPanel? panel = null, bool numberKeysSwitchPanels = false, bool detailsOpen = false, bool searchResultsShown = false);

internal static class DeveloperToolsKeyRouting
{
    public static readonly ushort escape = 53;

    public static readonly ushort up = 126;

    public static readonly ushort down = 125;

    public static readonly ushort returnKey = 36;

    public static readonly ushort enter = 76;

    public static readonly ushort f1 = 122;

    public static readonly ushort f8 = 100;

    public static readonly ushort f9 = 101;

    public static readonly ushort f10 = 109;

    public static readonly ushort f11 = 103;

    public static readonly ushort f12 = 111;

    public static readonly ushort pageUp = 116;

    public static readonly ushort pageDown = 121;

    public static readonly ushort grave = 50;

    public static readonly ushort leftBracket = 33;

    public static readonly ushort rightBracket = 30;
}

internal static class DeveloperToolsKeys
{
    public static void uninstall()
    {
        if ((monitor is { } __swiftOptional1))
        {
            NSEvent.removeMonitor(__swiftOptional1);
        }
        monitor = null;
    }
}

internal record struct DeveloperToolsContext(DeveloperToolsSession session, DeveloperTools tools, DeveloperToolsShell shell)
{
    public DeveloperToolsSession session { get; init; } = session;
    public DeveloperTools tools { get; init; } = tools;
    public DeveloperToolsShell shell { get; init; } = shell;
    public bool viewportEnabled
    {
        get
        {
            return (session.web.flatMap((__swiftArg4_0) => FullPlugin.current?.sharedSession(__swiftArg4_0, making: false))?.device.on ?? false);
        }
    }
}

internal static class DeveloperPanelKeys
{
    public record struct Network(Action find, Func<bool> detailsOpen, Action closeDetails);

    public static Network? network;

    public record struct Performance(Action save, Action load, Action find);

    public static Performance? performance;
}

internal sealed class DeveloperToolsHostView : NSView
{
    public DeveloperToolsContext? context;

    private double scale = 1;

    private AnyCancellable? zoom;

    private AnyCancellable? theme;
}
