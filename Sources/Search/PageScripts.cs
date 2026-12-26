using System.Globalization;
using System.Text.Json;

namespace Search.Windows;

internal static class PageScripts
{
    internal static string DocumentStart(Preferences prefs, Library library, string privateHost,
        SitePreferences? privateSite, string channel, bool peekWindow = false)
    {
        var siteMap = privateSite is null && privateHost.Length == 0 ? library.Sites :
            privateSite is null ? new Dictionary<string, SitePreferences>() :
            new Dictionary<string, SitePreferences> { [privateHost] = privateSite };
        var options = JsonSerializer.Serialize(new
        {
            channel, sites = siteMap.ToDictionary(entry => entry.Key, entry => new
            {
                shield = entry.Value.BlockAds, dark = entry.Value.Darken, hidden = entry.Value.Hidden, css = entry.Value.Css
            }),
            shield = prefs.Shield, paused = prefs.PausedShieldSites, slots = Shield.Cosmetics,
            dark = prefs.DarkenPages && Design.IsDark(prefs.Look),
            peek = prefs.PeekLinks, modifier = LinkModifier(prefs.PeekModifier), peekWindow,
            split = !peekWindow && prefs.AltClickSplits,
            globalPrivacyControl = prefs.GlobalPrivacyControl
        });
        return StartWithScroll.Replace("__SEARCH_OPTIONS__", options, StringComparison.Ordinal);
    }

    internal static string LinkModifier(LinkPeekKey modifier) => modifier switch
    {
        LinkPeekKey.Alt => "altKey", LinkPeekKey.Control => "ctrlKey", _ => "shiftKey"
    };

    private static readonly string StartWithScroll = Start.Replace("__SEARCH_KEPT_SCROLL__", KeptScroll.Script, StringComparison.Ordinal)
        .Replace("__SEARCH_POPUP_GESTURE__", PopupGestureRelay.Script, StringComparison.Ordinal);

