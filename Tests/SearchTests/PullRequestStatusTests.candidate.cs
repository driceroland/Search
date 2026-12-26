// Generated from Tests/SearchTests/PullRequestStatusTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PullRequestStatusTests
{
    private readonly string @base = "https://github.com/owner/Repo/pull/42";

    [global::Xunit.Fact]
    public void testOnlyGitHubPullRequestViewsShareAnIdentity()
    {
        foreach (var suffix in new[] { "", "/", "/commits", "/files/", "/changes", "/checks", "/commits/031fd42128dadb663dc394d10e2788d057d1b79f", "?w=1#discussion" })
        {
            ((Action)(() => { var __swiftActual1 = PullRequestStatus.path(@for: new URL(@string: (@base + suffix))); var __swiftExpected1 = "/owner/repo/pull/42"; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        }
        foreach (var url in new[] { "http://github.com/a/b/pull/1", "https://github.com.example/a/b/pull/1", "https://github.com:8443/a/b/pull/1", "https://github.com/a/b/issues/42", "https://github.com/a/b", "https://github.com/login", "https://github.com/a/b/pull/new", "https://github.com/a/b/pull/0", (@base + ".diff"), (@base + "/unrelated"), "https://github.com/a/b%2Fpull/42", "https://github.com/a/b/pull//42" })
        {
            global::Xunit.Assert.True((PullRequestStatus.path(@for: new URL(@string: url))) is null, url);
        }
    }
}
