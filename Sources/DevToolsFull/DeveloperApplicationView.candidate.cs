// Generated from Sources/DevToolsFull/DeveloperApplicationView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperApplicationView : View
{
    public DeveloperApplicationView() { }

    public DeveloperToolsSession session;

    private string filter = "";

    private Uri? page;

    private bool loading = true;

    private long refresh = 0;

    private DeveloperApplicationSnapshot? snapshot;

    private LoadKey? displayed;

    private long? selectedRow;

    private string? problem;

    private EditRequest? editingValue;

    private ItemEdit? editingItem;

    private bool working = false;

    private string? actionProblem;

    private Dictionary<string, DeveloperTableState> tables = new Dictionary<string, DeveloperTableState> {  };

    private string startKeyDraft = "";

    private bool onlyIssues = false;

    private record struct ItemEdit(bool cookie, DeveloperApplicationItem? previous, string key)
    {
        public bool cookie { get; init; } = cookie;
        public DeveloperApplicationItem? previous { get; init; } = previous;
        public string key { get; init; } = key;
    }

    private record struct LoadKey(Uri? page, bool loading, long refresh, DeveloperApplicationQuery query)
    {
        public Uri? page { get; init; } = page;
        public bool loading { get; init; } = loading;
        public long refresh { get; init; } = refresh;
        public DeveloperApplicationQuery query { get; init; } = query;
    }

    private record struct EditRequest(DeveloperApplicationValue reference)
    {
        public DeveloperApplicationValue reference { get; init; } = reference;
    }

    private LoadKey key
    {
        get
        {
            return new LoadKey(page: page, loading: loading, refresh: refresh, query: query);
        }
    }

    private record struct TreeKey(Uri? page, bool loading, long refresh)
    {
        public Uri? page { get; init; } = page;
        public bool loading { get; init; } = loading;
        public long refresh { get; init; } = refresh;
    }

    private DeveloperApplicationSnapshot? current
    {
        get
        {
            return (showsQuery ? snapshot : null);
        }
    }

    private bool showsQuery
    {
        get
        {
            if (!((displayed is { } __swiftOptional2)))
            {
                return false;
            }
            return ((__swiftOptional2 == key) || (((((__swiftOptional2.query == key.query) && (__swiftOptional2.page == key.page)) && (!__swiftOptional2.loading)) && (!key.loading))));
        }
    }

    private string? shownOrigin
    {
        get
        {
            return (query.origin ?? page.flatMap(DeveloperApplication.origin).map(DeveloperApplication.originText));
        }
    }

    private void choose(DeveloperApplicationSection section)
    {
        if (!((query.section != section)))
        {
            return;
        }
        query = new DeveloperApplicationQuery(section: section);
        filter = "";
    }

    private void choose(DeveloperApplicationQuery target)
    {
        if (!((query != target)))
        {
            return;
        }
        query = target;
        startKeyDraft = "";
        filter = "";
    }

    private void resetDrilldown()
    {
        query = new DeveloperApplicationQuery(section: query.section);
        filter = "";
    }

    private void beginEditing(DeveloperApplicationValue reference)
    {
        if (!((displayed == key) && (!loading) && (editingValue == null)))
        {
            return;
        }
        editingValue = new EditRequest(reference: reference);
    }
}

private record struct DeveloperApplicationValueEditor(DeveloperApplicationValue reference, DeveloperToolsSession session, Action didSave) : View
{
    public DeveloperApplicationValue reference { get; init; } = reference;
    public DeveloperToolsSession session { get; init; } = session;
    public Action didSave { get; init; } = didSave;
    private bool editorFocused;

    private string? original;

    private string draft = "";

    private string? problem;

    private Task<void, Never>? saveTask;
}
