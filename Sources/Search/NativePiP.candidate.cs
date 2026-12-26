// Generated from Sources/Search/NativePiP.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum FloatStyle
{
    search,
    system,
}

internal static class FloatStyleRawValues
{
    public static string RawValue(FloatStyle value) => value switch
    {
        FloatStyle.search => "search",
        FloatStyle.system => "system",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal static class NativePiP
{
    public static bool chosen
    {
        get
        {
            return (Store.settings.@string(forKey: "float.style") == FloatStyle.system.rawValue);
        }
    }

    public static void allowEverywhere()
    {
        foreach (var web in Web.pages.allObjects)
        {
            allow(web.configuration.preferences);
        }
    }

    private static NSObjectProtocol? activity;

    private static Timer? sweep;

    public static void keepAwake(Tab @for, bool active)
    {
        if (active)
        {
            activeTabs.add(@for);
        }
        else
        {
            activeTabs.remove(@for);
        }
        settleActivity();
    }

    public static readonly string off = "(function () {\n  var videos = document.querySelectorAll('video'), out = false;\n  for (var i = 0; i < videos.length; i++) {\n    if (videos[i].webkitPresentationMode === 'picture-in-picture') {\n      try { videos[i].webkitSetPresentationMode('inline'); out = true; } catch (e) {}\n    }\n  }\n  return out ? 'out' : 'none';\n})();";
}
