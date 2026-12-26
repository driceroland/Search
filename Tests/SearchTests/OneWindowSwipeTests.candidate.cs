// Generated from Tests/SearchTests/OneWindowSwipeTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class OneWindowSwipeTests
{
    private bool? motion;

    private List<Browser> windows(Profile of)
    {
        return Browsers.all.filter((__swiftArg2_0) => (__swiftArg2_0.profileID == of.id));
    }
}
