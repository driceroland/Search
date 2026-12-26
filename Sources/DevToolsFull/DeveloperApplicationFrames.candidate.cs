// Generated from Sources/DevToolsFull/DeveloperApplicationFrames.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperApplicationMore
{
    public static void open(DeveloperFrameNode.Resource resource, DeveloperToolsSession @in)
    {
        if ((DeveloperFrameDetails.opensInSources(resource.type) || (!revealInNetwork)(resource.url, @in: @in)))
        {
            @in.revealSource(url: resource.url, line: 1);
        }
    }

    private static readonly string frameWalk = "let w = window, owner = null;\nfor (const index of path) {\n    const child = w.frames[index];\n    if (!child) return null;\n    owner = null;\n    try {\n        owner = Array.from(w.document.querySelectorAll('iframe, frame, object, embed'))\n            .find((element) => element.contentWindow === child) || null;\n    } catch {}\n    w = child;\n}";
}
