// Reading mode heuristic and stylesheet from Search v1.0.30, Sources/Search/Reader.swift.
(() => {
const sheet = ":root{color-scheme:light;--r-ground:#fff;--r-ink:#171717;--r-quiet:#a3a3a3;--r-aside:#555;--r-rule:#e8e8e8;--r-code:#f5f5f5;--r-picture:none}@media (prefers-color-scheme:dark){:root:not([data-office-look=light]){color-scheme:dark;--r-ground:#1c1c1c;--r-ink:#e0e0e0;--r-quiet:#8a8a8a;--r-aside:#a8a8a8;--r-rule:#333;--r-code:#2a2a2a;--r-picture:brightness(.92)}}:root[data-office-look=dark]{color-scheme:dark;--r-ground:#1c1c1c;--r-ink:#e0e0e0;--r-quiet:#8a8a8a;--r-aside:#a8a8a8;--r-rule:#333;--r-code:#2a2a2a;--r-picture:brightness(.92)}html,body{background:var(--r-ground) !important;margin:0 !important;padding:0 !important}#office-reader{max-width:38em;margin:0 auto;padding:72px 24px 160px;font:400 18px/1.72 ui-serif,Georgia,\"Times New Roman\",serif;color:var(--r-ink)}#office-reader h1{font:600 30px/1.24 -apple-system,BlinkMacSystemFont,sans-serif;margin:0 0 8px;letter-spacing:-0.01em}#office-reader .office-from{font:400 12px/1 -apple-system,sans-serif;color:var(--r-quiet);margin:0 0 40px;text-transform:uppercase;letter-spacing:.06em}#office-reader p{margin:0 0 1.35em}#office-reader img,#office-reader video,#office-reader iframe{max-width:100%;height:auto;border-radius:6px;margin:1.6em 0;display:block}#office-reader img{filter:var(--r-picture)}#office-reader iframe{width:100%;aspect-ratio:16/9;height:auto;border:0}#office-reader svg{max-width:100%}#office-reader iframe.office-chart{aspect-ratio:auto}#office-reader figure{margin:1.8em 0}#office-reader figcaption{font:400 13px/1.5 -apple-system,sans-serif;color:var(--r-quiet);margin-top:.6em}#office-reader figcaption > * + *{margin-left:.35em}#office-reader .office-above{font:400 14px/1.55 -apple-system,sans-serif;color:var(--r-aside);margin:0 0 1.6em}#office-reader .office-above ul{padding-left:1.2em}#office-reader .office-above h2{margin:.4em 0}#office-reader a{color:var(--r-ink);text-underline-offset:3px}#office-reader h2,#office-reader h3{font:600 20px/1.3 -apple-system,sans-serif;margin:2em 0 .6em}#office-reader h4,#office-reader h5,#office-reader h6{font:600 16px/1.4 -apple-system,sans-serif;margin:1.8em 0 .5em}#office-reader pre,#office-reader code,#office-reader kbd{font-family:ui-monospace,monospace;font-size:14px}#office-reader pre{background:var(--r-code);padding:14px;border-radius:8px;overflow:auto}#office-reader blockquote{margin:1.6em 0;padding-left:1.2em;border-left:2px solid var(--r-rule);color:var(--r-aside)}#office-reader ul,#office-reader ol{margin:0 0 1.35em;padding-left:1.4em}#office-reader ul{list-style:disc outside}#office-reader ol{list-style:decimal outside}#office-reader li>ul{list-style-type:circle}#office-reader :not(pre)>code{background:var(--r-code);padding:.1em .35em;border-radius:4px}#office-reader li{margin:.3em 0}#office-reader li>ul,#office-reader li>ol{margin-bottom:0}#office-reader hr{border:0;border-top:1px solid var(--r-rule);margin:2.4em 0}#office-reader .office-wide{overflow-x:auto;margin:1.6em 0}#office-reader table{border-collapse:collapse;font:400 15px/1.5 -apple-system,sans-serif}#office-reader th,#office-reader td{border-bottom:1px solid var(--r-rule);padding:8px 12px 8px 0;text-align:left;vertical-align:top}#office-reader th{font-weight:600}#office-reader .office-part{font:600 16px/1.4 -apple-system,sans-serif;margin:1.8em 0 .5em}#office-reader details{margin:0 0 1.35em}#office-reader summary{cursor:pointer}";
const readerLook = "__SEARCH_READER_LOOK__";
function present(wrap, title, from, sheet, anchor) {
  // Light unless reading mode follows the window (`readerLook`, when given).
  var chosen = typeof readerLook === 'string' ? readerLook : 'light';
  if (chosen === 'system') document.documentElement.removeAttribute('data-office-look');
  else document.documentElement.setAttribute('data-office-look', chosen);
  var theirs = document.querySelectorAll('style, link[rel~="stylesheet" i]');
  for (var i = 0; i < theirs.length; i++) {
    if ((theirs[i].id || '').indexOf('office-') !== 0) theirs[i].remove();
  }
  // Constructed sheets share the cascade with style elements. Keep Search's
  // sheets by their CSSOM marker, which is visible from the isolated world.
  if (document.adoptedStyleSheets) {
    document.adoptedStyleSheets = document.adoptedStyleSheets.filter(
      style => style.cssRules[0]?.selectorText === browserSheetSelector);
  }
  document.documentElement.removeAttribute('style');
  document.body.removeAttribute('style');
  var style = document.createElement('style');
  style.id = 'office-reader-sheet';
  const css = sheet + (typeof typography === 'string' ? typography : '');
  try {
    // Applying a constructed sheet works on pages whose style-src policy
    // would block a style element inserted by the browser.
    const readingSheet = new CSSStyleSheet();
    readingSheet.replaceSync(css);
    document.adoptedStyleSheets.push(readingSheet);
  } catch {
    style.textContent = css;
  }
  var top = document.createElement('h1');
  top.textContent = title;
  if (anchor) top.id = anchor;
  var line = document.createElement('p');
  line.className = 'office-from';
  line.textContent = from;
  wrap.id = 'office-reader';
  document.body.replaceChildren();
  (document.head || document.documentElement).appendChild(style);
  wrap.insertBefore(line, wrap.firstChild);
  wrap.insertBefore(top, wrap.firstChild);
  document.body.appendChild(wrap);
  window.scrollTo({left: 0, top: 0, behavior: 'instant'});
}

const surrounding = 'nav, aside, footer, [role="complementary"], [role="navigation"], [role="banner"], ' +
  '#comments, .comments, .comment-section, #disqus_thread';
const paragraphScores = new WeakMap();
function isShown(el) {
  const look = getComputedStyle(el);
  if (!el.getClientRects().length || look.visibility === 'hidden' || look.visibility === 'collapse') return false;
  if (look.overflow !== 'hidden' && look.clip === 'auto' && look.clipPath === 'none') return true;
  const box = el.getBoundingClientRect();
  return box.width > 1 || box.height > 1;
}

function paragraphScore(paragraph) {
  if (paragraphScores.has(paragraph)) return paragraphScores.get(paragraph);
  const inFold = paragraph.closest('details:not([open])');
  let score = [0, 0];
  if (!paragraph.closest(surrounding) && (inFold ? isShown(inFold) : isShown(paragraph))) {
    const text = node => (inFold ? node.textContent : node.innerText ?? node.textContent ?? '').replace(/\s/g, '').length;
    const words = text(paragraph);
    let links = paragraph.closest('a') ? words : 0;
    if (!links) for (const link of paragraph.querySelectorAll('a')) {
      if (inFold || isShown(link)) links += text(link);
    }
    score = [words, Math.min(words, links)];
  }
  paragraphScores.set(paragraph, score);
  return score;
}

function prose(el) {
  let count = 0, letters = 0, linked = 0;
  for (const paragraph of el.querySelectorAll('p')) {
    const [words, links] = paragraphScore(paragraph);
    if (words <= links) continue;
    count++;
    letters += words;
    linked += links;
  }
  // A rail of related links has plenty of text and nothing to read.
  // What tells such a rail from an article is not how many links it
  // holds but how much of it they are: a rail is almost all link, an
  // article that cites its sources a tenth of itself at most. Counting
  // them punished every article with citations, until a stray box of
  // link-free paragraphs outscored the article it sat beside (#757).
  return count >= 2 && letters >= 400 ? letters - linked : 0;
}

function best() {
  var candidates = document.querySelectorAll(
    'article, main, [role="main"], .post, .entry, .article, .content, #content, div, section'
  );
  var top = null, mark = 0;
  for (var i = 0; i < candidates.length; i++) {
    var el = candidates[i];
    if (el.closest(surrounding)) continue;
    var score = prose(el);
    if (!score) continue;
    if (!top) { top = el; mark = score; continue; }
    // Between a box and one it holds, the smaller is taken unless the
    // larger is clearly better, not merely bigger. The box around an
    // article and its comments scores a little above the article, a
    // dozen short comments being text too, and reading mode would
    // bring the comments in. The two sit within a sixth of each other
    // there; a quarter is the margin, and any box further ahead than
    // that is a better one rather than a wider one.
    if (top.contains(el)) {
      if (score * 1.25 > mark) { top = el; mark = score; }
    } else if (el.contains(top)) {
      if (score > mark * 1.25) { top = el; mark = score; }
    } else if (score > mark) {
      top = el; mark = score;
    }
  }
  return top;
}

// Already an article: going back can bring one as it was left.
if (document.getElementById('office-reader') && document.getElementById('office-reader-sheet')) return 'read';

// An optional publication from the same origin. Search passes the output
// of Markdown.Page as data in an isolated WebView2 world. A raw Markdown
// response may already have been rendered by Search's document preview.
if (typeof readerTwin === 'object' && readerTwin) {
  const article = document.createElement('div');
  let anchor;
  if (readerTwin.preview) {
    const main = document.querySelector('body > main');
    if (!main) return 'none';
    for (const child of main.childNodes) article.append(child.cloneNode(true));
    const first = article.querySelector('h1');
    if (first?.textContent.trim() === readerTwin.title) {
      anchor = first.id;
      first.remove();
    }
  } else {
    const template = document.createElement('template');
    template.innerHTML = readerTwin.html;
    // A Markdown image must not make the article probe contact other sites.
    // Preserve the alternative text as a link the reader can choose to open.
    for (const picture of template.content.querySelectorAll('img')) {
      try {
        const url = new URL(picture.getAttribute('src'), location.href);
        if (url.username || url.password || !/^https?:$/.test(url.protocol)) { picture.remove(); continue; }
        if (url.origin !== location.origin) {
          const link = document.createElement('a');
          link.href = url.href;
          link.textContent = picture.alt || url.host;
          link.rel = 'noreferrer';
          picture.replaceWith(link);
        }
      } catch { picture.remove(); }
    }
    article.append(template.content);
  }
  present(article, readerTwin.title, readerTwin.from, sheet, anchor);
  return 'read';
}

var article = best();
if (!article) return 'none';

// The photo an article opens with isn't always in it: the FT keeps its
// own in a topper beside the <article>. So the first large picture
// before the text comes too, looked for no more than four boxes out,
// and never in a menu, a rail or a footer.
var lead = null;
for (var up = article.parentElement, depth = 0;
     up && up !== document.body && depth < 4 && !lead;
     up = up.parentElement, depth++) {
  var shown = up.querySelectorAll('figure, picture');
  for (var l = 0; l < shown.length && !lead; l++) {
    var face = shown[l].querySelector('img');
    // Before the text, and not around it.
    if (face && article.compareDocumentPosition(shown[l]) === Node.DOCUMENT_POSITION_PRECEDING &&
        !shown[l].closest(surrounding) && isShown(face) &&
        face.getBoundingClientRect().width >= 400) lead = shown[l];
  }
}

// Bloomberg keeps an article's byline, its takeaways and the video it
// opens with between the headline and the text, outside the part with
// the most prose. Such parts of its head come along, in the page's
// order: those drawn on the page, and never one from a menu, a rail or
// a footer. Class names are matched in part and whatever their case,
// as sites build them (BasicByline_byline__VTyoS); a subheading is an
// h2.
const headings = [...document.querySelectorAll('h1')].filter(el => !el.closest(surrounding) && isShown(el));
const heading = headings[0];
var above = [];
if (heading) {
  var found = document.querySelectorAll(
    '[class*="byline" i],[class*="takeaways" i],[class*="lede" i],h2'
  );
  for (var a = 0; a < found.length; a++) {
    var part = found[a];
    if (part.contains(article) || article.contains(part) ||
        above.some(function (o) { return o.contains(part); })) continue;
    if (!(heading.compareDocumentPosition(part) & Node.DOCUMENT_POSITION_FOLLOWING)) continue;
    if (!(article.compareDocumentPosition(part) & Node.DOCUMENT_POSITION_PRECEDING)) continue;
    if (part.closest(surrounding) || !isShown(part)) continue;
    above.push(part);
  }
}

const title = (headings.find(el => article.contains(el)) || heading)?.innerText.trim() || document.title;
const template = document.createElement('template');
const wrap = template.content.ownerDocument.createElement('div');
const intrinsic = /^(SOURCE|TRACK|PARAM|AREA|BR|WBR)$/;
const lazyImage = ['data-src', 'data-original', 'data-lazy-src', 'data-lazy',
  'data-full-src', 'data-hi-res-src', 'data-image', 'data-echo'];

// Measure the source and edit the copy. A detached template keeps new media
// out of the live document until the article is ready.
function copyOf(root) {
  const copy = template.content.ownerDocument.importNode(root, true);
  const originals = [root, ...root.querySelectorAll('*')];
  const copied = [copy, ...copy.querySelectorAll('*')];
  for (let i = 0; i < originals.length; i++) {
    const original = originals[i], element = copied[i];
    const folded = original.closest('details:not([open])');
    if (i && !original.parentElement.closest('svg') && !intrinsic.test(original.tagName) &&
        !(folded && folded !== original) && !isShown(original)) {
      // Display-contents elements have no box of their own.
      if (getComputedStyle(original).display !== 'contents') { element.remove(); continue; }
    }
    element.removeAttribute('style');
    for (const name of element.getAttributeNames()) {
      if (name.startsWith('on')) element.removeAttribute(name);
    }
    if (original.tagName === 'IMG') {
      // Retain the selected picture across the change in column width. Use
      // lazy data when the browser only had a placeholder to display.
      const selected = original.currentSrc;
      const lazy = lazyImage.map(name => original.getAttribute(name)).find(Boolean);
      if (selected && !selected.startsWith('data:image') && original.naturalWidth > 2) {
        element.setAttribute('src', selected);
        element.removeAttribute('srcset');
        element.removeAttribute('sizes');
        if (element.parentElement?.tagName === 'PICTURE') {
          for (const source of element.parentElement.querySelectorAll('source')) source.remove();
        }
      } else {
        if (lazy) element.setAttribute('src', lazy);
        const srcset = original.getAttribute('data-srcset');
        if (srcset && !element.hasAttribute('srcset')) element.setAttribute('srcset', srcset);
      }
      element.setAttribute('loading', 'eager');
    } else if (original.tagName === 'IFRAME') {
      element.setAttribute('data-office-height', Math.round(original.getBoundingClientRect().height));
    } else if (original.localName === 'svg' && !original.parentElement.closest('svg')) {
      const drawn = original.getBoundingClientRect();
      if (drawn.width && drawn.height) {
        element.setAttribute('width', Math.round(drawn.width));
        element.setAttribute('height', Math.round(drawn.height));
      }
    }
  }
  return copy;
}

for (const part of above) {
  const copy = copyOf(part);
  copy.classList.add('office-above');
  wrap.append(copy);
}
if (lead) {
  const opening = copyOf(lead);
  for (const part of [opening, ...opening.querySelectorAll('[class]')]) part.removeAttribute('class');
  wrap.append(opening);
}
const content = copyOf(article);
while (content.firstChild) wrap.append(content.firstChild);

// A picture in a button, a click to see it larger, is the picture:
// Bloomberg puts every photo in one. The button goes and what it holds
// stays.
var pressed = wrap.querySelectorAll('button');
for (var b = 0; b < pressed.length; b++) {
  if (!pressed[b].querySelector('img, picture, video')) continue;
  while (pressed[b].firstChild) pressed[b].parentNode.insertBefore(pressed[b].firstChild, pressed[b]);
  pressed[b].remove();
}

// What was arranged around the words rather than being part of them.
// Not header: an article's opening image lives there as often as not.
// A video.js player's controls, title bar and read-outs go too; the
// video stays.
var clutter = wrap.querySelectorAll(
  'script,style,link[rel~="stylesheet" i],template,noscript,form,button,input,select,textarea,' +
  '[aria-hidden="true"], .video-js > [class*="vjs-"]:not(video), ' + surrounding
);
for (var c = 0; c < clutter.length; c++) clutter[c].remove();

// So does a box inviting you to a newsletter, which Bloomberg sets in
// the middle of the text. Only a short one: a newsletter's own page
// may keep its whole text in a box named the same.
var invites = wrap.querySelectorAll('[class*="newsletter" i]');
for (var n = 0; n < invites.length; n++) {
  if (invites[n].querySelectorAll('p').length < 3) invites[n].remove();
}

// Embedded video is part of the article, and so is a chart or a map
// from one of the chart makers a newsroom puts in it, at the height it
// had. Any other frame is not: an advertisement, a widget.
var players = /youtube|youtu\.be|vimeo|dailymotion|loom\.com|streamable|wistia|ted\.com/i;
var charts = /flourish|flo\.uri\.sh|datawrapper|dwcdn\.net|infogram|tableau|ig\.ft\.com|google\.com\/maps/i;
var frames = wrap.querySelectorAll('iframe');
function urlFor(value) {
  try { return value ? new URL(value, document.baseURI).href : ''; }
  catch { return ''; }
}
for (var f = 0; f < frames.length; f++) {
  const src = frames[f].getAttribute('src');
  const lazy = frames[f].getAttribute('data-src');
  const where = urlFor((!src || src === 'about:blank') && lazy ? lazy : src);
  if (!/^(https?:\/\/|about:blank#)/.test(where)) { frames[f].remove(); continue; }
  frames[f].removeAttribute('srcdoc');
  if (players.test(where)) {
    frames[f].setAttribute('src', where);
    frames[f].removeAttribute('height');
    frames[f].removeAttribute('width');
  } else if (where && charts.test(where)) {
    var tall = +frames[f].getAttribute('data-office-height');
    frames[f].setAttribute('src', where);
    frames[f].setAttribute('style', 'height:' + (tall > 60 ? tall : 420) + 'px');
    frames[f].className = 'office-chart';
  } else {
    frames[f].remove();
  }
}

// A video's poster, which its player also shows as a picture beside it:
// once is enough.
var videos = wrap.querySelectorAll('video'), posters = [];
for (var v = 0; v < videos.length; v++) {
  const poster = urlFor(videos[v].getAttribute('poster'));
  if (poster) posters.push(poster);
}
var stills = wrap.querySelectorAll('img');
for (var t = 0; t < stills.length; t++) {
  if (posters.includes(urlFor(stills[t].getAttribute('src'))) && !stills[t].closest('video')) stills[t].remove();
}

// A video its player fed from the page itself, through a blob: address,
// has nothing to play once that player is gone. It plays from the plain
// stream it names beside that, which WebKit plays on its own, with
// controls and never by itself, and fetches nothing of until play is
// pressed; with none, it is its poster; with no poster, it goes.
for (var q = 0; q < videos.length; q++) {
  var video = videos[q], fed = /^blob:/.test(video.getAttribute('src') || ''), plain = '';
  video.setAttribute('preload', 'none');
  video.setAttribute('controls', '');
  video.setAttribute('playsinline', '');
  video.removeAttribute('autoplay');
  var named = video.querySelectorAll('source');
  for (var m = 0; m < named.length; m++) {
    const stream = urlFor(named[m].getAttribute('src'));
    if (/^blob:/.test(stream)) fed = true;
    else if (!plain && /^https?:/.test(stream)) plain = stream;
  }
  if (!fed) continue;
  if (plain) {
    for (var r = 0; r < named.length; r++) named[r].remove();
    video.setAttribute('src', plain);
    // Out of the player's box, which the page's stylesheet still sizes
    // for the player.
    var player = video.parentNode.closest('.video-js');
    if (player) player.parentNode.replaceChild(video, player);
  } else if (video.hasAttribute('poster')) {
    var still = wrap.ownerDocument.createElement('img');
    still.setAttribute('src', video.getAttribute('poster'));
    video.parentNode.replaceChild(still, video);
  } else {
    video.remove();
  }
}

// A picture with nothing behind it is a broken icon, which is worse than
// no picture at all.
var kept = wrap.querySelectorAll('img');
for (var g = 0; g < kept.length; g++) {
  var src = kept[g].getAttribute('src') || '';
  if ((!src || src.indexOf('data:image') === 0) && !kept[g].getAttribute('srcset') &&
      !kept[g].closest('picture')?.querySelector('source[srcset]')) kept[g].remove();
}

// A box whose content went (the figure a frame sat in, the one a
// picture with nothing behind it left) goes too, rather than stay as
// an empty band.
var boxes = wrap.querySelectorAll('figure, picture, div, section, p');
for (var e = boxes.length - 1; e >= 0; e--) {
  if (!boxes[e].textContent.trim() &&
      !boxes[e].querySelector('img, video, audio, iframe, svg, canvas, table')) boxes[e].remove();
}

// The article's own heading goes when it only says the title again,
// which the reader puts on top.
var own = wrap.querySelector('h1');
const headline = text => text.replace(/\s+/g, ' ').trim().toLowerCase();
let anchor = heading && headline(heading.innerText) === headline(title) ? heading.id : '';
if (own && headline(own.textContent) === headline(title)) {
  anchor = own.id || anchor;
  own.remove();
}

present(wrap, title, location.host.replace(/^www\./, ''), sheet, anchor);
return 'read';
})()
