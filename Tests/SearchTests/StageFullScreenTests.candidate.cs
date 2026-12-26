// Generated from Tests/SearchTests/StageFullScreenTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

private sealed class LentPage : WKWebView
{
    public WKWebView.FullscreenState lent = WKWebView.FullscreenState.notInFullscreen;
}

private sealed class FakeFullScreenPlaceholderView : NSView
{
}

private sealed class TestWindow : NSWindow
{
    public bool key = true;
}

public sealed class StageFullScreenTests
{
    private long ended = 0;

    private long chromeBack = 0;

    private List<WKWebView> fronted = new List<WKWebView> {  };

    private List<LentPage> tabs = new List<LentPage> {  };
}
