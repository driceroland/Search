// Generated from Sources/DevToolsFull/DeveloperIssuesModel.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperIssuesModel : ObservableObject
{
    public List<DeveloperIssueGroup> groups = new List<DeveloperIssueGroup> {  };

    public long hidden = 0;

    public string? problem;

    public Dictionary<long, List<DeveloperIssueMark>> marks = new Dictionary<long, List<DeveloperIssueMark>> {  };

    public string? revealed;

    public Dictionary<DeveloperIssueKind, long> counts
    {
        get
        {
            return DeveloperIssueRules.counts(groups);
        }
    }

    public long total
    {
        get
        {
            return groups.reduce(0, (__swiftArg1_0, __swiftArg1_1) => (__swiftArg1_0 + __swiftArg1_1.count));
        }
    }

    private static readonly string thirdPartyKey = "developerTools.issues.thirdPartyCookies";

    private static readonly string byCategoryKey = "developerTools.issues.groupByCategory";

    private static readonly string byKindKey = "developerTools.issues.groupByKind";

    private static readonly string contrastKey = "developerTools.issues.lowTextContrast";

    private Task<void, Never>? poll;

    private List<DeveloperIssueMessage> messages = new List<DeveloperIssueMessage> {  };

    private record struct CookieEntry(string requestID, string url, List<DeveloperIssue> issues, DateTimeOffset time);

    private List<CookieEntry> cookieEntries = new List<CookieEntry> {  };

    private List<DeveloperIssue> formIssues = new List<DeveloperIssue> {  };

    private List<DeveloperIsolationResponse> isolationResponses = new List<DeveloperIsolationResponse> {  };

    private bool? crossOriginIsolated;

    private List<DeveloperIssue> contrastIssues = new List<DeveloperIssue> {  };

    private List<DeveloperIssue> preserved = new List<DeveloperIssue> {  };

    private record struct Holder(string scan, string objectID, string? target = null);

    private Holder? formHolder;

    private Holder? stateHolder;

    private Holder? contrastHolder;

    private long scanSerial = 0;

    private long scannedVersion = (-2);

    private string? scannedTarget;

    private bool formScanDue = true;

    private long failedScans = 0;

    private long lostStates = 0;

    private bool contrastDue = false;

    private Task<void, Never>? hoverTask;

    private Task<void, Never>? marksTask;

    private (Dictionary<DeveloperIssueElement, List<DeveloperIssueMark>> wanted, long revision, long root)? marked;

    private Guid? lastLineID;

    private long viewers = 0;

    private bool wake = false;

    private long frontendFailures = 0;

    private static Dictionary<ObjectIdentifier, (WeakSession session, DeveloperIssuesModel model)> models = new Dictionary<ObjectIdentifier, (WeakSession session, DeveloperIssuesModel model)> {  };

    public void viewAppeared()
    {
        viewers += 1;
        formScanDue = true;
        failedScans = 0;
        lostStates = 0;
        if (showLowContrast)
        {
            contrastDue = true;
        }
        wake = true;
    }

    public void viewDisappeared()
    {
        viewers = Math.Max(0, (viewers - 1));
    }

    private async Task tick()
    {
        if (!((session is { } __swiftOptional7) && __swiftOptional7.ready))
        {
            return;
        }
        await drainFrontend(__swiftOptional7);
        await checkPage(__swiftOptional7);
    }

    private static readonly string drain = "return globalThis.searchIssues ? globalThis.searchIssues.drain() : null;";

    private void recompute()
    {
        var issues = (preserved + current)();
        if ((session is { } __swiftOptional10))
        {
            issues = DeveloperIssueRules.link(issues, requests: __swiftOptional10.requests.map((__swiftArg11_0) => (__swiftArg11_0.id, __swiftArg11_0.url)));
        }
        var include = options.includeThirdPartyCookies;
        var next = DeveloperIssueRules.aggregate(issues, includeThirdParty: include);
        if ((next != groups))
        {
            groups = next;
            resolveMarks();
        }
        var hiddenNow = DeveloperIssueRules.hiddenCount(issues, includeThirdParty: include);
        if ((hiddenNow != hidden))
        {
            hidden = hiddenNow;
        }
    }

    public void reveal(string source, long line, long? column)
    {
        session?.revealSource(url: source, line: line, column: column);
    }

    public bool canReveal(DeveloperIssueElement element)
    {
        return ((formHolder?.scan == element.scan) || (contrastHolder?.scan == element.scan));
    }

    public void reveal(string issue)
    {
        expanded = expanded.filter((__swiftArg13_0) => (!__swiftArg13_0.hasPrefix)("section:"));
        expanded.insert(issue);
        revealed = issue;
        Self.show();
    }
}
