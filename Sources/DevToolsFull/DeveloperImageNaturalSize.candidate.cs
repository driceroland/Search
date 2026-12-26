// Generated from Sources/DevToolsFull/DeveloperImageNaturalSize.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperImageNaturalSize
{
    public static readonly string script = "const out = {};\nawait Promise.all(srcs.slice(0, 300).map((src) => new Promise((resolve) => {\n    const probe = new Image();\n    probe.onload = () => { if (probe.naturalWidth) out[src] = [probe.naturalWidth, probe.naturalHeight]; resolve(); };\n    probe.onerror = () => resolve();\n    setTimeout(resolve, 1500);\n    probe.src = src + (src.includes(\"?\") ? \"&\" : \"?\") + \"search-natural-size=\" + Math.random().toString(36).slice(2);\n})));\nreturn out;";

    private static double? number(Any? value)
    {
        return DeveloperProtocolValue.number(value);
    }
}
