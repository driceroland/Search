using System.Globalization;
using System.Text.Json;

namespace Search.Windows;

internal static class PageScripts
{
    // Keep this no-op rule first so Reader can recognize the sheet across WebView2 worlds.
    internal const string BrowserSheetSelector = "[data-office-browser-sheet]";
    internal const string BrowserSheetMarker = BrowserSheetSelector + " {}";

    internal static string DocumentStart(Preferences prefs, Library library, string privateHost,
        SitePreferences? privateSite, string channel, bool peekWindow = false, bool privateBrowsing = false)
    {
        var siteMap = privateSite is null && privateHost.Length == 0 ? library.Sites :
            privateSite is null ? new Dictionary<string, SitePreferences>() :
            new Dictionary<string, SitePreferences> { [privateHost] = privateSite };
        var options = JsonSerializer.Serialize(new
        {
            channel, reading = prefs.ShowsReading, sites = siteMap.ToDictionary(entry => entry.Key, entry => new
            {
                shield = entry.Value.BlockAds
            }),
            shield = prefs.Shield, paused = prefs.PausedShieldSites, slots = Shield.Cosmetics,
            peek = prefs.PeekLinks, modifier = LinkModifier(prefs.PeekModifier), peekWindow,
            split = !peekWindow && prefs.AltClickSplits,
            globalPrivacyControl = prefs.GlobalPrivacyControl || privateBrowsing
        });
        return StartWithScroll.Replace("__SEARCH_OPTIONS__", options, StringComparison.Ordinal);
    }

    internal static string LinkModifier(LinkPeekKey modifier) => modifier switch
    {
        LinkPeekKey.Alt => "altKey", LinkPeekKey.Control => "ctrlKey", _ => "shiftKey"
    };

    private static readonly string StartWithScroll = Start.Replace("__SEARCH_BROWSER_SHEET__", BrowserSheetMarker, StringComparison.Ordinal)
        .Replace("__SEARCH_KEPT_SCROLL__", KeptScroll.Script, StringComparison.Ordinal)
        .Replace("__SEARCH_READING_PROGRESS__", ReadingProgress, StringComparison.Ordinal)
        .Replace("__SEARCH_POPUP_GESTURE__", PopupGestureRelay.Script, StringComparison.Ordinal);

    private const string ReadingProgress = """
        let stopReading;
        function setReading(enabled) {
          if (config.peekWindow || !!stopReading === enabled) return;
          if (!enabled) { stopReading(); stopReading = null; return; }
          let timer = null, lastReport = -Infinity, previous = -1;
          function measureReading() {
            timer = null;
            const page = document.scrollingElement;
            if (!page) return;
            lastReport = performance.now();
            const extent = page.scrollHeight - page.clientHeight;
            const percent = extent > 0 ? Math.round(100 * Math.max(0, Math.min(1, page.scrollTop / extent))) : 0;
            if (percent === previous) return;
            previous = percent;
            send({ channel: config.channel, kind: 'readingProgress', value: String(percent) });
          }
          function scheduleReading() {
            if (timer !== null) return;
            timer = setTimeout(measureReading, Math.max(0, 100 - (performance.now() - lastReport)));
          }
          const size = new ResizeObserver(scheduleReading);
          const watch = () => {
            if (document.documentElement) size.observe(document.documentElement);
            if (document.body) size.observe(document.body);
            scheduleReading();
          };
          const shown = () => { previous = -1; scheduleReading(); };
          addEventListener('scroll', scheduleReading, { passive: true });
          addEventListener('resize', scheduleReading);
          addEventListener('pageshow', shown);
          if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', watch, { once: true });
          else watch();
          stopReading = () => {
            removeEventListener('scroll', scheduleReading);
            removeEventListener('resize', scheduleReading);
            removeEventListener('pageshow', shown);
            document.removeEventListener('DOMContentLoaded', watch);
            size.disconnect();
            clearTimeout(timer);
          };
        }
        setReading(config.reading);
        """;

