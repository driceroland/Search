// Generated from Sources/Search/ScrollFrames.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class ScrollFrames
{
    private static NSWindow? bareWindow;

    private static WKWebView? bare;

    private sealed class Ticker : NSObject
    {
        public void fire(CADisplayLink link)
        {
            tick(link.timestamp);
        }
    }

    private static double pct(List<double> xs, double p)
    {
        var s = xs.sorted();
        return (s.isEmpty ? 0 : (((s[Math.Min((s.count - 1), checked((long)(((checked((double)((s.count - 1))) * p) + 0.5))))] * 10)).rounded() / 10));
    }
}
