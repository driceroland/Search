// Generated from Sources/Search/CompositionReturn.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class CompositionReturn
{
    public static readonly string script = "(function () {\n  var swallowed = 0;\n  function isReturn(e) {\n    return e.key === 'Enter' || e.code === 'Enter' || e.code === 'NumpadEnter' || e.keyCode === 13;\n  }\n  addEventListener('keydown', function (e) {\n    if (!isReturn(e) || !(e.isComposing || e.keyCode === 229)) { swallowed = 0; return; }\n    swallowed = Date.now();\n    e.stopImmediatePropagation();\n  }, true);\n  addEventListener('keyup', function (e) {\n    if (!swallowed || !isReturn(e)) return;\n    var recent = Date.now() - swallowed < 2000;\n    swallowed = 0;\n    if (recent) e.stopImmediatePropagation();\n  }, true);\n})();";
}
