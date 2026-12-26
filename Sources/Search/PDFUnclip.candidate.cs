// Generated from Sources/Search/PDFUnclip.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class PDFUnclip
{
    public static readonly string unclip = "const root = document.scrollingElement || document.documentElement;\nif (!document.body || root.scrollHeight > innerHeight + 2) return false;\nlet box = null, extra = 0;\nfor (const el of document.body.querySelectorAll('*')) {\n    if (el.clientHeight < innerHeight * 0.25) continue;\n    const over = el.scrollHeight - el.clientHeight;\n    if (over <= extra || over <= 2) continue;\n    const y = getComputedStyle(el).overflowY;\n    if (y !== 'auto' && y !== 'scroll' && y !== 'overlay') continue;\n    box = el; extra = over;\n}\nif (!box) return false;\nconst kept = [];\nfor (let el = box; el; el = el.parentElement) {\n    kept.push([el, el.getAttribute('style'), el.scrollTop]);\n    const s = el.style;\n    s.setProperty('overflow', 'visible', 'important');\n    s.setProperty('height', 'auto', 'important');\n    s.setProperty('max-height', 'none', 'important');\n    const position = getComputedStyle(el).position;\n    if (position === 'fixed' || position === 'absolute') s.setProperty('bottom', 'auto', 'important');\n}\nwindow.__searchPDFKept = kept;\nreturn true;";

    public static readonly string restore = "const kept = window.__searchPDFKept || [];\ndelete window.__searchPDFKept;\nfor (const [el, style] of kept) {\n    if (style === null) el.removeAttribute('style'); else el.setAttribute('style', style);\n}\nfor (const [el, , top] of kept) el.scrollTop = top;\nreturn kept.length;";
}
