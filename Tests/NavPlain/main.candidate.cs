// Generated from Tests/NavPlain/main.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.NavPlain;

internal sealed class Answering : NSObject, WKNavigationDelegate
{
    public readonly useconds_t hold;

    public Answering(useconds_t hold)
    {
        this.hold = hold;
    }

    public void webView(WKWebView webView, WKNavigation didCommit)
    {
        if ((hold > 0))
        {
            usleep(hold);
        }
    }
}

internal static class mainFile
{
    public static Dictionary<string, List<List<double>>> parts = new Dictionary<string, List<List<double>>> {  };
    public static string kind = "";
    public static double now()
    {
        return (DateTimeOffset.UtcNow.timeIntervalSince1970 * 1000);
    }
    public static readonly string spaJS = "(() => {\n  window.__gaps = null;\n  const t0 = performance.now();\n  let last = t0, worst = 0;\n  const ch = new MessageChannel();\n  const tick = () => {\n    const now = performance.now();\n    worst = Math.max(worst, now - last); last = now;\n    if (now - t0 < 1000) ch.port2.postMessage(0); else window.__gaps = worst;\n  };\n  document.getElementById('spa').click();\n  const done = performance.now() - t0;\n  last = performance.now();\n  ch.port1.onmessage = tick;\n  ch.port2.postMessage(0);\n  window.__spaClick = done;\n  return 1;\n})()";
    public static double median(List<double> xs)
    {
        var s = xs.sorted();
        var m = (s.count / 2);
        var v = (((s.count % 2) == 1) ? s[m] : (((s[(m - 1)] + s)[m]) / 2));
        return (((v * 10)).rounded() / 10);
    }
}
