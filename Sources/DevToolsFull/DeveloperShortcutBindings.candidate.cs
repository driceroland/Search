// Generated from Sources/DevToolsFull/DeveloperShortcutBindings.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperShortcut
{
    public string key;

    public ulong modifiers;

    public DeveloperShortcut(ushort keyCode, string key, NSEvent.ModifierFlags flags)
    {
        this.init((Self.namedKeys[keyCode] ?? key.lowercased()), flags);
    }

    public NSEvent.ModifierFlags flags
    {
        get
        {
            return new NSEvent.ModifierFlags(rawValue: modifiers).intersection(Self.relevant);
        }
    }

    public static readonly Dictionary<ushort, string> namedKeys = new Dictionary<ushort, string> { [53] = "Esc", [122] = "F1", [120] = "F2", [99] = "F3", [118] = "F4", [96] = "F5", [97] = "F6", [98] = "F7", [100] = "F8", [101] = "F9", [109] = "F10", [103] = "F11", [111] = "F12", [116] = "PageUp", [121] = "PageDown", [115] = "Home", [119] = "End", [126] = "Up", [125] = "Down", [123] = "Left", [124] = "Right", [36] = "Return", [76] = "Enter", [48] = "Tab", [51] = "Delete", [117] = "ForwardDelete", [49] = "Space" };

    private static readonly Dictionary<string, ushort> characterKeyCodes = new Dictionary<string, ushort> { ["`"] = 50, ["["] = 33, ["]"] = 30, ["{"] = 33, ["}"] = 30, ["/"] = 44, ["?"] = 44 };

    public bool isFunctionKey
    {
        get
        {
            return (((key.count >= 2) && key.hasPrefix("F")) && (checked((long)(key.dropFirst())) != null));
        }
    }

    private static readonly Dictionary<string, string> keySymbols = new Dictionary<string, string> { ["Up"] = "↑", ["Down"] = "↓", ["Left"] = "←", ["Right"] = "→", ["Return"] = "↩", ["Enter"] = "⌤", ["Tab"] = "⇥", ["Delete"] = "⌫", ["ForwardDelete"] = "⌦", ["PageUp"] = "Page Up", ["PageDown"] = "Page Down", ["-"] = "−" };
}

internal enum DeveloperShortcutAction
{
    commandMenu,
    openFile,
    goToSymbol,
    settings,
    toggleDrawer,
    previousPanel,
    nextPanel,
    toggleDockSide,
    toggleDeviceToolbar,
    searchAllFiles,
    zoomIn,
    zoomOut,
    resetZoom,
    focusConsole,
    pauseResume,
    stepOver,
    stepInto,
    stepOut,
    step,
    nextCallFrame,
    previousCallFrame,
    toggleBreakpoints,
    goToLine,
    saveAll,
    nextTab,
    previousTab,
    toggleNavigator,
    toggleDebuggerSidebar,
    expandSearchResults,
    collapseSearchResults,
    clearConsole,
    searchConsole,
    recordNetwork,
    searchNetwork,
    recordPerformance,
    recordReload,
    saveProfile,
    loadProfile,
    searchPerformance,
}

