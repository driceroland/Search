// Generated from Sources/DevToolsFull/DeveloperDebugger.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperDebugger : ObservableObject
{
    public Pause? pause;

    public long selectedFrame = 0;

    private Dictionary<string, Pause> parkedPauses = new Dictionary<string, Pause> {  };

    public Dictionary<string, List<Property>> properties = new Dictionary<string, List<Property>> {  };

    public List<InlineScope> inlineScopes = new List<InlineScope> {  };

    public Dictionary<string, string>? inlineNames;

    public long inlineGeneration = 0;

    public Location? revealed;

    public List<Breakpoint> breakpoints = new List<Breakpoint> {  };

    public bool breakpointsActive = true;

    public bool pauseOnUncaught = false;

    public bool pauseOnCaught = false;

    public List<URLBreakpoint> urlBreakpoints = new List<URLBreakpoint> {  };

    public List<DOMBreakpoint> domBreakpoints = new List<DOMBreakpoint> {  };

    public List<Watch> watches;

    public static readonly string watchesKey = "DeveloperWatchExpressions";

    private long watchGeneration = 0;

    private Task<void, Never>? inlineScopeTask;

    private (string id, string text)? lastScriptSource;

    public CallFrame? frame
    {
        get
        {
            if (!((pause is { } __swiftOptional1) && __swiftOptional1.frames.indices.contains(selectedFrame)))
            {
                return null;
            }
            return __swiftOptional1.frames[selectedFrame];
        }
    }

    public long? executionLine(string @for)
    {
        return executionLocation(@for: @for)?.line;
    }

    public Breakpoint? breakpoint(string url, long line, long? column = null)
    {
        return breakpoints.first((__swiftArg6_0) => (((__swiftArg6_0.url == url) && (__swiftArg6_0.line == line)) && (__swiftArg6_0.column == column)));
    }

    public string threadKey(string? targetID)
    {
        if (!((targetID is { } __swiftOptional7) && workerTargets.contains(__swiftOptional7)))
        {
            return "";
        }
        return __swiftOptional7;
    }

    public string currentThread
    {
        get
        {
            return threadKey(pause?.targetID);
        }
    }

    public HashSet<string> pausedThreads
    {
        get
        {
            return new Set(pausedTargets.map((__swiftArg8_0) => threadKey((__swiftArg8_0.isEmpty ? null : __swiftArg8_0))));
        }
    }

    private List<AsyncStack> mapped(List<AsyncStack> stacks)
    {
        return stacks.map((__swiftArg12_0) => new AsyncStack(id: __swiftArg12_0.id, boundary: __swiftArg12_0.boundary, frames: mapped(__swiftArg12_0.frames), truncated: __swiftArg12_0.truncated));
    }

    public void revealGenerated(CallFrame frame)
    {
        if (!((!frame.url.isEmpty)))
        {
            return;
        }
        reveal(new Location(url: frame.url, line: (frame.line + 1)));
    }

    public bool recurring = false;

    private List<(string key, DateTimeOffset at)> recentPauses = new List<(string key, DateTimeOffset at)> {  };

    private void noteRecurringPause(CallFrame? frame)
    {
        if (!((frame is { } __swiftOptional14)))
        {
            recurring = false;
            return;
        }
        string key = $"{(__swiftOptional14.url)}:{(__swiftOptional14.line)}:{(__swiftOptional14.column)}";
        var now = DateTimeOffset.UtcNow;
        recentPauses = (recentPauses.filter((__swiftArg15_0) => (now.timeIntervalSince(__swiftArg15_0.at) < 10)) + new[] { (key, now) });
        recurring = (recentPauses.filter((__swiftArg16_0) => (__swiftArg16_0.key == key)).count >= 3);
    }

    public void deactivateBreakpointsAndResume()
    {
        setBreakpointsActive(false);
        step("resume");
    }

    public bool showIgnoreListed = false;

    public record struct IgnorePattern(string pattern, bool enabled)
    {
        public string id
        {
            get
            {
                return pattern;
            }
        }
    }

    public static readonly string ignorePatternsKey = "DeveloperIgnoreListPatterns";

    public static readonly string ignoreThirdPartyKey = "DeveloperIgnoreListThirdParty";

    public static readonly string ignoreAnonymousKey = "DeveloperIgnoreListAnonymous";

    public static readonly string defaultIgnorePattern = "/node_modules/|/bower_components/";

    public List<IgnorePattern> ignorePatterns = new List<IgnorePattern> {  };

    public bool ignoreThirdParty = true;

    public bool ignoreAnonymous = false;

    private List<NSRegularExpression> compiledPatterns = new List<NSRegularExpression> {  };

    private record struct MappedScript(string url, DeveloperSourceMap map, long startLine, long startColumn)
    {
        public string url { get; init; } = url;
        public DeveloperSourceMap map { get; init; } = map;
        public long startLine { get; init; } = startLine;
        public long startColumn { get; init; } = startColumn;
    }

    private Dictionary<string, MappedScript> mappedScripts = new Dictionary<string, MappedScript> {  };

    private Dictionary<string, MapBlackbox> mapBlackboxes = new Dictionary<string, MapBlackbox> {  };

    private bool stepping = false;

    public bool isListed(string url)
    {
        return ignoredScripts.contains((__swiftArg21_0) => Self.sameScript(__swiftArg21_0, url));
    }

    public void scriptMapLoaded(string url, DeveloperSourceMap map, long startLine, long startColumn)
    {
        if (!((!url.isEmpty)))
        {
            return;
        }
        mappedScripts[Self.scriptKey(url)] = new MappedScript(url: url, map: map, startLine: startLine, startColumn: startColumn);
        thirdPartySources.formUnion(map.ignoredSourceURLs);
        applyMapIgnoreList(Self.scriptKey(url));
    }

    private bool isIgnoredSource(string url, bool listed)
    {
        return ((((ignoreThirdParty && listed)) || isListed(url)) || matchesIgnorePattern(url));
    }

    private void applyMapIgnoreLists()
    {
        foreach (var key in mappedScripts.keys.sorted())
        {
            applyMapIgnoreList(key);
        }
    }

    public void reveal(Location location)
    {
        revealed = location;
        if (!((session is { } __swiftOptional31) && (!location.url.isEmpty)))
        {
            return;
        }
        __swiftOptional31.revealSource(url: location.url, line: location.line, showPanel: false);
    }

    private void loadObject(string objectID)
    {
        if (!((properties[objectID] == null) && loading.insert(objectID).inserted))
        {
            return;
        }
        run((debugger) => { var items = await debugger.loadProperties(objectID, scope: false); debugger.loading.remove(objectID); debugger.properties[objectID] = items; });
    }

    public void removeWatch(Watch.ID id)
    {
        watches.removeAll((__swiftArg40_0) => (__swiftArg40_0.id == id));
        saveWatches();
    }

    public void setBreakpointsEnabled(bool enabled, string? @in = null)
    {
        foreach (var item in breakpoints)
        {
            setBreakpointEnabled(item.id, enabled);
        }
    }

    public void removeBreakpoints(string? @in = null, Breakpoint.ID? except = null)
    {
        foreach (var item in breakpoints)
        {
            removeBreakpoint(item.id);
        }
    }

    private void changed()
    {
        session?.updateBreakpoints();
        syncWorkerBreakpoints();
    }

    public void setPauseOnExceptions(bool uncaught, bool caught)
    {
        pauseOnUncaught = uncaught;
        pauseOnCaught = caught;
        run((debugger) => await debugger.applyExceptionState());
    }

    public string exceptionState
    {
        get
        {
            return ((pauseOnCaught ? "all" : pauseOnUncaught) ? "uncaught" : "none");
        }
    }

    public static readonly string asyncStackTracesDisabledKey = "search.devtools.disableAsyncStackTraces";

    public void asyncStackTracesSettingChanged()
    {
        run((debugger) => await debugger.enableAsyncStackTraces());
    }

    private Task<void, Never>? queue;

    public static bool sameScript(string left, string right)
    {
        Substring @base(string url)
        {
            return (url.split(whereSeparator: (__swiftArg58_0) => ((__swiftArg58_0 == "?") || (__swiftArg58_0 == "#"))).first ?? "");
        }
        return ((!left.isEmpty) && (@base(left) == @base(right)));
    }

    public struct DebuggerError : LocalizedError
    {
        public readonly string? errorDescription;

        public DebuggerError(string text)
        {
            errorDescription = text;
        }
    }
}
