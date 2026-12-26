using System.Text.Json;
using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class PullRequestStatusTests
{
    private const string Base = "https://github.com/owner/Repo/pull/42";

    [Fact]
    public void OnlyGitHubPullRequestViewsShareAnIdentity()
    {
        foreach (var suffix in new[] { "", "/", "/commits", "/files/", "/changes", "/checks",
                     "/commits/031fd42128dadb663dc394d10e2788d057d1b79f", "?w=1#discussion" })
            Assert.Equal("/owner/repo/pull/42", PullRequests.Path(new Uri(Base + suffix)));

        foreach (var url in new[] { "http://github.com/a/b/pull/1", "https://github.com.example/a/b/pull/1",
                     "https://github.com:8443/a/b/pull/1", "https://github.com/a/b/issues/42",
                     "https://github.com/a/b", "https://github.com/login", "https://github.com/a/b/pull/new",
                     "https://github.com/a/b/pull/0", Base + ".diff", Base + "/unrelated",
                     "https://github.com/a/b%2Fpull/42", "https://github.com/a/b/pull//42" })
            Assert.Null(PullRequests.Path(new Uri(url)));
    }

    [Fact]
    public void RequiresAnExactEscapedRouteAndNoCredentials()
    {
        const string sha = "031FD42128DADB663DC394D10E2788D057D1B79F";
        Assert.Equal("/a-b/c.d_e/pull/103", PullRequests.Path(new Uri("HTTPS://GITHUB.COM:443/A-b/C.d_e/pull/103")));
        Assert.Equal("/owner/repo/pull/42", PullRequests.Path(new Uri(Base + "/files/" + sha)));
        Assert.Equal("/owner/repo/pull/42", PullRequests.Path(new Uri(Base + "/changes/" + sha)));
        Assert.Null(PullRequests.Path(null));
        Assert.Null(PullRequests.Path(new Uri("/a/b/pull/42", UriKind.Relative)));

        foreach (var url in new[] { Base + "/checks/" + sha, Base + "/files/031fd42",
                     "https://github.com./a/b/pull/1", "https://www.github.com/a/b/pull/1",
                     "https://person@github.com/a/b/pull/1", "https://@github.com/a/b/pull/1",
                     "https://person:secret@github.com/a/b/pull/1", "https://github.com/a/%62/pull/1",
                     "https://github.com/a/b/../c/pull/1", "https://github.com/a/b/pull/01" })
            Assert.Null(PullRequests.Path(new Uri(url)));
    }

    [Fact]
    public void StoresTheOptInAndDropsTransientStatusWhenTheAddressChanges()
    {
        Assert.False(JsonSerializer.Deserialize<Preferences>("{}")!.ShowsPullRequestStatus);
        var prefs = JsonSerializer.Deserialize<Preferences>("""{"tabs.pullRequestStatus":true}""")!;
        Assert.True(prefs.ShowsPullRequestStatus);
        using var settings = JsonDocument.Parse(JsonSerializer.Serialize(prefs));
        Assert.True(settings.RootElement.GetProperty("tabs.pullRequestStatus").GetBoolean());

        var tab = new Tab { Url = Base };
        var changes = new List<PullRequestStatus?>();
        tab.PullRequestStatusChanged += () => changes.Add(tab.PullRequestStatus);
        tab.SetPullRequestStatus(PullRequestStatus.Merged);
        tab.Url = Base;
        Assert.Equal(PullRequestStatus.Merged, tab.PullRequestStatus);
        var restored = JsonSerializer.Deserialize<Tab>(JsonSerializer.Serialize(tab))!;
        Assert.Equal(Base, restored.Url);
        Assert.Null(restored.PullRequestStatus);
        tab.Url = Base + "/files";
        tab.Url = Base;
        Assert.Equal(new PullRequestStatus?[] { PullRequestStatus.Merged, null }, changes);
    }
}