    private const string Start = """
        (() => {
          "use strict";
          if (!/^https?:$/.test(location.protocol)) return;
          const config = __SEARCH_OPTIONS__;
          const host = location.hostname.toLowerCase();
          if (config.globalPrivacyControl) {
            Object.defineProperty(Navigator.prototype, 'globalPrivacyControl', { get: () => true, configurable: true });
          }
          if (window !== window.top) return;
          __SEARCH_KEPT_SCROLL__
          const site = Object.hasOwn(config.sites, host) ? config.sites[host] : {};
          const sheet = new CSSStyleSheet();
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
          for (const selector of site.hidden ?? []) hide(selector);
          if ((site.dark ?? config.dark) && matchMedia('(prefers-color-scheme: dark)').matches) {
            const darken = () => {
              const sample = [document.body, document.documentElement].find(el => el &&
                !['rgba(0, 0, 0, 0)', 'transparent'].includes(getComputedStyle(el).backgroundColor));
              const color = (sample && getComputedStyle(sample).backgroundColor.match(/[\d.]+/g)) || [255, 255, 255];
              if (Number(color[0]) + Number(color[1]) + Number(color[2]) < 440) return;
              sheet.insertRule('html{background:white!important;filter:invert(.88) hue-rotate(180deg)!important}');
              sheet.insertRule('img,video,canvas,iframe,svg{filter:invert(1) hue-rotate(180deg)!important}');
            };
            addEventListener('DOMContentLoaded', darken, { once: true });
          }
          document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
          if (site.css) {
            const custom = new CSSStyleSheet();
            try {
              custom.replaceSync(site.css);
              document.adoptedStyleSheets = [...document.adoptedStyleSheets, custom];
            } catch { }
          }
          const send = chrome.webview.postMessage.bind(chrome.webview);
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
            }
            if (event.data?.type === 'releasePointer' && document.pointerLockElement) releasePointer?.();
          });
          addEventListener('click', event => {
            if (pinMode === 'off' || !event.isTrusted || event.defaultPrevented || event.button !== 0 ||
                event.ctrlKey || event.altKey || event.shiftKey || event.metaKey) return;
            const link = event.composedPath().find(part => part instanceof HTMLAnchorElement);
            if (!link || link.hasAttribute('download') || !/^https?:/.test(link.href) ||
                link.username || link.password || !['', '_self', '_top', '_parent'].includes(link.target.toLowerCase())) return;
            if (pinMode === 'peek' && link.hostname === location.hostname) return;
            if (link.href.split('#')[0] === location.href.split('#')[0]) return;
            event.preventDefault();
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

    internal static string Picker(string channel) => PickerScript.Replace("__SEARCH_CHANNEL__", JsonSerializer.Serialize(channel), StringComparison.Ordinal);

    private const string PickerScript = """
        (() => {
          if (typeof window.__searchStopPicker === 'function') { window.__searchStopPicker(); return; }
          const cue = new CSSStyleSheet();
          cue.replaceSync('html,body,body *{cursor:crosshair!important} [data-search-picker]{outline:2px solid #68aaff!important;outline-offset:-2px!important}');
          document.adoptedStyleSheets = [...document.adoptedStyleSheets, cue];
          let current;
          function hover(event) {
            current?.removeAttribute('data-search-picker');
            current = event.target instanceof Element ? event.target : null;
            current?.setAttribute('data-search-picker', '');
          }
          function stop() {
            current?.removeAttribute('data-search-picker');
            document.adoptedStyleSheets = document.adoptedStyleSheets.filter(item => item !== cue);
            removeEventListener('pointerover', hover, true);
            removeEventListener('click', choose, true);
            removeEventListener('keydown', key, true);
            delete window.__searchStopPicker;
          }
          function key(event) {
            if (event.key === 'Escape') { event.preventDefault(); stop(); }
          }
          function choose(event) {
            if (!event.isTrusted || !(event.target instanceof Element) || [document.body,document.documentElement].includes(event.target)) return;
            event.preventDefault();
            event.stopImmediatePropagation();
            const parts = [];
            for (let el = event.target; el && el !== document.body; el = el.parentElement) {
              if (el.id && document.querySelectorAll('#' + CSS.escape(el.id)).length === 1) {
                parts.unshift('#' + CSS.escape(el.id)); break;
              }
              const tag = CSS.escape(el.localName);
              const similar = Array.from(el.parentElement?.children ?? []).filter(child => child.localName === el.localName);
              parts.unshift(tag + (similar.length > 1 ? ':nth-of-type(' + (similar.indexOf(el) + 1) + ')' : ''));
            }
            const value = parts.join(' > ');
            stop();
            if (value) chrome.webview.postMessage({channel: __SEARCH_CHANNEL__, kind: 'hide', value});
          }
          window.__searchStopPicker = stop;
          addEventListener('pointerover', hover, true);
          addEventListener('click', choose, true);
          addEventListener('keydown', key, true);
        })()
        """;

    internal static string HideNow(string selector) => """
        (() => {
          const sheet = new CSSStyleSheet();
          try { sheet.insertRule(__SELECTOR__ + '{display:none!important}'); }
          catch { return false; }
          document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
          return true;
        })()
        """.Replace("__SELECTOR__", JsonSerializer.Serialize(selector), StringComparison.Ordinal);

    internal const string PictureInPicture = """
        (async () => {
          if (document.pictureInPictureElement) { await document.exitPictureInPicture(); return true; }
          const video = [...document.querySelectorAll('video')]
            .filter(video => video.readyState && !video.disablePictureInPicture)
            .sort((a,b) => Number(a.paused) - Number(b.paused) || b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight)[0];
          if (!video || !document.pictureInPictureEnabled) return false;
          try { await video.requestPictureInPicture(); return true; } catch { return false; }
        })()
        """;

    internal static string Reader(Look look, double size) => IconSource.Text("Reader.js")
        .Replace("__SEARCH_READER_LOOK__", look.ToString().ToLowerInvariant(), StringComparison.Ordinal)
        .Replace("18px/1.72", Math.Clamp(size, 12, 32).ToString("0.#", CultureInfo.InvariantCulture) + "px/1.72", StringComparison.Ordinal);
}
