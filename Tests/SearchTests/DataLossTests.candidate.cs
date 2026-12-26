// Generated from Tests/SearchTests/DataLossTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class DataLossTests
{
    private Session.Entry entry(string url)
    {
        return new Session.Entry(url: url, title: url);
    }
}
