// Generated from Sources/Search/VideoKeys.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class VideoKeys
{
    public static bool on = false;

    public static readonly string off = "window.__searchVideoKeysOff = true;";

    public static readonly string script = "(() => {\n  window.__searchVideoKeysOff = false;\n  if (window.__searchVideoKeys) return;\n  window.__searchVideoKeys = true;\n  window.addEventListener('keydown', (e) => {\n    if (window.__searchVideoKeysOff || e.defaultPrevented || e.metaKey || e.ctrlKey || e.altKey) return;\n    const media = e.target;\n    if (!(media instanceof HTMLMediaElement) || !media.controls) return;\n    // Filling the screen, WebKit's controls take Space themselves.\n    if (document.fullscreenElement || media.webkitDisplayingFullscreen) return;\n    if (e.key === ' ' && !e.shiftKey) {\n      if (media.paused || media.ended) media.play().catch(() => {}); else media.pause();\n    } else if ((e.key === 'ArrowLeft' || e.key === 'ArrowRight') && !e.shiftKey && isFinite(media.duration)) {\n      const to = media.currentTime + (e.key === 'ArrowRight' ? 5 : -5);\n      media.currentTime = Math.max(0, Math.min(media.duration, to));\n    } else return;\n    e.preventDefault();\n  });\n})();";
}
