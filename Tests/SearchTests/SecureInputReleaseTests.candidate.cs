// Generated from Tests/SearchTests/SecureInputReleaseTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class SecureInputReleaseTests
{
    private sealed class MockKeyWindow : NSWindow
    {
        public bool fakeVisible = true;

        public bool fakeMiniaturized = false;
    }
}
