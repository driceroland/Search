// Generated from Tests/SearchTests/FilterResponsesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class FilterResponsesTests
{
    private readonly string rules = "||alpha.example/events/$xhr,redirect=noopjson\n||alpha.example/events/\n/record?kind=sample$xmlhttprequest\n/record?kind=sample$redirect=noopjson,domain=alpha.example|beta.example,xmlhttprequest\n@@||alpha.example/events/keep$xhr\n@@||other.example/events/\n@@/record?kind=sample$domain=beta.example\n@@||alpha.example/account$document";

    [global::Xunit.Fact]
    public void testOnlySupportedScopedRulesQualify()
    {
        var result = FilterRules.convert(rules);
        ((Action)(() => { var __swiftActual1 = result.skipped; var __swiftExpected1 = 0; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        var responses = result.responses;
        global::Xunit.Assert.NotNull(responses.script(@for: "alpha.example"));
        global::Xunit.Assert.NotNull(responses.script(@for: "beta.example"));
        global::Xunit.Assert.Null(responses.script(@for: "notalpha.example"));
        global::Xunit.Assert.Null(responses.script(@for: "other.example"));
        foreach (var text in new[] { "||alpha.example/events/", "||alpha.example/events/$xhr,redirect=https://other.example", "||alpha.example/events/$script,redirect=noopjs", "||alpha.example/events/$xhr,redirect=noopjson,redirect=nooptext", "||alpha.example/a*b*c$xhr,redirect=noopjson", "||alpha.example/events/$image\n||alpha.example/events/$xhr,redirect-rule=noopjson", "||alpha.example/events/$xhr,redirect-rule=noopjson", "/record*send\n/record*send$xhr,redirect=noopjson,domain=alpha.example", "/record\n/record$xhr,redirect=noopjson", "/record\n/record$xhr,redirect=noopjson,domain=alpha.example,third-party", "/record\n/record$xhr,redirect=noopjson,domain=alpha.example|~beta.example" })
        {
            global::Xunit.Assert.True((FilterRules.convert(text).responses.script(@for: "alpha.example")) is null, text);
        }
    }

    [global::Xunit.Fact]
    public void testExceptionsCanExcludeOneSiteOrTheWholePair()
    {
        string pair = "/log$xhr,redirect=noopjson,domain=alpha.example|beta.example\n/log$xhr";
        var allow = FilterRules.convert((pair + "\n@@||alpha.example^$document")).responses;
        global::Xunit.Assert.Null(allow.script(@for: "alpha.example"));
        global::Xunit.Assert.NotNull(allow.script(@for: "beta.example"));
        var both = FilterRules.convert((pair + "\n@@/^[a-z]+:/$xhr"));
        global::Xunit.Assert.Null(both.responses.script(@for: "alpha.example"));
        global::Xunit.Assert.Null(both.responses.script(@for: "beta.example"));
        ((Action)(() => { var __swiftActual5 = both.skipped; var __swiftExpected5 = 0; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
    }
}
