// Generated from Sources/DevToolsFull/DeveloperConsoleFormattersView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct ConsoleCustomHeaderView(ConsoleCustomPreview preview, string? targetID, string key, long depth) : View
{
    public ConsoleCustomPreview preview { get; init; } = preview;
    public string? targetID { get; init; } = targetID;
    public string key { get; init; } = key;
    public long depth { get; init; } = depth;
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;

    private bool open
    {
        get
        {
            return store.expanded.contains(key);
        }
    }

    private void toggle()
    {
        if (open)
        {
            store.collapse(key);
        }
        else
        {
            store.expanded.insert(key);
            session.loadConsoleCustomBody(preview, targetID: targetID);
        }
    }
}

private record struct ConsoleCustomBodyView(ConsoleCustomPreview preview, string? targetID, string key, long depth) : View
{
    public ConsoleCustomPreview preview { get; init; } = preview;
    public string? targetID { get; init; } = targetID;
    public string key { get; init; } = key;
    public long depth { get; init; } = depth;
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;
}

private record struct ConsoleJsonMLRunsView(List<ConsoleJsonMLLayout.Run> runs, Dictionary<long, ConsoleRemoteObject> objects, string? targetID, string key, long depth) : View
{
    public List<ConsoleJsonMLLayout.Run> runs { get; init; } = runs;
    public Dictionary<long, ConsoleRemoteObject> objects { get; init; } = objects;
    public string? targetID { get; init; } = targetID;
    public string key { get; init; } = key;
    public long depth { get; init; } = depth;
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;
}

private record struct ConsoleCustomObjectReference(ConsoleRemoteObject @object, ConsoleRemoteObject? config, string? targetID, string key, long depth) : View
{
    public ConsoleRemoteObject @object { get; init; } = @object;
    public ConsoleRemoteObject? config { get; init; } = config;
    public string? targetID { get; init; } = targetID;
    public string key { get; init; } = key;
    public long depth { get; init; } = depth;
    public DeveloperToolsSession session;

    public DeveloperConsoleStore store;

    private ConsoleCustomPreviewState? state
    {
        get
        {
            return store.customHeaders[ConsoleCustomFormatting.key(@object, config: config)];
        }
    }
}
