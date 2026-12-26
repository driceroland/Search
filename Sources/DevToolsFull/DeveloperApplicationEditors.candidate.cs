// Generated from Sources/DevToolsFull/DeveloperApplicationEditors.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperStorageItemEditor(DeveloperApplicationItem? previous, string key, bool persistent, DeveloperToolsSession session, Uri? page, string? origin, Action didSave) : View
{
    public DeveloperApplicationItem? previous { get; init; } = previous;
    public string key { get; init; } = key;
    public bool persistent { get; init; } = persistent;
    public DeveloperToolsSession session { get; init; } = session;
    public Uri? page { get; init; } = page;
    public Action didSave { get; init; } = didSave;
    private string draftKey = "";

    private string draftValue = "";

    private string? original;

    private bool loaded = false;

    private string? problem;

    private bool saving = false;
}

internal record struct DeveloperCookieEditor(DeveloperApplicationItem? previous, DeveloperToolsSession session, Uri? page, string? origin, Action didSave) : View
{
    public DeveloperApplicationItem? previous { get; init; } = previous;
    public DeveloperToolsSession session { get; init; } = session;
    public Uri? page { get; init; } = page;
    public Action didSave { get; init; } = didSave;
    private bool sessionOnly = true;

    private bool loaded = false;

    private string? problem;

    private bool saving = false;
}

internal record struct DeveloperStorageOverviewView(DeveloperToolsSession session, Uri page, long refresh, Action didClear) : View
{
    public DeveloperToolsSession session { get; init; } = session;
    public Uri page { get; init; } = page;
    public long refresh { get; init; } = refresh;
    public Action didClear { get; init; } = didClear;
    private DeveloperStorageOverview? overview;

    private string? problem;

    private bool clearing = false;

    private string? cleared;
}
