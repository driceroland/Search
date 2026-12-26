// Generated from Tests/SearchTests/LittleWindowFrameTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LittleWindowFrameTests
{
    private (LittleWindow, NSWindow) preview(Browser @for)
    {
        LittleWindow.show((new URL(@string: "about:blank") ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")), @for: @for, front: false);
        var little = (LittleWindow.all.last ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        var window = (NSApp.window(withWindowNumber: little.windowNumber) ?? throw new global::Xunit.Sdk.XunitException("Expected a value."));
        return (little, window);
    }
}
