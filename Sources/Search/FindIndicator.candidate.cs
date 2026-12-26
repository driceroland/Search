// Generated from Sources/Search/FindIndicator.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class FindIndicator
{
    private Task<void, Never>? presentation;

    private Any? input;

    public void dismiss()
    {
        presentation?.cancel();
        presentation = null;
        bubble?.removeFromSuperview();
        if ((input is { } __swiftOptional1))
        {
            NSEvent.removeMonitor(__swiftOptional1);
        }
        input = null;
    }

    private sealed class Bubble : NSView
    {
        private readonly NSImage image;
    }
}
