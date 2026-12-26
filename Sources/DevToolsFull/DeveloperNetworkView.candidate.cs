// Generated from Sources/DevToolsFull/DeveloperNetworkView.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal struct DeveloperNetworkView : View
{
    public DeveloperToolsSession session;

    public Options options;

    public record struct Options(string query, bool invert, bool hideDataURLs, bool hideExtensionURLs, bool blockedOnly, bool thirdPartyOnly, string? selection, DeveloperRequestTab detailTab, DeveloperNetworkListColumn? sort, bool ascending, double? filmstripTime, bool settingsShown, bool searchShown, bool blockingShown, ClosedRange<double>? window)
    {
        private static readonly string columnsKey = "developerTools.network.columns";

        private static readonly string headerColumnsKey = "developerTools.network.headerColumns";

        private static readonly string requestHeaderColumnsKey = "developerTools.network.requestHeaderColumns";

        private static readonly string customHeadersKey = "developerTools.network.customHeaders";

        private static readonly string widthsKey = "developerTools.network.columnWidths";

        private static readonly string listWidthKey = "developerTools.network.listWidth";

        private static readonly string bigRowsKey = "developerTools.network.bigRows";

        private static readonly string overviewKey = "developerTools.network.showOverview";

        private static readonly string groupByFrameKey = "developerTools.network.groupByFrame";

        private static readonly string screenshotsKey = "developerTools.network.captureScreenshots";

        public List<string> headerChoices
        {
            get
            {
                return (DeveloperNetworkListColumn.responseHeaders + customHeaders.filter)((__swiftArg2_0) => (!DeveloperNetworkListColumn.responseHeaders.contains)(__swiftArg2_0));
            }
        }

        public List<string> requestHeaderChoices(List<string> seen)
        {
            var names = DeveloperNetworkListColumn.requestHeaders;
            foreach (var name in (requestHeaderColumns + seen))
            {
                names.append(name);
            }
            return names;
        }
    }
}

private struct DeveloperNetworkPanel : View
{
    public DeveloperNetworkPanel() { }

    public DeveloperToolsSession session;

    public DeveloperNetworkTools tools;

    public DeveloperNetworkView.Options options;

    private bool addingProfile = false;

    private double width = 800;

    private bool listFocused;

    private double listHeight = 400;

    private string? lastSelection;

    private string? hovered;

    private Resize? resizing;

    private HoverCard? card;

    private HoverCard? pendingCard;

    private bool managingHeaders = false;

    private long searchFocus = 0;

    private bool dropping = false;

    private bool colorCodeTypes = true;

    private record struct Resize(string key, double start)
    {
        public string key { get; init; } = key;
        public double start { get; init; } = start;
    }

    private DeveloperToolsSession.Request? chosen(string selection, List<DeveloperToolsSession.Request> @in)
    {
        return ((options.filmstripTime == null) ? cache.selected(selection, @in: @in) : @in.first(where: (__swiftArg5_0) => (__swiftArg5_0.id == selection)));
    }

    public static string site(string url)
    {
        return DeveloperNetworkRowsCache.site(url);
    }

    private List<DeveloperToolsSession.Request> visible(List<DeveloperToolsSession.Request> requests)
    {
        return cache.shown(requests, options: options, extras: tools.extras, extrasRevision: tools.extrasRevision, page: (session.address?.absoluteString ?? ""));
    }

    private string conditionLabel
    {
        get
        {
            return (tools.activeProfileName ?? session.throttle.rawValue);
        }
    }

    private Binding<bool> cacheDisabled
    {
        get
        {
            return new Binding(get: () => session.cacheDisabled, set: session.setCacheDisabled);
        }
    }

    private void openSearch()
    {
        options.searchShown = true;
        searchFocus += 1;
    }

    private void clear()
    {
        session.clearNetwork();
        tools.clear();
        tools.filmstrip.clear();
        options.filmstripTime = null;
        options.selection = null;
    }

    private void importHAR()
    {
        tools.importHAR();
        options.selection = null;
    }

    private View toolbarRule
    {
        get
        {
            return new Rectangle().fill(DeveloperToolsStyle.rule.opacity(0.55)).frame(width: 1, height: 14);
        }
    }

