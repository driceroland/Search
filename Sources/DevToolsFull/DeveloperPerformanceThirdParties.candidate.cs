// Generated from Sources/DevToolsFull/DeveloperPerformanceThirdParties.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperPerformanceThirdParties
{
    public static readonly string key = "developerTools.performance.dimThirdParties";

    public static string? firstPartySite(DeveloperPerformanceProfile profile, Uri? page = null)
    {
        var address = (profile.pageInfo["url"] ?? (page?.absoluteString ?? DeveloperPerformanceInsights.mainDocument(profile, page: page)?.url));
        return address.flatMap((__swiftArg1_0) => DeveloperPerformanceInsights.site(of: __swiftArg1_0));
    }

    public static string? scriptURL(DeveloperPerformanceEvent @event)
    {
        var url = (@event.data["url"] ?? @event.data["scriptName"]);
        if (!((url is { } __swiftOptional2) && (!__swiftOptional2.isEmpty)))
        {
            return null;
        }
        return __swiftOptional2;
    }
}
