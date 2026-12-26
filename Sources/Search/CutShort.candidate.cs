// Generated from Sources/Search/CutShort.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class CutShort
{
    public static readonly string script = "(() => {\n  const body = document.body;\n  if (!body) return false;\n  if ((body.innerText || \"\").trim().length > 0) return true;\n  return !!document.querySelector(\"video, img, canvas, svg, iframe, embed, object\");\n})()";
}
