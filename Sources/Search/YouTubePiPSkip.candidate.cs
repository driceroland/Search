// Generated from Sources/Search/YouTubePiPSkip.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class YouTubePiPSkip
{
    public static readonly string key = "float.youtubeSkipAd";

    public static readonly string accessKey = "9";

    public static bool enabled
    {
        get
        {
            return Store.settings.@bool(forKey: key);
        }
    }

    private static readonly string findButton = "function findButton(video) {\n  var player = video && video.closest('.html5-video-player.ad-showing');\n  if (!player) return null;\n  var buttons = player.querySelectorAll('button.ytp-skip-ad-button, button.ytp-ad-skip-button-modern, button.ytp-ad-skip-button');\n  for (var button of buttons) {\n    if (button.closest('[hidden], [inert], [aria-hidden=\"true\"], [aria-disabled=\"true\"], :disabled')) continue;\n    var rect = button.getBoundingClientRect();\n    if (!rect.width || !rect.height) continue;\n    if (getComputedStyle(button).pointerEvents === 'none') continue;\n    var hidden = false;\n    for (var node = button; node && node !== player; node = node.parentElement) {\n      if (getComputedStyle(node).opacity === '0' || node.style?.visibility === 'hidden') {\n        hidden = true;\n        break;\n      }\n    }\n    if (!hidden) return button;\n  }\n  return null;\n}";
}
