// Generated from Sources/Search/PullRequestStatus.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum PullRequestStatus
{
    open,
    draft,
    merged,
    closed,
}

internal static class PullRequestStatusRawValues
{
    public static string RawValue(PullRequestStatus value) => value switch
    {
        PullRequestStatus.open => "open",
        PullRequestStatus.draft => "draft",
        PullRequestStatus.merged => "merged",
        PullRequestStatus.closed => "closed",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal record struct PullRequestSign(PullRequestStatus state) : View
{
    public PullRequestStatus state { get; init; } = state;
}
