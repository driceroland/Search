// Generated from Sources/Search/Fetching.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class FetchEntry : ObservableObject, Identifiable
{
    public enum State
    {
        downloading,
        pausing,
        paused,
        resuming,
        failed,
    }

    public enum StopAction
    {
        pause,
        cancel,
    }

    public State state = State.downloading;

    public string name;

    public double? fraction;

    public long completedBytes = 0;

    public long totalBytes = 0;

    public string? errorDescription;

    public bool stalled = false;

    public TimeInterval stallAfter = 10;

    private Task<void, Never>? stallWatch;

    private (long bytes, TimeInterval time)? speedSample;

    private double? bytesPerSecond;

    private void resetSpeed()
    {
        speedSample = null;
        bytesPerSecond = null;
    }

    private record struct PartialFileVersion(ulong volume, ulong inode, ulong size, DateTimeOffset modified)
    {
        public ulong volume { get; init; } = volume;
        public ulong inode { get; init; } = inode;
        public ulong size { get; init; } = size;
        public DateTimeOffset modified { get; init; } = modified;
    }

    public static bool replayable(URLRequest request)
    {
        return ((new[] { "GET", "HEAD" }.contains(((request.httpMethod ?? "GET")).uppercased()) && (request.httpBody == null)) && (request.httpBodyStream == null));
    }

    public Data? resumeData;

    public URLRequest? request;

    public bool addressForgotten = false;

    public Guid? profile;

    public string? address
    {
        get
        {
            return (addressForgotten ? null : Keep.address(of: request?.url));
        }
    }

    public WKWebsiteDataStore? store;

    public Uri? destination;

    public string retryName;

    public bool inDefaultFolder = false;

    public bool askedAfterRefusal = false;

    public WKDownload? download;

    public StopAction? pendingStop;

    public bool spotlit = false;

    private bool? destinationWasAbsent;

    private PartialFileVersion? partialFileVersion;

    public FetchEntry(string name, URLRequest? request, WKWebView? webView)
    {
        this.name = name;
        this.retryName = name;
        this.request = request;
        this.webView = webView;
        this.store = webView?.configuration.websiteDataStore;
    }

    public void reached(Uri @file)
    {
        if ((destination != @file))
        {
            destinationWasAbsent = (!FileManager.@default.fileExists)(atPath: @file.path);
            partialFileVersion = null;
        }
        else
        {
            if ((destinationWasAbsent == null))
            {
                destinationWasAbsent = (!FileManager.@default.fileExists)(atPath: @file.path);
            }
        }
        destination = @file;
        name = @file.lastPathComponent;
    }

    public void resetProgress()
    {
        resetSpeed();
        fraction = 0;
        completedBytes = 0;
        totalBytes = 0;
    }

    public void clear()
    {
        resumeData = null;
        request = null;
        webView = null;
        store = null;
        destination = null;
        destinationWasAbsent = null;
        partialFileVersion = null;
        download = null;
        pendingStop = null;
        operationID = Guid.NewGuid();
        errorDescription = null;
        stallWatch?.cancel();
        resetSpeed();
        stalled = false;
        fraction = null;
        completedBytes = 0;
        totalBytes = 0;
    }
}

internal sealed class FetchGauge : ObservableObject
{
    public bool showing = false;

    public double? fraction;

    public bool done = false;

    public long started = 0;

    public bool listed = false;

    private DispatchWorkItem? leaving;
}

internal sealed class Fetches : ObservableObject
{
    public List<FetchEntry> entries = new List<FetchEntry> {  };

    private Dictionary<Guid, FetchGauge> gauges = new Dictionary<Guid, FetchGauge> {  };

    public void forgetGauge(Guid of)
    {
        gauges.removeValue(forKey: of)?.leaving?.cancel();
    }

    public static readonly TimeInterval linger = 5;

    public record struct StopOperation(WKDownload download, FetchEntry? entry, Guid operationID)
    {
        public WKDownload download { get; init; } = download;
        public FetchEntry? entry { get; init; } = entry;
        public Guid operationID { get; init; } = operationID;
    }

    public record struct StartOperation(FetchEntry entry, WKWebView webView, bool helper, URLRequest? request, Data? resumeData, Guid operationID)
    {
        public FetchEntry entry { get; init; } = entry;
        public WKWebView webView { get; init; } = webView;
        public bool helper { get; init; } = helper;
        public URLRequest? request { get; init; } = request;
        public Data? resumeData { get; init; } = resumeData;
        public Guid operationID { get; init; } = operationID;
    }

    public record struct Ended(Browser owner, bool announceFailure)
    {
        public Browser owner { get; init; } = owner;
        public bool announceFailure { get; init; } = announceFailure;
    }

    private sealed class Running
    {
        public readonly WKDownload download;

        public readonly FetchEntry? entry;

        public readonly Browser owner;

        public readonly WKWebView? helper;

        public readonly bool listed;

        public Guid profile
        {
            get
            {
                return owner.profileID;
            }
        }

        public NSKeyValueObservation? watch;

        public Progress? shown;

        public FetchEntry.StopAction? stopAction;

        public Running(WKDownload download, FetchEntry? entry, Browser owner, WKWebView? helper, bool listed)
        {
            this.download = download;
            this.entry = entry;
            this.owner = owner;
            this.helper = helper;
            this.listed = listed;
        }
    }

    private Dictionary<ObjectIdentifier, Running> running = new Dictionary<ObjectIdentifier, Running> {  };

    public long activeCount
    {
        get
        {
            return running.count;
        }
    }

    public Uri? destination(WKDownload @for)
    {
        return running[new ObjectIdentifier(@for)]?.entry?.destination;
    }

    public FetchEntry? entry(WKDownload @for)
    {
        return running[new ObjectIdentifier(@for)]?.entry;
    }

    private bool measuring = false;

    private void catchUp()
    {
        if (measuring)
        {
            measure();
        }
    }
}

internal struct FetchDoor : View
{
    public static (double peak, double up, double down) pulse(bool reduced, bool light)
    {
        var seconds = (light ? 0.16 : 0.3);
        return ((reduced ? 1 : 1.35), (seconds * 0.4), (seconds * 0.6));
    }

    public Browser browser;

    public FetchGauge gauge;

    public Preferences prefs;

    public readonly Edge arrowEdge;

    public readonly bool live;

    private bool hovering = false;

    private bool checkGone = false;

    public FetchDoor(Browser browser, FetchGauge gauge, Edge arrowEdge = Edge.bottom, bool live = true)
    {
        this.browser = browser;
        this.gauge = gauge;
        this.prefs = browser.prefs;
        this.arrowEdge = arrowEdge;
        this.live = live;
    }

    public static bool shows(FetchGauge gauge, Preferences prefs, bool hanging = false)
    {
        return (((gauge.showing || gauge.listed) || prefs.alwaysShowsDownloads) || hanging);
    }

    private bool wantsCheck
    {
        get
        {
            return (prefs.animatesDownloads && (!Motion.reduced));
        }
    }

    private bool checking
    {
        get
        {
            return ((gauge.done && wantsCheck) && (!checkGone));
        }
    }
}

internal record struct FetchGlyph(Color rest, Color ink, bool check = false) : View
{
    public FetchGauge gauge;
}
