// Generated from Tests/SearchTests/SessionSnapshotTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SessionSnapshotTests
{
    private Tab page(string title, TabGroup? group = null, bool privatePage = false)
    {
        var tab = new Tab(shy: privatePage);
        tab.restore(url: (new URL(@string: $"https://example.org/{(title)}") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")), title: title);
        tab.groupID = group?.id;
        return tab;
    }
}
