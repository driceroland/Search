# Request blocking for full uBlock Origin

Settings › Extensions › **Request blocking**. Off by default per profile, and shown only when a Manifest V2 build of uBlock Origin is installed (for example, an unpacked Chromium build from a trusted source; Search checks the manifest's name and shape). Implementation lives in `Sources/Search/ExtensionRequestBlocking.swift`.

## Overview

WebKit delivers `webRequest.onBeforeRequest` events to Manifest V2 extensions, but ignores blocking or redirect return values (`Extensions.blocking`). Web Inspector's `Network` request interception can hold a page's requests before they leave the browser. When the switch is on, each regular tab's page is paired with a hidden inspector whose `Main.html` document is stopped before Web Inspector loads (`quiet`), leaving only a minimal protocol client (`client`) that speaks `Target`, `Network`, and `Page` over `InspectorFrontendHost`. All armed tabs in a profile share one hardened inspector `WKProcessPool` (`usesSingleWebProcess = true`, JIT and page/process caches disabled), collapsing per-tab inspector processes into a single ~16 MB WebContent process per profile:

| Listener verdict | Action taken |
| --- | --- |
| `cancel: true` | Request is cancelled via `Network.interceptRequestWithError`. |
| Same URL with modified query (`$removeparam`), `GET` or `HEAD` | Request continues with `Network.interceptWithRequest` using the original URL with only the query replaced. |
| Redirect to one of the extension's own `webkit-extension://` resources (e.g. `noop.js`) | Request is cancelled (the stand-in resource is not served). |
| Any other redirect target | Request continues unchanged (never replayed to another origin or path). |
| `cancel: true` alongside `tabs.update` to the extension's blocked page | Held requests on the outgoing `WKWebView` are cancelled first (`drop`) so they do not escape as the tab swaps. |

Credentials in a URL (`https://user:pass@…`) are stripped before asking the extension, and such requests may only be cancelled (never rewritten).

## Scope & Limitations

Requests sent as normal without interception:

- Private tabs, small windows and Peek, and any tab with Web Inspector or a developer tools package open (a page supports one inspector; opening either yields immediately).
- Subframe requests, workers, and WebSockets.
- Later hops of a same-site redirect (a cross-site redirect starts in a new process and is asked about there).
- Requests handled by a service worker once it intercepts for the page (the initial document navigation is still asked about; subresources are not).
- Unload/navigation beacons sent as a page is leaving for another site or closing (`pagehide`), since WebKit detaches the outgoing page's target messaging; `leave` releases held interception once in-flight questions finish.
- Popup tabs opened by page scripts until reloaded.
- Response headers and bodies.

Behavioral side effects for allowed requests:

- `<a ping>` requests are ended by WebKit when held.
- A beacon sent in the exact same instant a click handler starts a cross-site navigation can be dropped when WebKit tears down the outgoing page (beacons sent slightly earlier complete normally).

Tabs already open when the switch is turned on (or when uBlock Origin reloads or its background process terminates) are armed on their next load.

## Design Guarantees (#2496 Terms)

| Requirement | Implementation | Verification |
| --- | --- | --- |
| Off by default | `Extensions.blockingID` is `nil` per profile until explicitly enabled. | `Tests/extension_blocking_off.py` |
| Zero cost while off | `prepare` reads the static `chosen` set and returns synchronously; `revive` reads `orphans` and answers synchronously; no inspector is connected, no message handler or timer is created, and `PageView` stores no new property. | `ExtensionRequestBlockingTests.testOffALoadGoesOnAtOnceAndNothingIsMade`, `testOffANavigationIsAnsweredAtOnce`, `Tests/extension_blocking_off.py` |
| Main frame of regular tabs only | `choice(for:)` rejects private tabs; `client` immediately passes non-main-frame requests based on WebKit's `Page.getResourceTree` frame ID. | `Tests/extension_blocking_lifecycle.py` |
| Fails open | 2 s arming limit; 1 s per-request answer limit; 256 in-flight waiting request cap per tab; 3 consecutive timeouts pause asking for 30 s (`rest`) without disarming; O(1) 2 s rotating heartbeat per inspector process (`watch`) closes a stalled process within ~4–5 s; coalesced crash/stall self-healing re-arms affected tabs on a fresh pool (up to 3 waves in 60 s before tripping the circuit breaker). | `Tests/extension_blocking_lifecycle.py` |

While off, only two passive hooks exist: the Manifest V2 background shim records blocking `onBeforeRequest` listeners at registration time (so toggling the switch on requires no extension reload) and invokes them through a wrapper that checks an empty map; and Search's lifecycle call sites (`Tab`, `Browser`, `Dialogs`, `Inspector`, `DevToolsPackages`) check an empty static set or table count and return immediately.

Lifecycle and edge-case design notes:

- **Cross-site navigation & provisional targets:** `Target.setPauseOnStart` pauses provisional pages so `Network.enable` and `Network.addInterception` land before `Target.resume`.
- **COOP process handoff:** Responses requesting a separate browsing context (`Cross-Origin-Opener-Policy`, e.g., YouTube) move the in-flight load to a new provisional process using the original navigation URL. While an allowed or rewritten document is in flight (with a 5 s post-end grace window, or a one-shot 500 ms grace window for rewritten URLs), the incoming provisional page installs an exclusion pattern (`except`) so WebKit takes over the existing response rather than restarting the request in a loop.
- **Process crash recovery:** When a content process ends (`Dialogs.pageProcessEnded` / `Tab.recoverFromCrash`), WebKit refuses to close the dead page's inspector until a new process exists (`orphans` / `reclaimed`). `Browser`'s `decidePolicyFor` routes only those views through `ExtensionRequestBlocking.revive` before the replacement navigation leaves, covering foreground, background-on-select, and background-reloaded tabs.
- **Back/Forward cache:** `arm` treats WebKit's `"already enabled"` / `"already exists"` errors idempotently (`had`) so pages restored from BFCache stay armed.
- **Response-buffer eviction:** WebKit buffers up to 200 MB of response payloads per inspected page; past 32 MB (`keeps`), `client` cycles `Network.disable` + `arm` at a quiet moment (`empty`) to drop buffered responses.
- **Preload repair:** WebKit fails `<link rel="preload">` on intercepted pages; a 6-line `Page.setBootstrapScript` (`mend`) converts those preload errors to `load` events so dependent stylesheets still load and get checked.
- **Shared inspector process:** All armed tabs in a profile share one hardened `WKProcessPool` (`_WKProcessPoolConfiguration` with `usesSingleWebProcess = true`, `JITEnabled = false`, page/process caches disabled), supplied via `_webView:configurationForLocalInspector:` only during `ExtensionRequestBlocking.connect()`. If these configuration selectors are absent at runtime (`canShareProcess == false`), blocking falls back cleanly to per-tab inspectors.
- **Self-healing & circuit breaker:** When the shared inspector process crashes (`keepAwake`) or stalls (`watch`), pending requests fail open immediately, the dead pool is discarded, and affected tabs are coalesced (100 ms) and re-armed onto a fresh shared process without reloading. More than 3 crash waves within 60 s trips the circuit breaker until toggled off/on.
- **DevTools handoff:** Opening Web Inspector (`Inspector.swift`, `PageView.inspectFromPage`, or `InspectorFrontendAPI.dispatch('setIsVisible', true)` via `handOver`) or a developer tools package (`DevToolsPackages.swift`) calls `yield`, disconnecting our hidden inspector and evicting its cached `WKInspectorViewController` (`evictFrontend` / `_webView:willCloseLocalInspector:`) so user DevTools always launches isolated in WebKit's default full-JIT pool, other armed tabs stay armed, and closing Web Inspector rejoins the shared pool even within 60 s.

## Test Suites

Build and run the unit tests and all three end-to-end Python suites (each Python suite launches a hidden `build/Search.app` in an isolated `SEARCH_PROBE` world against a local HTTP server):

```sh
SEARCH_SIGN_IDENTITY=- ./build.sh debug
swift test --filter 'ExtensionRequestBlockingTests|ExtensionLimitsTests|SettingsIndexTests'
python3 Tests/extension_blocking_off.py
python3 Tests/extension_blocking_lifecycle.py
python3 Tests/extension_full_ublock.py ../uBlock/dist/build/uBlock0.chromium
```

`extension_full_ublock.py` expects an unpacked Chromium build of `gorhill/uBlock` (verified against commit `7985217429bf342630c118c41bd30d40f79b67e9`). Setting `SEARCH_TEST_HTTPS=1` adds live HTTPS checks against `https://example.com/`.

## Measured Cost While On

Measured against a local HTTP server using the same build with the switch off vs on (median of three runs each):

| Metric | Off | On |
| --- | --- | --- |
| Sequential fetch latency (200 requests) | 0.73 ms | 1.71 ms |
| 100 concurrent fetches | 46 ms | 59 ms |
| Page with 2 frames and 6 scripts (median of 12 loads) | 112.5 ms | 109.5 ms |
| New tab until `load` | 155.9 ms | 160.4 ms |
| Fixed in-page JavaScript loop | 4 ms | 4 ms |
| 10 open tabs (WebKit WebContent processes / physical footprint) | 11 / 350 MB | 12 / 523 MB (16 MB shared inspector) |

All 10 armed tabs share one hardened inspector WebContent process (`16 MB` physical footprint total, instead of 10 separate ~12 MB inspector processes); the remaining delta resides inside the inspected tabs' content processes due to WebKit's per-page inspector agent and in-memory response metadata retention. The shared inspector process is released when all armed tabs sleep/close or when the switch is turned off.

Because WebKit treats any page with `Network` interception enabled as under inspection, it does not deduplicate repeated requests for the same URL within a single page load (e.g., an image or stylesheet referenced 20 times triggers 20 fetches instead of 1, or 20 disk-cache hits on repeat loads; on The New York Times front page, ~90 requests off vs ~530 on) and retains decoded response data in process memory rather than backing it solely with the cache file.

## Security Review Notes

- **Private WebKit selectors:** `_inspector`, `connect`, `close`, `show`, `isConnected`, `isVisible`, `inspectorWebView` on `WKWebView`; `_webView:configurationForLocalInspector:`, `_webView:willCloseLocalInspector:`, `_WKInspectorConfiguration` (`setProcessPool:`), and `_WKProcessPoolConfiguration` (`setUsesSingleWebProcess:`, `setJITEnabled:`, `setPageCacheEnabled:`, `setUsesWebProcessCache:`, `setPrewarmsProcessesAutomatically:`) with dynamic `WKProcessPool._initWithConfiguration:` (guarded by `canShareProcess`, falling back to per-tab if absent); `_backgroundWebView` on `WKWebExtensionContext` (and `_webProcessIdentifier` in metrics/test hooks). Every selector is checked with `responds(to:)` / `instancesRespond(to:)` before invocation. In the inspector page, communication uses `InspectorFrontendHost` (`sendMessageToBackend`, `loaded`) and the `Target`, `Network`, and `Page` protocol domains.
- **Process-pool gating & isolation:** Each profile (`UUID`) has its own shared `WKProcessPool`, never shared across profiles and never touched by private tabs. `_webView:configurationForLocalInspector:` supplies that pool *only* when `ExtensionRequestBlocking.configuring === webView` during `connect()`; real Web Inspector always receives a default configuration and WebKit's own default pool, and `evictFrontend` (`webViewWebContentProcessDidTerminate:`) clears WebKit's 60 s cached frontend controller on handoff/close without terminating sibling views in the shared pool.
- **JIT disabled & contention caps:** The shared inspector process runs with JIT compilation and page/process caches disabled (`JITEnabled = false`), hosts no untrusted page content (`window.stop()` on `inspector-resource:///Main.html`), and caps in-flight waiting requests at `256` per tab so one page cannot starve siblings.
- **Message validation:** `WKScriptMessageHandlerWithReply` validates `message.webView === frontend`, `message.frameInfo.isMainFrame`, `inspectorPage(message.frameInfo.request.url)`, and active bridge association before processing any message.
- **Data minimization:** The extension receives only the URL (with credentials stripped), resource type, HTTP method, and document URL—never headers, cookies, or request bodies.
- **Permission enforcement:** Both Search's `SiteAccess` (including per-tab click grants) and `WKWebExtensionContext.hasAccess(to:in:)` are checked for the request URL, document URL, and tab URL before asking the extension and again before applying its decision.
- **Rewrite safety:** Only `cancel` or a same-scheme/host/port/path query rewrite (`queryRewrite`) on `GET`/`HEAD` is applied, reconstructing the URL from the original request components so no other part of the extension-supplied URL can take effect.
- **Header handling:** WebKit sends request/response headers to the hidden inspector page over `Network` events; `client` parses the JSON envelope, ignores headers, and never stores, logs, or forwards them.
- **Page-world injection:** Only the 6-line `mend` preload workaround runs in page frames via `Page.setBootstrapScript`.
- **Untested configurations:** Only tested on macOS 27.2 (arm64); Intel Macs, older macOS/WebKit releases, multi-hour sleep/wake sessions, concurrent third-party DevTools packages, and simultaneous Safari Develop-menu Web Inspector attachment have not been tested.
