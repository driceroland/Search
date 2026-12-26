// Generated from Tests/SearchTests/ExtensionLoadRaceTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionLoadRaceTests
{
    private long loaded(string id, Extensions extensions)
    {
        return extensions.controller.extensionContexts.filter((__swiftArg1_0) => (__swiftArg1_0.uniqueIdentifier == id)).count;
    }
}
