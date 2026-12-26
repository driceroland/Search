// Generated from Sources/DevToolsFull/DeveloperTools.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperToolsSession : ObservableObject
{
    private DeveloperInspectorLink? inspector;

    private Task<void, Never>? pump;

    private long idleDrains = 0;

    private Task<void, Never>? operations;

    private Task<void, Never>? selection;

    private Task<void, Never>? panelRefresh;

    private Task<void, Never>? highlight;

    private ShownHighlight shownHighlight = ShownHighlight.unknown;

    private long highlightSends = 0;

    private Any? pickerMonitor;

    private bool swallowPickerMouseUp = false;

    public long? highlightedPick;

    private NSPoint? pendingHover;

    private bool hoverInFlight = false;

    public bool hoverBusy
    {
        get
        {
            return (hoverInFlight || (pendingHover != null));
        }
    }

    private string? litPick;

    private Task<void, Never>? disconnectTask;

    public bool isClosed
    {
        get
        {
            return (disconnectTask != null);
        }
    }

    public long domRevision = 0;

    public string? domTargetID;

    public string? runtimeTargetID;

    private string? pausedTargetID;

    public DeveloperPanel panel = DeveloperPanel.elements;

    public bool ready = false;

    public bool connectionFailed = false;

    public string? message;

    public bool picking = false;

    public Dictionary<long, DOMNode> nodes = new Dictionary<long, DOMNode> {  };

    public long? root;

    public long? selectedNode;

    public List<Detail> styles = new List<Detail> {  };

    public List<StyleRule> matchedStyles = new List<StyleRule> {  };

    public DeveloperInactiveCSS.Context? layoutContext;

    public List<EventListener> listeners = new List<EventListener> {  };

    public bool listenersShown = false;

    public bool listenerAncestors = true;

    public bool listenerFramework = false;

    public Dictionary<long, HashSet<PseudoState>> forcedStates = new Dictionary<long, HashSet<PseudoState>> {  };

    public List<ConsoleLine> console = new List<ConsoleLine> {  };

    public List<Request> requests = new List<Request> {  };

    public List<Resource> resources = new List<Resource> {  };

    public string? source;

    public Resource? sourceResource;

    public SourceReveal? sourceReveal;

    private long revealSerial = 0;

    public bool paused = false;

    public List<string> callStack = new List<string> {  };

    public List<Resource> contentScripts = new List<Resource> {  };

    public List<DeveloperWorker> workers = new List<DeveloperWorker> {  };

    public long domStorageRevision = 0;

    public Dictionary<string, ConsoleLine> awaitingConsoleResults = new Dictionary<string, ConsoleLine> {  };

    public List<Resource> workerScripts = new List<Resource> {  };

    private Task<void, Never>? workerRead;

    private bool workerReadAgain = false;

    public List<ResourceFrame> resourceFrames = new List<ResourceFrame> {  };

    public List<Timing> timeline = new List<Timing> {  };

    public List<DeveloperPerformanceAnnotation> timelineAnnotations = new List<DeveloperPerformanceAnnotation> {  };

    public List<DeveloperPerformanceScript>? timelineScripts;

    private string? timelineDocument;

    private Uri? timelineAddress;

    public bool timelineIsCurrentDocument
    {
        get
        {
            return (((timelineAddress != null) && (timelineAddress == address)) && (timelineDocument == navigationID));
        }
    }

    public bool recordingTimeline = false;

    private bool collectingScriptSamples = false;

    public bool scriptProfilerStarted = false;

    private bool capturingTracks = false;

    private double? trackStart;

    private Dictionary<string, Any>? trackPage;

    private DateTimeOffset? trackPageDate;

    private DeveloperFilmstripRecorder? trackShots;

    public bool recordingTimelineMemory = false;

    public double? heapTotal;

    private bool heapPreview = false;

    public NetworkCondition throttle = NetworkCondition.unrestricted;

    public bool requestInterception = false;

    public bool cacheDisabled = false;

    public string? userAgentOverride;

    private string? agentBeforeOverride;

    public bool recordNetwork = true;

    public bool preserveNetworkLog = false;

    public bool preserveConsoleLog = false;

    private Dictionary<string, long> requestIndex = new Dictionary<string, long> {  };

    private long requestNumber = 0;

    private NSPoint? pendingPick;

    private bool pickWhenReady = false;

    private long commandNumber = 0;

    private string? navigationID;

    private long remainingCapabilityChecks = 0;

    public string host
    {
        get
        {
            return (web?.url?.host() ?? (web?.url?.scheme ?? "Web page"));
        }
    }

    public Uri? address
    {
        get
        {
            return web?.url;
        }
    }

    public bool nativeInspectorVisible
    {
        get
        {
            return (inspector?.visible ?? false);
        }
    }

    private Dictionary<Guid, CheckedContinuation<Any?, Swift.Error>> frontendCalls = new Dictionary<Guid, CheckedContinuation<Any?, Swift.Error>> {  };

    private Task<void, Swift.Error>? reinstalling;

    public async Task<Any?> evaluateInFrontend(string source, Dictionary<string, Any> arguments = new Dictionary<string, Any> {  })
    {
        return await bridge(source, arguments);
    }

    public static readonly long pumpSlice = 110;

    public static long pumpInterval(long afterIdleDrains)
    {
        if (!((afterIdleDrains > 4)))
        {
            return (2 * pumpSlice);
        }
        return Math.Min((9 * pumpSlice), ((((2 + afterIdleDrains) - 4)) * pumpSlice));
    }

    private string? reselectPath;

    public static readonly long mirrorLimit = 100_000;

    public void loadTreeForTesting(Dictionary<long, DOMNode> tree, long root, HashSet<long> expanded)
    {
        nodes = tree;
        this.root = root;
        this.expanded = expanded;
    }

    public void selectForTesting(long? id)
    {
        selectedNode = id;
    }

    private bool rulersShown = false;

    public enum PseudoState
    {
        active,
        hover,
        focus,
        visited,
        focusWithin,
        focusVisible,
        target,
    }

    public static class PseudoStateRawValues
    {
        public static string RawValue(PseudoState value) => value switch
        {
            PseudoState.active => "active",
            PseudoState.hover => "hover",
            PseudoState.focus => "focus",
            PseudoState.visited => "visited",
            PseudoState.focusWithin => "focus-within",
            PseudoState.focusVisible => "focus-visible",
            PseudoState.target => "target",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    public static NSPoint pagePoint(NSPoint windowPoint, WKWebView @in)
    {
        var local = @in.convert(windowPoint, from: null);
        var bounds = @in.bounds;
        var zoom = Math.Max(@in.pageZoom, 0.01);
        return new NSPoint(x: (((local.x - bounds.minX)) / zoom), y: (((@in.isFlipped ? (local.y - bounds.minY) : (bounds.maxY - local.y))) / zoom));
    }

    public void appendConsoleLine(ConsoleLine line)
    {
        console = new Array(((console + new[] { line })).suffix(Self.consoleLimit));
    }

    public async Task<Any?> networkBridge(string source, Dictionary<string, Any> arguments = new Dictionary<string, Any> {  })
    {
        return await bridge(source, arguments);
    }

    public void addImportedRequests(List<Request> imported)
    {
        var network = requests;
        foreach (var request in imported)
        {
            requestNumber += 1;
            request.number = requestNumber;
            requestIndex[request.id] = network.count;
            network.append(request);
        }
        requests = network;
    }

    public void reload()
    {
        web?.reload();
    }

    private static readonly HashSet<string> resourceEvents = new[] { "Page.domContentEventFired", "Page.loadEventFired", "Network.loadingFinished", "Debugger.scriptParsed" };

    private Task<void, Never>? resourceRead;

    public void openSnippet(string name, string text)
    {
        sourceResource = new Resource(frame: "snippet", url: ("snippet:///" + name), type: "Snippet");
        source = text;
        updateBreakpoints();
    }

    public record struct SourceReveal(string url, long line, long? column, long serial)
    {
        public string url { get; init; } = url;
        public long line { get; init; } = line;
        public long? column { get; init; } = column;
        public long serial { get; init; } = serial;
    }

    public void revealedSource(long serial)
    {
        if ((sourceReveal?.serial == serial))
        {
            sourceReveal = null;
        }
    }

    public void closeSource()
    {
        sourceResource = null;
        source = null;
        updateBreakpoints();
    }

    public void removeTimelineAnnotation(Guid id)
    {
        timelineAnnotations.removeAll((__swiftArg29_0) => (__swiftArg29_0.id == id));
    }

    public void clearLineProfile()
    {
        lineProfile = new DeveloperLineProfile();
    }

    public long screenshotsRecorded = 0;

    public static readonly string notAvailable = "Not available on this macOS";
}

partial class DeveloperToolsSession
{
    public List<WKUserScript> pageScripts()
    {
        return new[] { DeveloperLiveMetricsModel.existing(@for: this)?.userScript }.compactMap((__swiftArg30_0) => __swiftArg30_0);
    }
}