    private const string Start = """
        (() => {
          "use strict";
          const config = __SEARCH_OPTIONS__;
          const webDocument = /^https?:$/.test(location.protocol);
          // WebView2 can run document-start scripts before an iframe's URL leaves about:blank.
          if (config.globalPrivacyControl && (webDocument || location.href === 'about:blank')) {
            Object.defineProperty(Navigator.prototype, 'globalPrivacyControl', { get: () => true, configurable: true });
          }
          if (!webDocument || window !== window.top) return;
          const host = location.hostname.toLowerCase();
          __SEARCH_KEPT_SCROLL__
          const site = Object.hasOwn(config.sites, host) ? config.sites[host] : {};
          const sheet = new CSSStyleSheet();
          sheet.insertRule('__SEARCH_BROWSER_SHEET__');
          const hide = selector => {
            try { sheet.insertRule(selector + '{display:none!important}', sheet.cssRules.length); } catch { }
          };
          const cleanHost = host.replace(/^\.+|\.+$/g, '');
          const paused = config.paused.some(s => s === cleanHost || (s.includes('.') && cleanHost.endsWith('.' + s)));
          if (!paused && (site.shield ?? config.shield)) {
            for (const selector of config.slots) hide(selector);
            const matches = domain => host === domain || host.endsWith('.' + domain);
            if (matches('reddit.com')) hide('shreddit-ad-post, shreddit-comments-page-ad, shreddit-sidebar-ad, shreddit-dynamic-ad-link, comment-tree-ad, .promotedlink');
            if (matches('as.com') || matches('elpais.com')) hide('.ad');
            if (matches('theguardian.com')) hide('.top-fronts-banner-ad-container');
            if (matches('independent.co.uk') || matches('the-independent.com')) hide('#billboard-wrapper');
            if (matches('cnn.com')) hide('.ad-slot-header__wrapper');
            if (matches('albumoftheyear.org')) hide('.headerAd, .homePageAdSquare');
            if (matches('soundcloud.com')) hide('.bannerAd');
          }
          document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
          const send = chrome.webview.postMessage.bind(chrome.webview);
          __SEARCH_READING_PROGRESS__
          const postGesture = value => send({channel: config.channel, kind: 'press', value});
          __SEARCH_POPUP_GESTURE__
          const releasePointer = document.exitPointerLock?.bind(document);
          const pointer = () => send({channel:config.channel, kind:'pointer', value: document.pointerLockElement ? 'held' : 'released'});
          document.addEventListener('pointerlockchange', pointer, true);
          addEventListener('click', event => {
            if (!event.isTrusted || event.defaultPrevented || event.button !== 0 || config.peekWindow ||
                event.metaKey || !(event.ctrlKey || event.altKey && !event.shiftKey)) return;
            const link = event.composedPath().find(part => part instanceof HTMLAnchorElement);
            if (!link || link.hasAttribute('download') || !/^https?:/.test(link.href) || link.username || link.password) return;
            event.preventDefault();
            const kind = event.ctrlKey ? (event.shiftKey ? 'frontLink' : 'controlLink') : config.split ? 'splitLink' : 'followLink';
            send({ channel: config.channel, kind, value: link.href });
          });
          let pinMode = 'off';
          const heldMedia = new Set();
          let holding = false;
          function holdMedia(media) {
            if (!(media instanceof HTMLMediaElement) || media.paused) return;
            heldMedia.add(media);
            media.pause();
          }
          document.addEventListener('play', event => { if (holding) holdMedia(event.target); }, true);
          chrome.webview.addEventListener('message', event => {
            if (event.data?.type === 'holdPeek') {
              holding = event.data.hold;
              if (holding) document.querySelectorAll('audio,video').forEach(holdMedia);
              else {
                for (const media of heldMedia) if (media.isConnected) media.play().catch(() => {});
                heldMedia.clear();
              }
            }
            if (event.data?.type === 'searchPinMode') {
              pinMode = event.data.mode;
              config.peekWindow = event.data.peekWindow;
              config.peek = event.data.peek;
              config.modifier = event.data.modifier;
              config.split = event.data.split;
              setReading(!!event.data.reading);
            }
            if (event.data?.type === 'releasePointer' && document.pointerLockElement) releasePointer?.();
          });
          addEventListener('click', event => {
            if (pinMode === 'off' || !event.isTrusted || event.defaultPrevented || event.button !== 0 ||
                event.ctrlKey || event.altKey || event.shiftKey || event.metaKey) return;
            const link = event.composedPath().find(part => part instanceof HTMLAnchorElement || part instanceof HTMLAreaElement);
            if (!link || link.hasAttribute('download') || !/^https?:/.test(link.href) || link.username || link.password) return;
            const target = link.target || document.querySelector('base[target]')?.target || '_self';
            if (!['_self', '_top', '_parent'].includes(target.toLowerCase())) return;
            if (link.href.split('#')[0] === location.href.split('#')[0]) return;
            // Let WebView2 start the link with its original referrer and request. The host
            // ties the first request and any HTTP redirects to this click's navigation ID.
            send({ channel: config.channel, kind: 'pinLink', value: link.href });
          });
          addEventListener('click', event => {
            if (!config.peek || !event.isTrusted || event.defaultPrevented || event.button !== 0 ||
                !event[config.modifier] || event.metaKey || event.ctrlKey && config.modifier !== 'ctrlKey' ||
                config.split && event.altKey && !event.shiftKey && !event.ctrlKey) return;
            const link = event.composedPath().find(part => part instanceof HTMLAnchorElement);
            if (!link || link.hasAttribute('download') || !/^https?:/.test(link.href) || link.username || link.password) return;
            event.preventDefault();
            event.stopImmediatePropagation();
            send({ channel: config.channel, kind: 'peek', value: link.href });
          }, true);
        })()
        """;

    internal static string Reader(Look look, double size) => IconSource.Text("Reader.js")
        .Replace("__SEARCH_READER_LOOK__", look.ToString().ToLowerInvariant(), StringComparison.Ordinal)
        .Replace("18px/1.72", Math.Clamp(size, 12, 32).ToString("0.#", CultureInfo.InvariantCulture) + "px/1.72", StringComparison.Ordinal);
}