    private string throttleHelp
    {
        get
        {
            return (tools.bandwidthThrottling ? "Presets limit bandwidth through WebKit’s network emulation and add their latency to HTTP and HTTPS requests." : "This version of WebKit can’t limit bandwidth. Presets add only their latency, to intercepted HTTP and HTTPS requests; cached responses and service workers can bypass it.");
        }
    }

    public static string describe(DeveloperNetworkTools.ThrottlingProfile profile)
    {
        string rate(double kbps)
        {
            return (((kbps <= 0) ? "no limit" : (kbps >= 1_000)) ? $"{((kbps / 1_000))} Mbps" : $"{(checked((long)(kbps)))} kbps");
        }
        return $"{(profile.name)}: {(checked((long)(profile.latency)))} ms latency, {(rate(profile.download))} down, {(rate(profile.upload))} up";
    }

    private double rowHeight
    {
        get
        {
            return (options.bigRows ? ((DeveloperToolsStyle.rowHeight * 2) - 2) : DeveloperToolsStyle.rowHeight);
        }
    }

    private double namesWidth(double total)
    {
        var fallback = Math.Min(Math.Max(160, (total * 0.3)), 320);
        return Math.Min(Math.Max(120, (options.listWidth ?? fallback)), Math.Max(120, (total - 200)));
    }

    private void select(string id, DeveloperRequestTab? tab = null)
    {
        options.selection = id;
        lastSelection = id;
        if ((tab is { } __swiftOptional12))
        {
            options.detailTab = __swiftOptional12;
        }
        DispatchQueue.main.async(() => { listFocused = true; });
    }

    private void leave(HoverCard current)
    {
        if ((pendingCard == current))
        {
            pendingCard = null;
        }
        if ((card == current))
        {
            card = null;
        }
    }

    private Binding<bool> showing(HoverCard current)
    {
        return new Binding(get: () => (card == current), set: (shown) => { if (((!shown) && (card == current))) {     card = null;     pendingCard = null; } });
    }

    private string size(DeveloperToolsSession.Request row, DeveloperNetworkTools.Extra? extra)
    {
        if ((extra?.source == "service-worker"))
        {
            return "(ServiceWorker)";
        }
        if ((extra?.source == "memory-cache"))
        {
            return "(memory cache)";
        }
        if (row.cached)
        {
            return "(disk cache)";
        }
        return (row.bytes.map(Self.byteCount) ?? "—");
    }

    public static string duration(double milliseconds)
    {
        return DeveloperFormat.milliseconds(milliseconds);
    }

    public static string seconds(double milliseconds)
    {
        return DeveloperFormat.seconds(milliseconds);
    }

    private View horizontalRule
    {
        get
        {
            return new Rectangle().fill(DeveloperToolsStyle.rule.opacity(0.55)).frame(height: 1);
        }
    }

    private View verticalRule
    {
        get
        {
            return new Rectangle().fill(DeveloperToolsStyle.rule.opacity(0.32)).frame(width: 1);
        }
    }
}

internal sealed class DeveloperShiftKey : ObservableObject
{
    public bool held = false;

    private Any? monitor;

    public void stop()
    {
        if ((monitor is { } __swiftOptional20))
        {
            NSEvent.removeMonitor(__swiftOptional20);
        }
        monitor = null;
        held = false;
    }
}

private record struct DeveloperNetworkRowMenu(DeveloperToolsSession session, DeveloperNetworkTools tools, DeveloperToolsSession.Request request, List<DeveloperToolsSession.Request> rows, bool filtered, List<DeveloperNetworkListColumn> columns, Action manageHeaders) : View
{
    public DeveloperToolsSession session { get; init; } = session;
    public DeveloperNetworkTools tools { get; init; } = tools;
    public DeveloperToolsSession.Request request { get; init; } = request;
    public List<DeveloperToolsSession.Request> rows { get; init; } = rows;
    public bool filtered { get; init; } = filtered;
    public List<DeveloperNetworkListColumn> columns { get; init; } = columns;
    public Action manageHeaders { get; init; } = manageHeaders;
    public DeveloperNetworkView.Options options;
}
