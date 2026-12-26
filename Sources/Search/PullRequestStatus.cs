using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName("tabs.pullRequestStatus")]
    public bool ShowsPullRequestStatus { get; set; }
}

public sealed partial class Tab
{
    private string pullRequestAddress = Address.Blank;

    public string Url
    {
        get => pullRequestAddress;
        set
        {
            if (pullRequestAddress == value) return;
            pullRequestAddress = value;
            SetPullRequestStatus(null);
            PullRequestAddressChanged?.Invoke();
        }
    }

    [JsonIgnore] public PullRequestStatus? PullRequestStatus { get; private set; }
    public event Action? PullRequestStatusChanged;
    public event Action? PullRequestAddressChanged;

    public void SetPullRequestStatus(PullRequestStatus? status)
    {
        if (PullRequestStatus == status) return;
        PullRequestStatus = status;
        PullRequestStatusChanged?.Invoke();
    }
}

public enum PullRequestStatus
{
    Open,
    Draft,
    Merged,
    Closed
}

public static partial class PullRequests
{
    // Match the escaped input. System.Uri can collapse dot segments or unescape
    // characters before returning AbsolutePath.
    [GeneratedRegex(@"\A(?i:https://github\.com)(?::0*443)?(?<pr>/[A-Za-z0-9-]+/[A-Za-z0-9_.-]+/pull/[1-9][0-9]*)(?:/(?:checks|(?:files|changes|commits)(?:/[0-9a-fA-F]{40})?))?/?(?:[?#].*)?\z",
        RegexOptions.CultureInvariant)]
    private static partial Regex Route();

    public static string? Path(Uri? url)
    {
        if (url is not { IsAbsoluteUri: true, Scheme: "https", Port: 443 }) return null;
        var match = Route().Match(url.OriginalString);
        return match.Success ? match.Groups["pr"].Value.ToLowerInvariant() : null;
    }

    public static string Label(PullRequestStatus state) => "Pull request " + state.ToString().ToLowerInvariant();

    public static PullRequestStatus? State(string? name) => name switch
    {
        "open" => PullRequestStatus.Open,
        "draft" => PullRequestStatus.Draft,
        "merged" => PullRequestStatus.Merged,
        "closed" => PullRequestStatus.Closed,
        _ => null
    };

    public const string ReadHeader = """
        const header = document.querySelector('[data-telemetry-action="pull_requests.header.region"]');
        if (header) {
          const conversation = header.querySelector('a[data-telemetry-action="pull_requests.navigation.conversation"]');
          if (conversation?.getAttribute('href')?.toLowerCase() !== path) return null;
          const label = header.querySelector('[data-component="PageHeader.Description"] [data-component="StateLabel"]');
          switch (label?.dataset.status) {
            case 'pullOpened': return 'open';
            case 'pullClosed': return 'closed';
            case 'pullMerged': return 'merged';
            case 'draft': return 'draft';
            default: return null;
          }
        }
        const partial = document.querySelector('#pull-state');
        if (partial?.dataset.url?.toLowerCase() !== path + '/partials/state') return null;
        switch (partial.querySelector(':scope > .State')?.title) {
          case 'Status: Open': return 'open';
          case 'Status: Closed': return 'closed';
          case 'Status: Merged': return 'merged';
          case 'Status: Draft': return 'draft';
          default: return null;
        }
        """;

    public const string Inspect = """
        const href = new URL(address).href;
        if (location.href !== href) return null;
        const read = () => {
        """ + "\n" + ReadHeader + "\n" + """
        };
        const state = read();
        if (state) return state;
        // pushState can arrive before the replacement header. Wait for the DOM,
        // only during that transition, without polling or waking another page.
        return await new Promise(resolve => {
          const finish = value => {
            observer.disconnect();
            clearTimeout(timeout);
            if (window.__searchCancelPRRead?.request === request) delete window.__searchCancelPRRead;
            resolve(value);
          };
          window.__searchCancelPRRead?.cancel();
          const observer = new MutationObserver(() => {
            if (location.href !== href) { finish(null); return; }
            const state = read();
            if (state) finish(state);
          });
          const timeout = setTimeout(() => finish(null), 10000);
          window.__searchCancelPRRead = { request, cancel: () => finish(null) };
          observer.observe(document, {subtree: true, childList: true, attributes: true,
                                      attributeFilter: ['href', 'data-url', 'data-status', 'title']});
        });
        """;
}
