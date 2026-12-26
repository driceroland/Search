// Generated from Sources/DevToolsFull/DeveloperSourceMaps.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperSourceMap
{
    public record struct Mapping(long generatedLine, long generatedColumn, long? source = null, long originalLine = 0, long originalColumn = 0, long? name = null);

    public record struct Original(string url, long line, long column, string? name)
    {
        public string url { get; init; } = url;
        public long line { get; init; } = line;
        public long column { get; init; } = column;
        public string? name { get; init; } = name;
    }

    public record struct Generated(long line, long column)
    {
        public long line { get; init; } = line;
        public long column { get; init; } = column;
    }

    public List<string> sources = new List<string> {  };

    public List<string?> sourcesContent = new List<string?> {  };

    public List<string> names = new List<string> {  };

    public List<Mapping> mappings = new List<Mapping> {  };

    private List<long> reverse = new List<long> {  };

    public string? content(string of)
    {
        return sources.firstIndex(of: of).flatMap((__swiftArg7_0) => sourcesContent[__swiftArg7_0]);
    }

    public List<string> ignoredSourceURLs
    {
        get
        {
            return ignoredSources.sorted().map((__swiftArg8_0) => sources[__swiftArg8_0]);
        }
    }
}

internal static class DeveloperSourceMapURL
{
    public static string source(string source, string? root, string? @base)
    {
        var path = source;
        if ((root is { } __swiftOptional11) && (!__swiftOptional11.isEmpty) && (!hasScheme)(source))
        {
            if ((__swiftOptional11.hasSuffix("/") && path.hasPrefix("/")))
            {
                path.removeFirst();
            }
            path = ((__swiftOptional11 + (((__swiftOptional11.hasSuffix("/") || path.hasPrefix("/")) ? "" : "/"))) + path);
        }
        return resolve(path, against: @base);
    }
}

internal sealed class DeveloperSourceMaps
{
    public record struct Attached(string url, bool css, long startLine, long startColumn, DeveloperSourceMap map, string? exportText, string? mapURL)
    {
        public string url { get; init; } = url;
        public bool css { get; init; } = css;
        public long startLine { get; init; } = startLine;
        public long startColumn { get; init; } = startColumn;
        public DeveloperSourceMap map { get; init; } = map;
        public string? exportText { get; init; } = exportText;
        public string? mapURL { get; init; } = mapURL;
    }

    private record struct Script(string id, string url, string? targetID, string mapURL, long startLine, long startColumn)
    {
        public string id { get; init; } = id;
        public string url { get; init; } = url;
        public string? targetID { get; init; } = targetID;
        public string mapURL { get; init; } = mapURL;
        public long startLine { get; init; } = startLine;
        public long startColumn { get; init; } = startColumn;
    }

    public Dictionary<string, Attached> attached = new Dictionary<string, Attached> {  };

    private Dictionary<string, Script> scripts = new Dictionary<string, Script> {  };

    private Dictionary<string, string> fetched = new Dictionary<string, string> {  };

    private long retainedExportBytes = 0;

    private long generation = 0;

    private List<Task<void, Never>> reads = new List<Task<void, Never>> {  };

    public DeveloperSourceMaps(DeveloperToolsSession session)
    {
        this.session = session;
    }

    private bool enabled(Attached entry)
    {
        return (entry.css ? Self.cssEnabled : Self.javaScriptEnabled);
    }

    public void settingsChanged()
    {
        if (Self.javaScriptEnabled)
        {
            foreach (var script in scripts.values)
            {
                load(script);
            }
        }
        changed();
    }

    private void changed()
    {
        session?.objectWillChange.send();
    }

    private List<Attached> entries(string forOriginal)
    {
        return attached.values.filter((__swiftArg22_0) => (enabled(__swiftArg22_0) && __swiftArg22_0.map.sources.contains(forOriginal))).sorted((__swiftArg23_0, __swiftArg23_1) => (__swiftArg23_0.url < __swiftArg23_1.url));
    }

    public bool isAuthored(string url)
    {
        return (!entries)(forOriginal: url).isEmpty;
    }

    public bool isAuthoredScript(string url)
    {
        return entries(forOriginal: url).contains((__swiftArg24_0) => (!__swiftArg24_0.css));
    }

    public string? compiledFile(string @for)
    {
        return entries(forOriginal: @for).first?.url;
    }

    public long authoredCount(string @for)
    {
        return (entry(forGenerated: @for)?.map.sources.count ?? 0);
    }

    private record struct Missing(string note) : Error
    {
        public string note { get; init; } = note;
    }
}
