// Generated from Sources/DevToolsFull/DeveloperSettingsView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal enum DeveloperSettingsSection
{
    preferences,
    workspace,
    ignoreList,
    throttling,
    shortcuts,
}

internal static class DeveloperSettingsSectionRawValues
{
    public static string RawValue(DeveloperSettingsSection value) => value switch
    {
        DeveloperSettingsSection.preferences => "Preferences",
        DeveloperSettingsSection.workspace => "Workspace",
        DeveloperSettingsSection.ignoreList => "Ignore list",
        DeveloperSettingsSection.throttling => "Throttling",
        DeveloperSettingsSection.shortcuts => "Shortcuts",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal static class DeveloperToolsShortcuts
{
    public struct ShortcutGroup
    {
        public readonly string group;

        public readonly List<Item> items;

        public ShortcutGroup(string group, List<Item> items)
        {
            this.group = group;
            this.items = items;
        }
    }

    public record struct Item(string title, string keys, DeveloperShortcutAction? action)
    {
        public string title { get; init; } = title;
        public string keys { get; init; } = keys;
        public DeveloperShortcutAction? action { get; init; } = action;
        public static Item @fixed(string title, string keys)
        {
            return new Item(title: title, keys: keys, action: null);
        }
    }
}

internal struct DeveloperSettingsView : View
{
    public DeveloperSettingsView() { }

    public DeveloperToolsSession session;

    public DeveloperTools tools;

    public DeveloperToolsShell shell;

    private bool narrow = false;
}

private struct DeveloperShortcutsSettings : View
{
    public DeveloperShortcutsSettings() { }

}

private record struct DeveloperShortcutKeyCap(string text, bool editable = false, bool recording = false, bool changed = false, bool empty = false) : View
{
    public string text { get; init; } = text;
    private bool hovering = false;
}

private struct DeveloperPreferencesSettings : View
{
    public DeveloperPreferencesSettings() { }

    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;

    public DeveloperDebugger debugger;

    public DeveloperTools tools;

    public DeveloperToolsShell shell;

    private bool javaScriptSourceMaps = true;

    private bool cssSourceMaps = true;

    private bool userAgentShadowDOM = false;

    private bool wordWrap = false;

    private bool comments = true;

    private bool rulers = true;

    private bool detailedTooltip = true;

    private bool codeFolding = false;

    private bool searchContentScripts = false;

    private bool autoReveal = true;

    private bool inlineValues = true;

    private bool tabMovesFocus = false;

    private bool detectIndentation = true;

    private bool scrollPastEnd = true;

    private bool asyncStacksDisabled = false;

    private bool colorCodeTypes = true;
}

private struct DeveloperWorkspaceSettings : View
{
    public DeveloperWorkspaceSettings() { }

    public DeveloperToolsSession session;

    private string pattern = "";

    private bool automaticFolders = true;

    private string? page
    {
        get
        {
            return session.address?.absoluteString;
        }
    }

    private void commitPattern()
    {
        workspace.setExcludePattern(pattern);
    }
}

private struct DeveloperThrottlingSettings : View
{
    public DeveloperThrottlingSettings() { }

    public DeveloperNetworkTools tools;

    private string name = "";

    private string download = "";

    private string upload = "";

    private string latency = "0";

    private string detail(DeveloperNetworkTools.ThrottlingProfile profile)
    {
        string rate(double value)
        {
            return ((value > 0) ? $"{(checked((long)(value)))} kbit/s" : "no limit");
        }
        return $"↓ {(rate(profile.download))}  ↑ {(rate(profile.upload))}  {(checked((long)(profile.latency)))} ms";
    }
}

private struct DeveloperIgnoreListSettings : View
{
    public DeveloperIgnoreListSettings() { }

    public DeveloperDebugger debugger;

    private string draft = "";

    private string patternDraft = "";

    private bool patternInvalid = false;
}

private record struct DeveloperIgnorePatternRow(DeveloperDebugger.IgnorePattern item) : View
{
    public DeveloperDebugger.IgnorePattern item { get; init; } = item;
    public DeveloperDebugger debugger;

    private string text = "";

    private bool invalid = false;

    private void commit()
    {
        if ((!debugger.replaceIgnorePattern)(item.pattern, with: text))
        {
            invalid = true;
        }
    }
}
