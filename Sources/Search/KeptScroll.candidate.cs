// Generated from Sources/Search/KeptScroll.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class KeptScroll
{
    public static readonly string script = "(function () {\n  var kept = null;\n  addEventListener('pagehide', function (e) {\n    kept = e.persisted && history.scrollRestoration === 'manual'\n      ? [window.scrollX, window.scrollY] : null;\n  });\n  addEventListener('pageshow', function (e) {\n    var was = kept;\n    kept = null;\n    if (!e.persisted || !was || !(was[0] || was[1])) return;\n    if (window.scrollX === 0 && window.scrollY === 0) window.scrollTo(was[0], was[1]);\n  });\n})();";
}