internal static class DeveloperShortcutActionRawValues
{
    public static string RawValue(DeveloperShortcutAction value) => value switch
    {
        DeveloperShortcutAction.commandMenu => "commandMenu",
        DeveloperShortcutAction.openFile => "openFile",
        DeveloperShortcutAction.goToSymbol => "goToSymbol",
        DeveloperShortcutAction.settings => "settings",
        DeveloperShortcutAction.toggleDrawer => "toggleDrawer",
        DeveloperShortcutAction.previousPanel => "previousPanel",
        DeveloperShortcutAction.nextPanel => "nextPanel",
        DeveloperShortcutAction.toggleDockSide => "toggleDockSide",
        DeveloperShortcutAction.toggleDeviceToolbar => "toggleDeviceToolbar",
        DeveloperShortcutAction.searchAllFiles => "searchAllFiles",
        DeveloperShortcutAction.zoomIn => "zoomIn",
        DeveloperShortcutAction.zoomOut => "zoomOut",
        DeveloperShortcutAction.resetZoom => "resetZoom",
        DeveloperShortcutAction.focusConsole => "focusConsole",
        DeveloperShortcutAction.pauseResume => "pauseResume",
        DeveloperShortcutAction.stepOver => "stepOver",
        DeveloperShortcutAction.stepInto => "stepInto",
        DeveloperShortcutAction.stepOut => "stepOut",
        DeveloperShortcutAction.step => "step",
        DeveloperShortcutAction.nextCallFrame => "nextCallFrame",
        DeveloperShortcutAction.previousCallFrame => "previousCallFrame",
        DeveloperShortcutAction.toggleBreakpoints => "toggleBreakpoints",
        DeveloperShortcutAction.goToLine => "goToLine",
        DeveloperShortcutAction.saveAll => "saveAll",
        DeveloperShortcutAction.nextTab => "nextTab",
        DeveloperShortcutAction.previousTab => "previousTab",
        DeveloperShortcutAction.toggleNavigator => "toggleNavigator",
        DeveloperShortcutAction.toggleDebuggerSidebar => "toggleDebuggerSidebar",
        DeveloperShortcutAction.expandSearchResults => "expandSearchResults",
        DeveloperShortcutAction.collapseSearchResults => "collapseSearchResults",
        DeveloperShortcutAction.clearConsole => "clearConsole",
        DeveloperShortcutAction.searchConsole => "searchConsole",
        DeveloperShortcutAction.recordNetwork => "recordNetwork",
        DeveloperShortcutAction.searchNetwork => "searchNetwork",
        DeveloperShortcutAction.recordPerformance => "recordPerformance",
        DeveloperShortcutAction.recordReload => "recordReload",
        DeveloperShortcutAction.saveProfile => "saveProfile",
        DeveloperShortcutAction.loadProfile => "loadProfile",
        DeveloperShortcutAction.searchPerformance => "searchPerformance",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal enum DeveloperShortcutPreset
{
    devTools,
    visualStudioCode,
}

internal static class DeveloperShortcutPresetRawValues
{
    public static string RawValue(DeveloperShortcutPreset value) => value switch
    {
        DeveloperShortcutPreset.devTools => "devTools",
        DeveloperShortcutPreset.visualStudioCode => "visualStudioCode",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct DeveloperShortcutBindings(Dictionary<string, List<DeveloperShortcut>> overrides)
{
    public List<DeveloperShortcut> shortcuts(DeveloperShortcutAction @for)
    {
        return (overrides[@for.rawValue] ?? preset.shortcuts(@for: @for));
    }

    public bool isOverridden(DeveloperShortcutAction action)
    {
        return (overrides[action.rawValue] != null);
    }

    public bool isCustomised(DeveloperShortcutAction action)
    {
        return (shortcuts(@for: action) != action.defaults);
    }

    public void set(List<DeveloperShortcut> shortcuts, DeveloperShortcutAction @for)
    {
        overrides[@for.rawValue] = ((shortcuts == preset.shortcuts(@for: @for)) ? null : shortcuts);
    }

    public void reset(DeveloperShortcutAction action)
    {
        overrides[action.rawValue] = null;
    }

    public DeveloperShortcutAction? customAction(DeveloperShortcut @for, DeveloperPanel? panel)
    {
        var found = DeveloperShortcutAction.allCases.filter((__swiftArg2_0) => ((__swiftArg2_0.applies(@in: panel) && isCustomised(__swiftArg2_0)) && shortcuts(@for: __swiftArg2_0).contains(@for)));
        return (found.first((__swiftArg3_0) => (__swiftArg3_0.panel != null)) ?? found.first);
    }

    public List<DeveloperShortcutAction> conflicts(DeveloperShortcut shortcut, DeveloperShortcutAction @for)
    {
        return DeveloperShortcutAction.allCases.filter((__swiftArg4_0) => (((__swiftArg4_0 != @for) && __swiftArg4_0.overlaps(@for)) && shortcuts(@for: __swiftArg4_0).contains(shortcut)));
    }

    public List<DeveloperShortcutAction> conflicts(DeveloperShortcutAction @for)
    {
        List<DeveloperShortcutAction> found = new List<DeveloperShortcutAction> {  };
        foreach (var shortcut in shortcuts(@for: @for))
        {
            foreach (var other in conflicts(shortcut, @for: @for))
            {
                found.append(other);
            }
        }
        return found;
    }
}

internal sealed class DeveloperShortcutStore : ObservableObject
{
    public static readonly string key = "DeveloperToolsShortcutBindings";

    private readonly UserDefaults defaults;

    public DeveloperShortcutBindings bindings;

    public void set(List<DeveloperShortcut> shortcuts, DeveloperShortcutAction @for)
    {
        bindings.set(shortcuts, @for: @for);
        persist();
    }

    public void reset(DeveloperShortcutAction action)
    {
        bindings.reset(action);
        persist();
    }

    public void apply(DeveloperShortcutPreset preset)
    {
        bindings.apply(preset);
        persist();
    }
}

internal sealed class DeveloperShortcutRecorder : ObservableObject
{
    public DeveloperShortcutAction? action;

    public static bool recording = false;

    private Any? monitor;

    private bool @record(ushort keyCode, string key, NSEvent.ModifierFlags flags, DeveloperShortcutStore store)
    {
        if (!((action is { } __swiftOptional6)))
        {
            return false;
        }
        if ((keyCode == 53) && flags.isEmpty)
        {
            stop();
            return true;
        }
        var shortcut = new DeveloperShortcut(keyCode: keyCode, key: key, flags: flags);
        if (!(shortcut.canBeRecorded))
        {
            NSSound.beep();
            return true;
        }
        store.set(new[] { shortcut }, @for: __swiftOptional6);
        stop();
        return true;
    }

    public void stop()
    {
        if ((monitor is { } __swiftOptional7))
        {
            NSEvent.removeMonitor(__swiftOptional7);
        }
        monitor = null;
        if ((action != null))
        {
            action = null;
        }
    }
}
