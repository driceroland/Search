// Generated from Sources/DevToolsFull/DeveloperSourcesSearch.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class SourceSearch
{
    public record struct Match(long line, long column, string text, List<NSRange> ranges)
    {
        public long line { get; init; } = line;
        public long column { get; init; } = column;
        public string text { get; init; } = text;
        public List<NSRange> ranges { get; init; } = ranges;
    }

    public record struct BadPattern(string? errorDescription) : LocalizedError
    {
        public string? errorDescription { get; init; } = errorDescription;
    }

    public static readonly long window = 250;
}

internal sealed class DeveloperSourcesSearchModel : ObservableObject
{
    private static Dictionary<ObjectIdentifier, DeveloperSourcesSearchModel> models = new Dictionary<ObjectIdentifier, DeveloperSourcesSearchModel> {  };

    public record struct FileResult(SourceResource resource, List<SourceSearch.Match> matches)
    {
        public SourceResource resource { get; init; } = resource;
        public List<SourceSearch.Match> matches { get; init; } = matches;
        public string id
        {
            get
            {
                return resource.id;
            }
        }
    }

    public string query = "";

    public bool matchCase = false;

    public bool regex = false;

    public List<FileResult> results = new List<FileResult> {  };

    public bool searching = false;

    public string? status;

    private Task<void, Never>? task;

    private Dictionary<string, string> contents = new Dictionary<string, string> {  };

    private List<string> listed = new List<string> {  };

    public DeveloperSourcesSearchModel(DeveloperToolsSession session)
    {
        this.session = session;
    }
}

internal struct DeveloperSourcesSearchView : View
{
    public DeveloperToolsSession session;

    private DeveloperSourcesSearchModel model;

    private DeveloperSourceTabs tabs;

    private readonly Action? onClose;

    private bool fieldFocused;

    public DeveloperSourcesSearchView(DeveloperToolsSession session, Action? onClose = null)
    {
        this.session = session;
        model = DeveloperSourcesSearchModel.of(session);
        tabs = DeveloperSourceTabs.of(session);
        this.onClose = onClose;
    }
}
