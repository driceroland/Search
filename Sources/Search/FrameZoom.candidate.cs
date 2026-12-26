// Generated from Sources/Search/FrameZoom.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class FrameZoom
{
    public static readonly string script = "(function () {\n  if (window === top || (innerWidth && innerHeight)) return;\n  function look() {\n    var root = document.documentElement;\n    var laid = root && root.offsetWidth;\n    if (!innerWidth || !innerHeight || !laid) return;\n    removeEventListener('resize', look);\n    var drawn = root.getBoundingClientRect().width;\n    // 0.004 is what Tab tells two zooms apart by: closer than that,\n    // nothing was missed.\n    if (Math.abs(drawn / laid - 1) <= 0.004) return;\n    // A copy: the list itself changes as it is set.\n    var own = [].slice.call(document.adoptedStyleSheets);\n    document.adoptedStyleSheets = own.concat([new CSSStyleSheet()]);\n    document.adoptedStyleSheets = own;\n  }\n  addEventListener('resize', look);\n})();";
}
