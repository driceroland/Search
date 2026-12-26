// Generated from Tests/SearchTests/ExtensionPagePolicyTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionPagePolicyTests
{
    private Any? held(Any? csp, long version = 3)
    {
        Dictionary<string, Any> manifest = new Dictionary<string, Any> { ["manifest_version"] = version };
        if ((csp is { } __swiftOptional1))
        {
            manifest["content_security_policy"] = __swiftOptional1;
        }
        return ExtensionShims.holdingPagesPolicy(manifest)["content_security_policy"];
    }
}
