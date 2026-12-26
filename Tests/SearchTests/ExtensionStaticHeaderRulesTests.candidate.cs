// Generated from Tests/SearchTests/ExtensionStaticHeaderRulesTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionStaticHeaderRulesTests
{
    private void write(List<Dictionary<string, Any>> rules, string to, Uri @in)
    {
        JSONSerialization.data(withJSONObject: rules).write(to: @in.appendingPathComponent(to));
    }
}
