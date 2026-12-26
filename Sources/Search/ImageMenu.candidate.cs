// Generated from Sources/Search/ImageMenu.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class ImageRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeImages";

    public WKFrameInfo? frame;

    public static readonly string watch = "(function () {\n  if (window.__officeImages) return;\n  window.__officeImages = true;\n  // A right-click on a picture: what this script makes of it, for the\n  // listeners below and for the probe (picture_link_menu.py), in\n  // Search's world only. Nothing when it isn't one worth a menu.\n  function decide(e) {\n    var el = e.target;\n    while (el && el.tagName !== 'IMG') el = el.parentElement;\n    if (!el) return null;\n    // Only an address this menu will act on takes WebKit's own menu\n    // away; any other scheme keeps it, rather than getting nothing.\n    var src = el.currentSrc && el.naturalWidth >= 2 && /^(https?|data|blob):/i.test(el.currentSrc) ? el.currentSrc : '';\n    return { src: src, linked: linked(e), keep: !!window.__officeImagesKeep };\n  }\n  Object.defineProperty(window, '__officeImagesDecide', { value: decide });\n  // While a right-click goes through the page's listeners: whatever they\n  // change on it. A page that keeps WebKit's menu away to put up its\n  // own — Google Drive's over a file's preview (#1965) — changes it,\n  // and keeps its menu; one that only keeps the right-click from its\n  // pictures changes nothing, and gets this app's picture menu.\n  function watchPage() {\n    var seen = new MutationObserver(function () {});\n    seen.observe(document, { childList: true, subtree: true, attributes: true, characterData: true });\n    return seen;\n  }\n  function standsIn(e, seen) {\n    var answered = seen.takeRecords().length > 0;\n    seen.disconnect();\n    return e.defaultPrevented && !answered;\n  }\n  Object.defineProperty(window, '__officeImagesWatchPage', { value: watchPage });\n  Object.defineProperty(window, '__officeImagesStandsIn', { value: standsIn });\n  document.addEventListener('contextmenu', function (e) {\n    // A right-click of yours only: a page can dispatch one itself, and\n    // would open this menu whenever it liked — under your next click.\n    if (!e.isTrusted) return;\n    var said = decide(e);\n    if (!said) return;\n    // WebKit's own menu only steps aside when there is a way to ask for\n    // this one — otherwise a right-click shows nothing at all.\n    var relay = window.webkit && webkit.messageHandlers && webkit.messageHandlers.officeImages;\n    if (!relay) return;\n    // WebKit's own menu comes up, told which picture it is over: its\n    // own hit test, not this script's, says whether that picture is\n    // also a link (idea 1208). The event's path can't see a link inside\n    // a closed shadow root, and a picture there lost Open Link in New\n    // Tab to this app's picture menu. A picture that isn't a link has\n    // its menu made this app's there (PageView.willOpenMenu); one that\n    // is keeps WebKit's, with Copy Image and Download Image told which\n    // picture they are for, to be this app's. So does every picture\n    // while an extension may have right-click items (see keepMenu).\n    relay.postMessage({ src: said.src, kept: true, keep: said.keep });\n    // A page that keeps its own right-click from its pictures leaves\n    // WebKit's menu out: this app's picture menu then comes up itself,\n    // as it always did, after the page's own listeners have had their\n    // say. Never over a link, which WebKit's menu would have offered,\n    // and never over a menu of the page's own (standsIn).\n    if (said.src && !said.linked && !said.keep) {\n      var seen = watchPage();\n      window.addEventListener('contextmenu', function late(e2) {\n        if (e2 === e && standsIn(e, seen)) relay.postMessage({ src: said.src });\n      }, { once: true });\n      // A page that stopped the event short of the window: no menu of\n      // this app's, and nothing left watching.\n      setTimeout(function () { seen.disconnect(); }, 0);\n    }\n  }, true);\n  // As the middle button finds a link (MiddleRelay): on the path, so one\n  // in a shadow root counts, and an <area> or an SVG <a> too.\n  function linked(e) {\n    var path = e.composedPath();\n    for (var i = 0; i < path.length; i++) {\n      var tag = path[i].tagName ? path[i].tagName.toLowerCase() : '';\n      if ((tag === 'a' || tag === 'area') && path[i].hasAttribute('href')) return true;\n    }\n    return false;\n  }\n})();";

    public static readonly string keepMenu = "window.__officeImagesKeep = true;";
}

internal static class PictureMenu
{
    public static readonly HashSet<string> linkItems = new[] { "WKMenuItemIdentifierOpenLink", "WKMenuItemIdentifierOpenLinkInNewWindow", "WKMenuItemIdentifierDownloadLinkedFile", "WKMenuItemIdentifierCopyLink" };

    public static readonly HashSet<string> pictureItems = new[] { "WKMenuItemIdentifierOpenImageInNewWindow", "WKMenuItemIdentifierDownloadImage", "WKMenuItemIdentifierCopyImage" };

    public static bool replaces(List<string> identifiers, bool keep)
    {
        return (((!keep) && identifiers.contains(where: pictureItems.contains)) && (!identifiers.contains)(where: linkItems.contains));
    }

    public static readonly TimeInterval fresh = 1;
}

partial class Browser
{
    public static URLSession fetcher(WKWebsiteDataStore like)
    {
        var place = BrowserProxy.shared.place(of: like);
        return ProxyNetwork.kept("copy-image", @for: (place?.profile ?? Profile.personalID), @private: (place?.inPrivate ?? false), () => { var configuration = URLSessionConfiguration.ephemeral; configuration.httpCookieStorage = null; configuration.httpShouldSetCookies = false; configuration.urlCache = null; configuration.urlCredentialStorage = null; configuration.timeoutIntervalForRequest = 30; ProxyNetwork.stamp(configuration, like: like); return new URLSession(configuration: configuration); });
    }

    private static readonly long largestImage = 50_000_000;

    private static readonly long mostPixels = 100_000_000;
}

private sealed class ImageMenuItem : NSMenuItem
{
    private readonly Action act;

    private void run()
    {
        act();
    }
}
