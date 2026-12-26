// Generated from Sources/DevToolsFull/DeveloperNetworkPanes.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal record struct DeveloperNetworkSearchView(List<DeveloperToolsSession.Request> requests, long focusRequest, Action<string, DeveloperRequestTab> reveal, Action close) : View
{
    public List<DeveloperToolsSession.Request> requests { get; init; } = requests;
    public Action<string, DeveloperRequestTab> reveal { get; init; } = reveal;
    public Action close { get; init; } = close;
    public DeveloperToolsSession session;

    public DeveloperNetworkTools tools;

    private string query = "";

    private bool caseSensitive = false;

    private bool regex = false;

    private List<DeveloperNetworkTools.SearchHit> hits = new List<DeveloperNetworkTools.SearchHit> {  };

    private bool searching = false;

    private bool searched = false;

    private bool focused;

    private void run()
    {
        var text = query;
        if (!((!text.isEmpty)))
        {
            return;
        }
        searching = true;
        new Task(() => { hits = await tools.search(text, @in: requests, caseSensitive: caseSensitive, regex: regex); searching = false; searched = true; });
    }
}

internal record struct DeveloperNetworkBlockingView(List<DeveloperToolsSession.Request> requests, Action close) : View
{
    public List<DeveloperToolsSession.Request> requests { get; init; } = requests;
    public Action close { get; init; } = close;
    public DeveloperNetworkTools tools;

    private string draft = "";

    private bool adding = false;

    private string? problem;

    private bool focused;

    private long affected(string pattern)
    {
        return requests.filter((__swiftArg2_0) => ((tools.extras[__swiftArg2_0.id]?.blocked == true) && Self.matches(pattern, __swiftArg2_0.url))).count;
    }

    private long throttled(string pattern)
    {
        return requests.filter((__swiftArg3_0) => ((tools.extras[__swiftArg3_0.id]?.throttled != null) && Self.matches(pattern, __swiftArg3_0.url))).count;
    }
}

internal record struct DeveloperThrottlingProfileForm(bool bandwidth, Action<DeveloperNetworkTools.ThrottlingProfile> save) : View
{
    public bool bandwidth { get; init; } = bandwidth;
    public Action<DeveloperNetworkTools.ThrottlingProfile> save { get; init; } = save;
    private string name = "";

    private string download = "";

    private string upload = "";

    private string latency = "0";
}

internal record struct DeveloperNetworkMessagesView(DeveloperToolsSession.Request request) : View
{
    public DeveloperToolsSession.Request request { get; init; } = request;
    public DeveloperNetworkTools tools;

    public enum Kind
    {
        all,
        sent,
        received,
    }

    public static class KindRawValues
    {
        public static string RawValue(Kind value) => value switch
        {
            Kind.all => "All",
            Kind.sent => "Send",
            Kind.received => "Receive",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }

    private List<DeveloperNetworkTools.Frame> frames = new List<DeveloperNetworkTools.Frame> {  };

    private long count = 0;

    private long cleared = 0;

    private string filter = "";

    private long? selection;

    private long dropped = 0;

    public static string clock(double time)
    {
        return DeveloperMeasure.clock.@string(from: new Date(timeIntervalSince1970: time));
    }
}

internal record struct DeveloperNetworkFilterField(List<DeveloperToolsSession.Request> requests, Dictionary<string, DeveloperNetworkTools.Extra> extras) : View
{
    public List<DeveloperToolsSession.Request> requests { get; init; } = requests;
    public Dictionary<string, DeveloperNetworkTools.Extra> extras { get; init; } = extras;
    public string query;

    private bool focused;

    private long chosen = 0;

    private bool dismissed = false;

    private void accept(string suggestion)
    {
        query = DeveloperNetworkFilter.complete(query, with: suggestion);
        chosen = 0;
    }
}

internal record struct DeveloperNetworkTimingPopover(DeveloperToolsSession.Request request, Dictionary<string, double> timing, double origin) : View
{
    public DeveloperToolsSession.Request request { get; init; } = request;
    public Dictionary<string, double> timing { get; init; } = timing;
    public double origin { get; init; } = origin;
    public static string seconds(double milliseconds)
    {
        return DeveloperFormat.seconds(milliseconds);
    }
}

internal record struct DeveloperNetworkInitiatorPopover(List<DeveloperRequestDetails.StackFrame> frames, Action<DeveloperRequestDetails.StackFrame> reveal) : View
{
    public List<DeveloperRequestDetails.StackFrame> frames { get; init; } = frames;
    public Action<DeveloperRequestDetails.StackFrame> reveal { get; init; } = reveal;
}
