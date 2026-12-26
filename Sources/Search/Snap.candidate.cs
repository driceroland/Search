// Generated from Sources/Search/Snap.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class SnapGeometry
{
    public record struct Choice
    {
        public enum Kind
        {
            area,
            element,
            page,
        }

        public static class KindRawValues
        {
            public static string RawValue(Kind value) => value switch
            {
                Kind.area => "area",
                Kind.element => "element",
                Kind.page => "page",
                _ => throw new ArgumentOutOfRangeException(nameof(value)),
            };
        }

        public readonly Kind kind;

        public CGRect rect = CGRect.zero;

        public CGPoint scroll = CGPoint.zero;

        public CGSize document = CGSize.zero;

        public CGPoint offset = CGPoint.zero;

        public double scale = 1;

        public Choice(Kind kind, CGRect rect = CGRect.zero, CGPoint scroll = CGPoint.zero, CGSize document = CGSize.zero, CGPoint offset = CGPoint.zero, double scale = 1)
        {
            this.kind = kind;
            this.rect = rect;
            this.scroll = scroll;
            this.document = document;
            this.offset = offset;
            this.scale = scale;
        }
    }

    public record struct Plan(CGRect rect, double? width, bool cropped)
    {
        public CGRect rect { get; init; } = rect;
        public double? width { get; init; } = width;
        public bool cropped { get; init; } = cropped;
    }

    public static readonly double tallest = 30_000;

    public static readonly double budget = 64_000_000;

    public static CGRect page(Choice choice)
    {
        return new CGRect(origin: new CGPoint(x: (-choice.scroll.x), y: (-choice.scroll.y)), size: choice.document);
    }

    public static CGRect view(CGRect css, Choice choice, double zoom)
    {
        var factor = (choice.scale * zoom);
        return new CGRect(x: (((css.minX - choice.offset.x)) * factor), y: (((css.minY - choice.offset.y)) * factor), width: (css.width * factor), height: (css.height * factor));
    }

    public static string fileName(DateTimeOffset date, TimeZone @in = TimeZone.current)
    {
        var format = new DateFormatter();
        format.locale = new Locale(identifier: "en_US_POSIX");
        format.timeZone = @in;
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss";
        return $"Capture {(format.@string(from: date))}.png";
    }

    public static Uri? @file(bool copyOnly, Uri @in, DateTimeOffset at = DateTimeOffset.UtcNow)
    {
        return (copyOnly ? null : Browser.free(fileName(at), @in: @in));
    }

    public static Dictionary<string, Any>? taken;

    public static readonly string script = "(function () {\n  if (window.__officeCapture) return;\n  var host = null, frame = null, tag = null, band = null, bar = null;\n  var live = false, done = null, start = null, dragging = false, target = null;\n  // The Mac's accent colour, as \"r, g, b\" (see SnapGeometry.accent).\n  var accent = '10, 132, 255';\n\n  function css(el, text) { el.style.cssText = text; return el; }\n\n  function build() {\n    host = css(document.createElement('div'),\n      'all:initial;position:fixed;left:0;top:0;width:0;height:0;z-index:2147483647;pointer-events:none');\n    var root = host.attachShadow({ mode: 'closed' });\n    // The outline in the accent colour, ringed in white and then a dark\n    // hairline so it reads on a page of any colour, a dark one included,\n    // and a fill of the accent a little stronger in dark mode. It was\n    // near-black on near-black there, and hard to see.\n    var look = document.createElement('style');\n    look.textContent =\n      '.frame{position:fixed;pointer-events:none;box-sizing:border-box;border-radius:4px;display:none;' +\n      'border:2px solid rgb(' + accent + ');background:rgba(' + accent + ',.12);' +\n      'box-shadow:0 0 0 1px rgba(255,255,255,.9),0 0 0 2px rgba(0,0,0,.35)}' +\n      '.band{position:fixed;pointer-events:none;box-sizing:border-box;display:none;' +\n      'border:2px solid rgb(' + accent + ');background:rgba(' + accent + ',.08);' +\n      'box-shadow:0 0 0 1px rgba(255,255,255,.9),0 0 0 2px rgba(0,0,0,.35),0 0 0 100vmax rgba(0,0,0,.22)}' +\n      '@media (prefers-color-scheme: dark){' +\n      '.frame{background:rgba(' + accent + ',.24)}' +\n      '.band{background:rgba(' + accent + ',.14);' +\n      'box-shadow:0 0 0 1px rgba(255,255,255,.9),0 0 0 2px rgba(0,0,0,.5),0 0 0 100vmax rgba(0,0,0,.4)}}';\n    root.appendChild(look);\n    frame = document.createElement('div');\n    frame.className = 'frame';\n    tag = css(document.createElement('div'),\n      'position:absolute;font:500 11px -apple-system,BlinkMacSystemFont,sans-serif;color:#fff;' +\n      'background:rgb(' + accent + ');padding:2px 7px;border-radius:5px;white-space:nowrap;overflow:hidden;' +\n      'text-overflow:ellipsis;box-shadow:0 0 0 1px rgba(255,255,255,.6)');\n    frame.appendChild(tag);\n    // The area being dragged, and everything else a shade darker.\n    band = document.createElement('div');\n    band.className = 'band';\n    bar = css(document.createElement('div'),\n      'position:fixed;top:12px;left:50%;transform:translateX(-50%);pointer-events:auto;' +\n      'display:flex;align-items:center;gap:10px;padding:5px 5px 5px 12px;border-radius:10px;' +\n      'background:rgba(23,23,23,.92);color:rgba(255,255,255,.75);cursor:default;' +\n      'font:500 12px -apple-system,BlinkMacSystemFont,sans-serif;white-space:nowrap;' +\n      'box-shadow:0 0 0 1px rgba(255,255,255,.16),0 6px 18px rgba(0,0,0,.18)');\n    var hint = document.createElement('span');\n    hint.textContent = 'Drag an area or click an element';\n    var whole = css(document.createElement('div'),\n      'padding:4px 10px;border-radius:7px;background:#fff;color:#171717;cursor:pointer');\n    whole.textContent = 'Whole Page';\n    whole.setAttribute('role', 'button');\n    whole.addEventListener('click', function (e) {\n      e.preventDefault();\n      e.stopPropagation();\n      finish(pageChoice('page'));\n    });\n    var esc = css(document.createElement('div'),\n      'padding:4px 8px 4px 2px;color:rgba(255,255,255,.5);cursor:pointer');\n    esc.textContent = 'esc';\n    esc.addEventListener('click', function (e) { e.stopPropagation(); off(); });\n    bar.appendChild(hint);\n    bar.appendChild(whole);\n    bar.appendChild(esc);\n    root.appendChild(band);\n    root.appendChild(frame);\n    root.appendChild(bar);\n    document.documentElement.appendChild(host);\n  }\n\n  var known = {\n    nav: 'Navigation', header: 'Header', footer: 'Footer', aside: 'Sidebar', main: 'Main',\n    article: 'Article', section: 'Section', form: 'Form', dialog: 'Dialog', video: 'Video',\n    img: 'Image', picture: 'Image', svg: 'Graphic', canvas: 'Canvas', button: 'Button',\n    iframe: 'Embed', figure: 'Figure', table: 'Table', pre: 'Code'\n  };\n\n  function name(el) {\n    var said = el.getAttribute && (el.getAttribute('aria-label') || el.getAttribute('title'));\n    var what = said && said.trim() ? said.trim()\n             : (known[el.tagName.toLowerCase()] || el.tagName.toLowerCase());\n    if (what.length > 40) what = what.slice(0, 40) + '…';\n    var r = el.getBoundingClientRect();\n    return what + ' · ' + Math.round(r.width) + '×' + Math.round(r.height);\n  }\n\n  function place(el) {\n    var r = el.getBoundingClientRect();\n    frame.style.display = 'block';\n    frame.style.left = r.left + 'px';\n    frame.style.top = r.top + 'px';\n    frame.style.width = r.width + 'px';\n    frame.style.height = r.height + 'px';\n    tag.textContent = name(el);\n    tag.style.top = r.top >= 26 ? '-21px' : '3px';\n    tag.style.left = Math.max(2, -r.left + 4) + 'px';\n    tag.style.maxWidth = Math.max(80, window.innerWidth - Math.max(0, r.left) - 16) + 'px';\n  }\n\n  function under(x, y) {\n    var el = document.elementFromPoint(x, y);\n    if (!el || el === host || el === document.documentElement) return null;\n    return el;\n  }\n\n  function pageChoice(kind, r) {\n    var doc = document.documentElement, body = document.body;\n    var vv = window.visualViewport;\n    return {\n      kind: kind,\n      x: r ? r.left : 0, y: r ? r.top : 0, w: r ? r.width : 0, h: r ? r.height : 0,\n      sx: window.scrollX, sy: window.scrollY,\n      dw: Math.max(doc.scrollWidth, body ? body.scrollWidth : 0, doc.clientWidth),\n      dh: Math.max(doc.scrollHeight, body ? body.scrollHeight : 0, doc.clientHeight),\n      vx: vv ? vv.offsetLeft : 0, vy: vv ? vv.offsetTop : 0, vs: vv ? vv.scale : 1\n    };\n  }\n\n  function ours(e) { return e.target === host; }\n\n  function swallow(e) {\n    if (!live || ours(e)) return;\n    e.preventDefault();\n    e.stopPropagation();\n    e.stopImmediatePropagation();\n  }\n\n  function onDown(e) {\n    if (!live || ours(e)) return;\n    swallow(e);\n    if (e.button !== 0) return;\n    start = { x: e.clientX, y: e.clientY };\n    dragging = false;\n  }\n\n  function onMove(e) {\n    if (!live) return;\n    if (start) {\n      var dx = e.clientX - start.x, dy = e.clientY - start.y;\n      if (!dragging && dx * dx + dy * dy < 16) return;\n      dragging = true;\n      frame.style.display = 'none';\n      band.style.display = 'block';\n      band.style.left = Math.min(start.x, e.clientX) + 'px';\n      band.style.top = Math.min(start.y, e.clientY) + 'px';\n      band.style.width = Math.abs(dx) + 'px';\n      band.style.height = Math.abs(dy) + 'px';\n      return;\n    }\n    if (ours(e)) { frame.style.display = 'none'; target = null; return; }\n    var el = under(e.clientX, e.clientY);\n    if (!el) return;\n    target = el;\n    place(el);\n  }\n\n  // What a press brings after its pointerup — the click, a mouseup —\n  // still the page's once the layer is down, eaten for a moment: a\n  // link or a button clicked to be captured was followed or pressed\n  // as the picture was taken, which looked like no capture at all.\n  var after = ['click', 'dblclick', 'mouseup', 'auxclick', 'contextmenu'];\n\n  function eat(e) {\n    e.preventDefault();\n    e.stopPropagation();\n    e.stopImmediatePropagation();\n  }\n\n  function trail() {\n    after.forEach(function (kind) { window.addEventListener(kind, eat, true); });\n    setTimeout(function () {\n      after.forEach(function (kind) { window.removeEventListener(kind, eat, true); });\n    }, 500);\n  }\n\n  function onUp(e) {\n    if (!live || !start) return;\n    swallow(e);\n    var from = start;\n    start = null;\n    if (dragging) {\n      dragging = false;\n      var r = {\n        left: Math.min(from.x, e.clientX), top: Math.min(from.y, e.clientY),\n        width: Math.abs(e.clientX - from.x), height: Math.abs(e.clientY - from.y)\n      };\n      if (r.width < 4 || r.height < 4) { band.style.display = 'none'; return; }\n      trail();\n      finish(pageChoice('area', r));\n      return;\n    }\n    var el = target || under(e.clientX, e.clientY);\n    if (!el) return;\n    trail();\n    finish(pageChoice('element', el.getBoundingClientRect()));\n  }\n\n  // WebKit took the press for itself — a link or an image dragged a\n  // few points, text selected — and sends no pointerup. A press that\n  // wasn't yet an area is the click it was meant as.\n  function onCancel(e) {\n    if (!live || !start) return;\n    var from = start;\n    start = null;\n    if (dragging) { dragging = false; band.style.display = 'none'; return; }\n    var el = target || under(from.x, from.y);\n    if (!el) return;\n    trail();\n    finish(pageChoice('element', el.getBoundingClientRect()));\n  }\n\n  function onKey(e) {\n    if (!live || e.key !== 'Escape') return;\n    swallow(e);\n    off();\n  }\n\n  // dragstart and selectstart too: a link or an image pressed is\n  // otherwise picked up by WebKit to be dragged, and text selected.\n  var presses = ['mousedown', 'mouseup', 'click', 'dblclick', 'contextmenu', 'touchstart', 'auxclick',\n                 'dragstart', 'selectstart'];\n\n  function listen(add) {\n    var how = add ? 'addEventListener' : 'removeEventListener';\n    window[how]('pointerdown', onDown, true);\n    window[how]('pointermove', onMove, true);\n    window[how]('pointerup', onUp, true);\n    window[how]('pointercancel', onCancel, true);\n    window[how]('keydown', onKey, true);\n    presses.forEach(function (kind) { window[how](kind, swallow, true); });\n  }\n\n  function teardown() {\n    live = false;\n    start = null;\n    dragging = false;\n    target = null;\n    listen(false);\n    document.documentElement.style.cursor = '';\n    if (host && host.parentNode) host.parentNode.removeChild(host);\n    host = null;\n  }\n\n  function finish(choice) {\n    var answer = done;\n    done = null;\n    teardown();\n    if (answer) answer(choice);\n  }\n\n  function off() { finish(null); }\n\n  window.__officeCapture = {\n    on: function (answer, colour) {\n      if (live) finish(null);\n      if (colour) accent = colour;\n      done = answer;\n      live = true;\n      build();\n      document.documentElement.style.cursor = 'crosshair';\n      listen(true);\n    },\n    off: off,\n    // For the bench: the three choices without a pointer.\n    area: function (x, y, w, h) { finish(pageChoice('area', { left: x, top: y, width: w, height: h })); },\n    element: function (x, y) {\n      var el = under(x, y);\n      if (el) finish(pageChoice('element', el.getBoundingClientRect()));\n      else off();\n    },\n    page: function () { finish(pageChoice('page')); },\n    live: function () { return live; }\n  };\n})();";
}

partial class Browser
{
    public void stopSnapping()
    {
        var tab = snapTab;
        snapping = false;
        snapTab = null;
        tab?.built?.evaluateInSearch("window.__officeCapture && window.__officeCapture.off()");
    }
}
