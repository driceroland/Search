namespace Search.Windows;

internal static class LiteLighthouseScript
{
    // Runs once in a WebView2 isolated world. Only booleans and numeric aggregates
    // leave the document. No page text, input values, URLs, or console messages are returned.
    internal const string Collect = """
        (async () => {
          const checks = Object.create(null);
          const navigation = performance.getEntriesByType('navigation')[0];
          const fcp = performance.getEntriesByName('first-contentful-paint', 'paint')[0]?.startTime;
          if (fcp !== undefined) checks.fcp = fcp;
          if (navigation?.responseStart > 0) checks.ttfb = navigation.responseStart;
          if (navigation?.responseStatus > 0) checks.status = navigation.responseStatus < 400;

          const resources = performance.getEntriesByType('resource').slice(0, 2500);
          const bytes = [navigation, ...resources].reduce((sum, entry) =>
            sum + Math.max(entry?.transferSize || 0, entry?.encodedBodySize || 0), 0);
          if (bytes > 0) checks.bytes = bytes;

          const secure = url => url.protocol === 'https:' ||
            (url.protocol === 'http:' && ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname));
          const absolute = raw => {
            try { return new URL(raw, document.baseURI); } catch { return null; }
          };
          const web = url => url?.protocol === 'http:' || url?.protocol === 'https:';
          const language = value => {
            try { return Intl.getCanonicalLocales(value).length === 1; } catch { return false; }
          };
          const root = document.documentElement;
          checks.https = secure(location);
          checks.doctype = document.doctype?.name === 'html' && document.compatMode === 'CSS1Compat';
          checks.charset = document.characterSet.toUpperCase() === 'UTF-8';
          if (location.protocol === 'https:' && resources.length)
            checks['mixed-content'] = resources.every(entry => {
              const url = absolute(entry.name);
              return url?.protocol !== 'http:' || secure(url);
            });
          checks['html-lang'] = language(root?.lang.trim() ?? '');
          checks.title = Boolean(document.title.trim());

          function label(element) {
            if (element.getAttribute('aria-label')?.trim() || element.getAttribute('title')?.trim()) return true;
            return (element.getAttribute('aria-labelledby') ?? '').trim().split(/\s+/).slice(0, 16)
              .some(id => id && document.getElementById(id)?.textContent.trim());
          }
          const contentName = element => Boolean(element.textContent.trim() ||
            element.querySelector('img[alt]:not([alt=""])'));
          function check(id, passed) {
            checks[id] = checks[id] !== false && Boolean(passed);
          }

          const canonicals = new Set();
          let previousHeading = 0, count = 0, viewport;
          const walk = document.createTreeWalker(document, NodeFilter.SHOW_ELEMENT);
          for (let element = walk.nextNode(); element && count < 12000; element = walk.nextNode()) {
            count++;
            if (element.namespaceURI !== 'http://www.w3.org/1999/xhtml') continue;
            const tag = element.localName;
            if (tag === 'img') {
              check('image-alt', element.hasAttribute('alt') || ['presentation', 'none'].includes(element.getAttribute('role')));
              check('image-size', Number(element.getAttribute('width')) > 0 && Number(element.getAttribute('height')) > 0);
            }
            if (tag === 'input' || tag === 'textarea' || tag === 'select') {
              if (!['button', 'submit', 'reset', 'hidden', 'image'].includes(element.type))
                check('input-label', label(element) || Array.from(element.labels ?? []).some(node => node.textContent.trim()));
              if (element.type === 'image') check('button-name', label(element) || element.alt.trim());
              if (element.type === 'password') {
                const action = absolute(element.form?.getAttribute('action') || location.href);
                check('password-form', secure(location) && action && secure(action));
              }
            }
            if (tag === 'button') check('button-name', label(element) || contentName(element));
            if (tag === 'a' && element.hasAttribute('href')) check('link-name', label(element) || contentName(element));
            if (tag === 'iframe') check('iframe-title', element.title.trim());
            if (/^h[1-6]$/.test(tag)) {
              const level = Number(tag[1]);
              check('heading-order', !previousHeading || level <= previousHeading + 1);
              previousHeading = level;
            }
            if (tag === 'meta') {
              const name = element.name.toLowerCase();
              if (name === 'viewport' && viewport === undefined) viewport = element.content.toLowerCase();
              if (name === 'description') checks.description ||= Boolean(element.content.trim());
              if (name === 'robots' || name === 'googlebot') {
                const tokens = element.content.toLowerCase().split(/[\s,]+/);
                check('crawlable', !tokens.some(token => token === 'noindex' || token === 'none'));
              }
            }
            if (tag === 'link') {
              const url = absolute(element.getAttribute('href') || 'about:blank');
              if (element.relList.contains('canonical')) {
                if (web(url)) canonicals.add(url.href);
                check('canonical', web(url) && canonicals.size < 2);
              }
              if (element.relList.contains('alternate') && element.hasAttribute('hreflang')) {
                const code = element.hreflang.trim();
                check('hreflang', web(url) && (code.toLowerCase() === 'x-default' || language(code)));
              }
            }
          }
          checks.dom = count;
          checks.description ??= false;
          checks.crawlable ??= true;
          checks.viewport = /(?:^|,)\s*(width|initial-scale)\s*=/.test(viewport ?? '');
          if (viewport !== undefined) checks.zoomable = !/(?:^|,)\s*(?:user-scalable\s*=\s*(?:no|0)\b|maximum-scale\s*=\s*[01](?:\.\d+)?\s*(?:,|$))/.test(viewport);

          const observed = [];
          let lastPaint, maxShift = 0, sessionShift = 0, firstShift, lastShift, blocking = 0;
          function observe(type, collect) {
            if (!PerformanceObserver.supportedEntryTypes.includes(type)) return false;
            const observer = new PerformanceObserver(list => list.getEntries().forEach(collect));
            observer.observe({ type, buffered: true });
            observed.push([observer, collect]);
            return true;
          }
          observe('largest-contentful-paint', entry => { lastPaint = entry.startTime; });
          const shifts = observe('layout-shift', entry => {
            if (entry.hadRecentInput) return;
            if (lastShift !== undefined && entry.startTime - lastShift < 1000 && entry.startTime - firstShift < 5000) {
              sessionShift += entry.value;
            } else {
              firstShift = entry.startTime;
              sessionShift = entry.value;
            }
            lastShift = entry.startTime;
            maxShift = Math.max(maxShift, sessionShift);
          });
          const end = (navigation?.loadEventEnd || performance.now()) + 5000;
          const tasks = fcp !== undefined && observe('longtask', entry => {
            const from = Math.max(entry.startTime + 50, fcp);
            const to = Math.min(entry.startTime + entry.duration, end);
            blocking += Math.max(0, to - from);
          });
          await new Promise(resolve => setTimeout(resolve, 50));
          for (const [observer, collect] of observed) {
            observer.takeRecords().forEach(collect);
            observer.disconnect();
          }
          if (lastPaint !== undefined) checks.lcp = lastPaint;
          if (shifts) checks.cls = maxShift;
          if (tasks) checks.tbt = blocking;
          return { checks, limited: count === 12000 };
        })()
        """;
}
