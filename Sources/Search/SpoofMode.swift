import WebKit

// Spoof Mode, ported from oasis. A per-website page-world script that hides
// activity signals (focus, visibility, fullscreen, keys, clipboard, selection)
// and reports a chosen browser identity. Search runs on WebKit, so the
// script carries the whole identity itself (native: false); the User-Agent
// header is set per navigation through the page's preferences (SpoofAgent).

/// Best-effort suppression of activity signals exposed to page JavaScript.
/// Every feature follows a `SpoofSettings` switch.
enum SpoofMode {
  static let version = 18
  static let stateKey = "__oasisActivityPrivacy_v2"
  static let marker = "/* Oasis activity privacy"

  /// Builds the page-world script for one set of preferences.
  /// `display` is captured once for a share and used for both page layout
  /// and the size exposed to the document.
  @MainActor static func source(_ settings: SpoofSettings, display: SpoofLock.Display? = nil) -> String {
    var options: [String: Any] = [
      "focusVisibility": settings.focusVisibility, "fullscreen": settings.fullscreen,
      "keyboard": settings.keyboard, "clipboardEvents": settings.clipboardEvents,
      "rightClick": settings.rightClick, "selection": settings.selection,
      "stayActive": settings.stayActive, "nudgeEvery": SpoofPresence.scriptEvery,
      "idleDetectionHosts": SpoofPresence.idleDetectionHosts,
      "screenshare": settings.screenshare, "screenshareCursor": settings.screenshareCursor,
      "drm": settings.drm ? (settings.identity ?? SpoofIdentity(browser: .chrome, platform: .host)).drmKeySystems : NSNull(),
      "native": false,
      // Real fullscreen requests still work, as in oasis on Chromium; the
      // page goes on seeing a full-screen document either way.
      "realFullscreen": true,
      "resolution": ["width": Int(display?.size.width ?? 0), "height": Int(display?.size.height ?? 0)],
      // The page is laid out at `resolution` and scaled to fit (SpoofLock).
      "locked": display != nil && settings.fullscreen,
      "pixelRatio": Double(display?.scale ?? 1),
    ]
    options["identity"] = settings.identity?.scriptValue ?? NSNull()
    let data = (try? JSONSerialization.data(withJSONObject: options, options: [.sortedKeys])) ?? Data("{}".utf8)
    return template
      .replacingOccurrences(of: "__OASIS_OPTIONS__", with: String(decoding: data, as: UTF8.self))
      .replacingOccurrences(of: "__OASIS_SHARING__", with: SpoofSharing.source)
  }

  /// For one frame at a time. Return whether the frame applied the settings.
  @MainActor static func frameSource(_ settings: SpoofSettings, display: SpoofLock.Display?) -> String {
    source(settings, display: display).replacingOccurrences(of: "return install(window);", with: "return install(window, false);")
  }

  private static let template = #"""
    /* Oasis activity privacy v18 */
    (() => {
      const key = '__oasisActivityPrivacy_v2';
      const opt = __OASIS_OPTIONS__;
      const signature = JSON.stringify(opt);

      // Teams can read idle state even when WebKit won't deliver a native
      // pointer event. This detector only reports the state chosen in Spoof Mode.
      function makeIdlePresence(w) {
        let enabled = true;
        const soon = w.setTimeout.bind(w);
        class IdleDetector extends w.EventTarget {
          #started = false;
          #signal;
          onchange = null;

          constructor() {
            super();
            this.addEventListener('change', event => {
              if (typeof this.onchange === 'function') this.onchange(event);
            });
          }

          static async requestPermission() { return enabled ? 'granted' : 'denied'; }
          get userState() { return enabled && this.#started && !this.#signal?.aborted ? 'active' : null; }
          get screenState() { return this.userState === 'active' ? 'unlocked' : null; }

          async start({threshold = 60000, signal} = {}) {
            if (!enabled) throw new w.DOMException('Stay active is off.', 'NotAllowedError');
            if (this.userState !== null) throw new w.DOMException('The detector is already started.', 'InvalidStateError');
            if (threshold < 60000) throw new w.TypeError('The minimum threshold is 60000 ms.');
            if (signal?.aborted) throw signal.reason;
            this.#signal = signal;
            this.#started = true;
            soon(() => {
              if (this.#signal === signal && this.userState !== null) this.dispatchEvent(new w.Event('change'));
            }, 0);
          }
        }

        class IdlePermissionStatus extends w.EventTarget {
          name = 'idle-detection';
          onchange = null;
          get state() { return enabled ? 'granted' : 'denied'; }
        }
        return { IdleDetector, permission: new IdlePermissionStatus(), stop() { enabled = false; } };
      }

      function install(w, traverse = true) {
        try {
          const d = w.document;
          const existing = w[key];
          if (existing?.document === d && existing.version === 18 && existing.signature === signature) {
            if (!traverse) return true;
          } else {
            // Upgrade a live document cleanly. A settings change keeps an active
            // tab share running instead of ending it.
            existing?.restore({ keepSharing: true, keepPresence: opt.stayActive });
            w.__oasisRestoreActivityPrivacy_v1?.();
            const patches = [];
            const cleanups = new Set();
            const selectionStyles = new Map();
            const persistent = (name, create) => {
              if (!Object.hasOwn(w, name)) Object.defineProperty(w, name, { value: create(), configurable: true });
              return w[name];
            };
            const sharingStops = persistent('__oasisSharingStops', () => new Map());
            function patch(object, name, descriptor) {
              if (!object) return;
              const original = Object.getOwnPropertyDescriptor(object, name);
              patches.push({ object, name, original, descriptor: {
                ...descriptor, configurable: true, enumerable: original?.enumerable ?? false
              }});
            }
            const proto = w.Document.prototype;
            const nativeHasFocus = proto.hasFocus;

            const idlePresence = opt.stayActive && w === w.top && w.isSecureContext &&
              opt.idleDetectionHosts.includes(w.location.hostname) && !w.IdleDetector
              ? (existing?.idlePresence ?? makeIdlePresence(w)) : null;
            if (idlePresence) {
              patch(w, 'IdleDetector', { value: idlePresence.IdleDetector, writable: true });
              const permissions = w.Permissions?.prototype;
              const query = permissions?.query;
              if (query) patch(permissions, 'query', { writable: true, value: function(descriptor) {
                if (descriptor?.name === 'idle-detection') return w.Promise.resolve(idlePresence.permission);
                return query.call(this, descriptor);
              }});
            }

            // Browser identity and operating system. Chromium receives the same
            // identity natively through DevTools, including Client Hints headers.
            const identity = opt.identity;
            if (identity) {
              for (const object of [w.Navigator.prototype, w.navigator]) {
                if (!opt.native) {
                  patch(object, 'userAgent', { get: () => identity.userAgent });
                  patch(object, 'appVersion', { get: () => identity.appVersion });
                  patch(object, 'platform', { get: () => identity.platform });
                }
                if (!opt.native || identity.vendor !== 'Google Inc.')
                  patch(object, 'vendor', { get: () => identity.vendor });
              }
              if (!identity.hasUad) {
                if ('userAgentData' in w.navigator)
                  patch(w.Navigator.prototype, 'userAgentData', { get: () => undefined });
              } else if (!opt.native || !w.navigator.userAgentData) {
                // Chromium normally provides this natively from the DevTools override.
                const brands = identity.brands;
                const data = {
                  brands, mobile: false, platform: identity.uadPlatform,
                  async getHighEntropyValues(hints = []) {
                    const values = { brands, mobile: false, platform: identity.uadPlatform };
                    if (hints.includes('platformVersion')) values.platformVersion = identity.platformVersion;
                    if (hints.includes('architecture')) values.architecture = 'x86';
                    if (hints.includes('model')) values.model = '';
                    if (hints.includes('uaFullVersion')) values.uaFullVersion = identity.fullVersion;
                    if (hints.includes('fullVersionList')) values.fullVersionList = identity.fullVersionList;
                    if (hints.includes('bitness')) values.bitness = '64';
                    if (hints.includes('wow64')) values.wow64 = false;
                    return values;
                  },
                  toJSON() { return { brands, mobile: false, platform: identity.uadPlatform }; }
                };
                patch(w.Navigator.prototype, 'userAgentData', { get: () => data });
              }
              if (identity.hasChromeObject) {
                if (!w.chrome?.app) {
                  const now = () => Date.now() / 1000;
                  patch(w, 'chrome', { writable: true, value: Object.assign({}, w.chrome, {
                    app: {
                      isInstalled: false,
                      InstallState: { DISABLED: 'disabled', INSTALLED: 'installed', NOT_INSTALLED: 'not_installed' },
                      RunningState: { CANNOT_RUN: 'cannot_run', READY_TO_RUN: 'ready_to_run', RUNNING: 'running' },
                      getDetails: () => null, getIsInstalled: () => false, runningState: () => 'cannot_run'
                    },
                    csi: () => ({}),
                    loadTimes: () => ({
                      requestTime: now() - 1, startLoadTime: now() - 1, commitLoadTime: now() - 0.8,
                      finishDocumentLoadTime: now() - 0.5, firstPaintTime: now() - 0.6, firstPaintAfterLoadTime: 0,
                      navigationType: 'Other', wasFetchedViaSpdy: false, wasNpnNegotiated: false,
                      npnNegotiatedProtocol: 'unknown', wasAlternateProtocolAvailable: false, connectionInfo: 'unknown'
                    })
                  })});
                }
              } else if ('chrome' in w) {
                patch(w, 'chrome', { writable: true, value: undefined });
              }
            }

            // Focus and document visibility.
            if (opt.focusVisibility) {
              for (const object of [proto, d]) {
                for (const name of ['hidden', 'webkitHidden'])
                  patch(object, name, { get: () => false });
                for (const name of ['visibilityState', 'webkitVisibilityState'])
                  patch(object, name, { get: () => 'visible' });
                patch(object, 'hasFocus', { value: function hasFocus() { return true; }, writable: true });
              }
            }

            // Fullscreen lock: the page always sees a full-screen document on a
            // display of the locked resolution, and never sees exit or re-entry.
            if (opt.fullscreen) {
              let fullscreenElement = null;
              const element = () => fullscreenElement?.isConnected ? fullscreenElement : d.documentElement;
              for (const object of [proto, d]) {
                for (const name of ['fullscreenElement', 'webkitFullscreenElement', 'webkitCurrentFullScreenElement'])
                  patch(object, name, { get: element });
                for (const name of ['fullscreenEnabled', 'webkitFullscreenEnabled', 'webkitIsFullScreen', 'webkitFullScreen'])
                  patch(object, name, { get: () => true });
                if ('fullscreen' in proto) patch(object, 'fullscreen', { get: () => true });
              }
              const settle = result => result && typeof result.catch === 'function'
                ? result.catch(() => {}) : w.Promise.resolve();
              const nativeExit = proto.exitFullscreen;
              patch(proto, 'exitFullscreen', { writable: true, value: function exitFullscreen() {
                if (!opt.realFullscreen) return w.Promise.resolve();
                try { return settle(nativeExit?.call(this)); } catch (_) { return w.Promise.resolve(); }
              }});
              for (const name of ['webkitExitFullscreen', 'webkitCancelFullScreen']) {
                const native = proto[name];
                patch(proto, name, { writable: true, value: function() {
                  if (opt.realFullscreen) try { native?.call(this); } catch (_) {}
                }});
              }
              // Requests enter real fullscreen, as in a normal browser.
              const nativeRequest = w.Element.prototype.requestFullscreen;
              patch(w.Element.prototype, 'requestFullscreen', { writable: true, value: function requestFullscreen(...args) {
                fullscreenElement = this;
                if (!opt.realFullscreen) return w.Promise.resolve();
                try { return settle(nativeRequest?.apply(this, args)); } catch (_) { return w.Promise.resolve(); }
              }});
              for (const name of ['webkitRequestFullscreen', 'webkitRequestFullScreen']) {
                const native = w.Element.prototype[name];
                patch(w.Element.prototype, name, { writable: true, value: function(...args) {
                  fullscreenElement = this;
                  if (opt.realFullscreen) try { native?.apply(this, args); } catch (_) {}
                }});
              }
              // Chromium renders the page at the locked resolution (DevTools device
              // metrics), so the viewport matches it natively. WebKit cannot emulate
              // a viewport; there the display follows the live viewport instead.
              const width = () => opt.native || opt.locked ? opt.resolution.width : w.innerWidth;
              const height = () => opt.native || opt.locked ? opt.resolution.height : w.innerHeight;
              // Laid out at the display's size and scaled to fit: the pixel
              // ratio is the display's, not the scaled drawing's.
              if (opt.locked && opt.pixelRatio > 0)
                patch(w, 'devicePixelRatio', { get: () => opt.pixelRatio });
              // Laid out at the display's size, the page's own measures are
              // that size exactly: the scaled layout can come out a pixel or
              // two either side, and moves by that much while the window is
              // being resized.
              if (opt.locked) {
                for (const [name, value] of Object.entries({ innerWidth: width, innerHeight: height }))
                  patch(w, name, { get: value });
                const viewportProto = w.VisualViewport?.prototype;
                if (viewportProto) {
                  for (const [name, value] of Object.entries({ width, height, scale: () => 1 })) {
                    if (Object.getOwnPropertyDescriptor(viewportProto, name)?.get) patch(viewportProto, name, { get: value });
                  }
                }
                const root = element => element === d.documentElement || (element === d.body && d.compatMode === 'BackCompat');
                for (const [name, value] of [['clientWidth', width], ['clientHeight', height]]) {
                  const original = Object.getOwnPropertyDescriptor(w.Element.prototype, name);
                  if (original?.get) patch(w.Element.prototype, name, { get: function() {
                    return root(this) ? value() : original.get.call(this);
                  }});
                }
                // The root's and the body's own size changes are not reported.
                const NativeResizeObserver = w.ResizeObserver;
                if (NativeResizeObserver) {
                  const LockedResizeObserver = function ResizeObserver(callback) {
                    if (!new.target) throw new w.TypeError("Constructor ResizeObserver requires 'new'");
                    const seen = new WeakMap();
                    return Reflect.construct(NativeResizeObserver, [function(entries, observer) {
                      const kept = entries.filter(entry => {
                        if (entry.target !== d.documentElement && entry.target !== d.body) return true;
                        const first = !seen.has(entry.target);
                        seen.set(entry.target, true);
                        return first;
                      });
                      if (kept.length) return callback.call(this, kept, observer);
                    }], new.target);
                  };
                  LockedResizeObserver.prototype = NativeResizeObserver.prototype;
                  Object.defineProperty(LockedResizeObserver, 'toString', { value: () => NativeResizeObserver.toString() });
                  patch(w, 'ResizeObserver', { writable: true, value: LockedResizeObserver });
                }
              }
              for (const object of [w.Screen.prototype, w.screen]) {
                for (const [name, value] of Object.entries({
                  width, height, availWidth: width, availHeight: height,
                  availLeft: () => 0, availTop: () => 0, left: () => 0, top: () => 0,
                  colorDepth: () => 24, pixelDepth: () => 24, isExtended: () => false
                })) {
                  if (name in w.screen || ['width', 'height', 'isExtended'].includes(name)) patch(object, name, { get: value });
                }
              }
              const orientation = w.ScreenOrientation?.prototype;
              if (orientation) {
                patch(orientation, 'type', { get: () => 'landscape-primary' });
                patch(orientation, 'angle', { get: () => 0 });
              }
              for (const [name, value] of Object.entries({
                outerWidth: width, outerHeight: height,
                screenX: () => 0, screenY: () => 0, screenLeft: () => 0,
                screenTop: () => 0, fullScreen: () => true
              })) patch(w, name, { get: value });
              const mediaProto = w.MediaQueryList?.prototype;
              const nativeMatches = mediaProto && Object.getOwnPropertyDescriptor(mediaProto, 'matches')?.get;
              const nativeMatchMedia = w.matchMedia;
              if (nativeMatches && nativeMatchMedia) {
                patch(mediaProto, 'matches', { get: function() {
                  const query = this.media.replace(
                    /\(\s*display-mode\s*:\s*([a-z-]+)\s*\)/gi,
                    (_, mode) => mode.toLowerCase() === 'fullscreen' ? '(min-width: 0px)' : '(max-width: -1px)');
                  return query === this.media ? nativeMatches.call(this)
                    : nativeMatches.call(nativeMatchMedia.call(w, query));
                }});
              }
            }

            // Text selection: page-facing selection readers report nothing, while
            // Chromium keeps the real selection for copying and editing.
            if (opt.selection) {
              let nativeSelection = null;
              try { nativeSelection = w.getSelection?.(); } catch (_) {}
              const selectionProto = w.Selection?.prototype;
              if (nativeSelection && selectionProto) {
                for (const [name, value] of Object.entries({
                  anchorNode: null, anchorOffset: 0, focusNode: null, focusOffset: 0,
                  baseNode: null, baseOffset: 0, extentNode: null, extentOffset: 0,
                  isCollapsed: true, rangeCount: 0, type: 'None', direction: 'none'
                })) {
                  const original = Object.getOwnPropertyDescriptor(selectionProto, name);
                  if (original?.get) patch(selectionProto, name, { get: function() {
                    return this === nativeSelection ? value : original.get.call(this);
                  }});
                }
                for (const [name, replacement] of Object.entries({
                  toString: () => '', containsNode: () => false, getComposedRanges: () => [],
                  getRangeAt: () => { throw new w.DOMException('The selection has no ranges.', 'IndexSizeError'); }
                })) {
                  const original = Object.getOwnPropertyDescriptor(selectionProto, name);
                  if (typeof original?.value === 'function') patch(selectionProto, name, { writable: true, value: function(...args) {
                    return this === nativeSelection ? replacement() : original.value.apply(this, args);
                  }});
                }
              }
              for (const constructor of [w.HTMLInputElement, w.HTMLTextAreaElement]) {
                if (!constructor?.prototype) continue;
                for (const name of ['selectionStart', 'selectionEnd', 'selectionDirection']) {
                  const original = Object.getOwnPropertyDescriptor(constructor.prototype, name);
                  if (original?.get) patch(constructor.prototype, name, { set: original.set, get: function() {
                    const value = original.get.call(this);
                    return this.ownerDocument === d && value !== null ? (name === 'selectionDirection' ? 'none' : 0) : value;
                  }});
                }
              }
            }

            if (opt.screenshare) {
              __OASIS_SHARING__
            }

            // EME / DRM capability spoofing: report the key systems expected for
            // the spoofed browser and OS without requiring a bundled CDM.
            if (Array.isArray(opt.drm) && w.Navigator?.prototype) {
              const allowedSystems = new Set(opt.drm);
              const filterCapabilities = list => {
                if (list === undefined) return [];
                if (!Array.isArray(list)) return null;
                return list.filter(item => item && typeof item.contentType === 'string' && item.contentType.includes('/'))
                  .map(item => ({
                    contentType: item.contentType,
                    robustness: typeof item.robustness === 'string' ? item.robustness : '',
                    encryptionScheme: item.encryptionScheme ?? null
                  }));
              };
              const matchConfig = configs => {
                for (const raw of configs) {
                  if (!raw || typeof raw !== 'object') continue;
                  const video = filterCapabilities(raw.videoCapabilities);
                  const audio = filterCapabilities(raw.audioCapabilities);
                  if (video === null || audio === null) continue;
                  if (Array.isArray(raw.videoCapabilities) && raw.videoCapabilities.length > 0 && video.length === 0) continue;
                  if (Array.isArray(raw.audioCapabilities) && raw.audioCapabilities.length > 0 && audio.length === 0) continue;
                  return {
                    label: typeof raw.label === 'string' ? raw.label : '',
                    initDataTypes: Array.isArray(raw.initDataTypes) ? raw.initDataTypes.map(String) : ['cenc'],
                    audioCapabilities: audio,
                    videoCapabilities: video,
                    distinctiveIdentifier: raw.distinctiveIdentifier === 'required' ? 'required' : 'optional',
                    persistentState: raw.persistentState === 'required' ? 'required' : 'optional',
                    sessionTypes: Array.isArray(raw.sessionTypes) && raw.sessionTypes.length ? raw.sessionTypes.map(String) : ['temporary']
                  };
                }
                return null;
              };
              const createSessionStub = () => {
                const session = Object.create(w.MediaKeySession?.prototype ?? Object.prototype);
                const statuses = new w.Map();
                const listeners = new Map();
                let sessionId = '';
                let onMessage = null;
                let onKeyStatusesChange = null;
                let resolveClosed;
                const closed = new w.Promise(resolve => { resolveClosed = resolve; });
                const emit = (type, event) => {
                  if (type === 'message' && typeof onMessage === 'function') {
                    try { onMessage.call(session, event); } catch (_) {}
                  } else if (type === 'keystatuseschange' && typeof onKeyStatusesChange === 'function') {
                    try { onKeyStatusesChange.call(session, event); } catch (_) {}
                  }
                  for (const fn of [...(listeners.get(type) ?? [])]) {
                    try {
                      if (typeof fn === 'function') fn.call(session, event);
                      else fn?.handleEvent?.(event);
                    } catch (_) {}
                  }
                };
                Object.defineProperties(session, {
                  sessionId: { get: () => sessionId, enumerable: true },
                  expiration: { value: NaN, enumerable: true },
                  closed: { value: closed, enumerable: true },
                  keyStatuses: { value: statuses, enumerable: true },
                  onmessage: { get: () => onMessage, set: v => { onMessage = v; }, enumerable: true },
                  onkeystatuseschange: { get: () => onKeyStatusesChange, set: v => { onKeyStatusesChange = v; }, enumerable: true },
                  generateRequest: {
                    writable: true,
                    value: (initDataType, initData) => {
                      if (!initDataType || !initData) {
                        return w.Promise.reject(new w.TypeError('initDataType and initData are required.'));
                      }
                      if (!sessionId) sessionId = Math.random().toString(16).slice(2, 18).toUpperCase();
                      const payload = new w.Uint8Array([8, 4]).buffer;
                      const event = typeof w.MediaKeyMessageEvent === 'function'
                        ? new w.MediaKeyMessageEvent('message', { messageType: 'license-request', message: payload })
                        : Object.assign(new w.Event('message'), { messageType: 'license-request', message: payload });
                      queueMicrotask(() => emit('message', event));
                      return w.Promise.resolve();
                    }
                  },
                  load: { value: () => w.Promise.resolve(false), writable: true },
                  update: {
                    writable: true,
                    value: () => {
                      statuses.set(new w.Uint8Array(16).buffer, 'usable');
                      queueMicrotask(() => emit('keystatuseschange', new w.Event('keystatuseschange')));
                      return w.Promise.resolve();
                    }
                  },
                  close: {
                    writable: true,
                    value: () => {
                      resolveClosed?.('closed-by-application');
                      return w.Promise.resolve();
                    }
                  },
                  remove: { value: () => w.Promise.resolve(), writable: true },
                  addEventListener: {
                    writable: true,
                    value: (type, fn) => {
                      if (!fn) return;
                      let set = listeners.get(type);
                      if (!set) { set = new Set(); listeners.set(type, set); }
                      set.add(fn);
                    }
                  },
                  removeEventListener: {
                    writable: true,
                    value: (type, fn) => { listeners.get(type)?.delete(fn); }
                  },
                  dispatchEvent: {
                    writable: true,
                    value: event => { emit(event.type, event); return true; }
                  }
                });
                return session;
              };
              const stubMediaKeys = new WeakSet();
              const elementMediaKeys = new WeakMap();
              const createKeysStub = () => {
                const keys = Object.create(w.MediaKeys?.prototype ?? Object.prototype);
                Object.defineProperties(keys, {
                  createSession: { value: () => createSessionStub(), writable: true },
                  setServerCertificate: { value: () => w.Promise.resolve(true), writable: true }
                });
                stubMediaKeys.add(keys);
                return keys;
              };
              const mediaProto = w.HTMLMediaElement?.prototype;
              if (mediaProto) {
                const nativeSetMediaKeys = mediaProto.setMediaKeys;
                const nativeMediaKeysDesc = Object.getOwnPropertyDescriptor(mediaProto, 'mediaKeys');
                if (typeof nativeSetMediaKeys === 'function') {
                  patch(mediaProto, 'setMediaKeys', {
                    writable: true,
                    value: function setMediaKeys(keys) {
                      if (keys && stubMediaKeys.has(keys)) {
                        elementMediaKeys.set(this, keys);
                        return w.Promise.resolve();
                      }
                      elementMediaKeys.delete(this);
                      return nativeSetMediaKeys.call(this, keys);
                    }
                  });
                }
                if (nativeMediaKeysDesc?.get) {
                  patch(mediaProto, 'mediaKeys', {
                    get: function() {
                      return elementMediaKeys.get(this) ?? nativeMediaKeysDesc.get.call(this);
                    }
                  });
                }
              }
              const createAccessStub = (system, config) => {
                const access = Object.create(w.MediaKeySystemAccess?.prototype ?? Object.prototype);
                Object.defineProperties(access, {
                  keySystem: { get: () => system, enumerable: true },
                  getConfiguration: { value: () => structuredClone(config), writable: true },
                  createMediaKeys: { value: () => w.Promise.resolve(createKeysStub()), writable: true }
                });
                return access;
              };
              // WebKit plays FairPlay for real: a key system the identity
              // reports and the engine supports goes to the engine first.
              const nativeRequestAccess = w.Navigator.prototype.requestMediaKeySystemAccess;
              const nativeStubbed = new WeakSet();
              patch(w.Navigator.prototype, 'requestMediaKeySystemAccess', {
                writable: true,
                value: function requestMediaKeySystemAccess(keySystem, supportedConfigurations) {
                  if (typeof nativeRequestAccess === 'function' && allowedSystems.has(keySystem) &&
                      !nativeStubbed.has(this) && arguments.length >= 2) {
                    const self = this;
                    return nativeRequestAccess.call(this, keySystem, supportedConfigurations)
                      .catch(() => { nativeStubbed.add(self); try {
                        return requestMediaKeySystemAccess.call(self, keySystem, supportedConfigurations);
                      } finally { nativeStubbed.delete(self); } });
                  }
                  if (arguments.length < 2 || typeof keySystem !== 'string' || !keySystem) {
                    return w.Promise.reject(new w.TypeError('Failed to execute \'requestMediaKeySystemAccess\' on \'Navigator\': 2 arguments required.'));
                  }
                  let configs;
                  try { configs = Array.from(supportedConfigurations); } catch (_) {
                    return w.Promise.reject(new w.TypeError('supportedConfigurations must be a sequence.'));
                  }
                  if (!configs.length) {
                    return w.Promise.reject(new w.TypeError('supportedConfigurations must not be empty.'));
                  }
                  if (!allowedSystems.has(keySystem)) {
                    return w.Promise.reject(new w.DOMException('Unsupported keySystem or supportedConfigurations.', 'NotSupportedError'));
                  }
                  const matched = matchConfig(configs);
                  if (!matched) {
                    return w.Promise.reject(new w.DOMException('Unsupported keySystem or supportedConfigurations.', 'NotSupportedError'));
                  }
                  return w.Promise.resolve(createAccessStub(keySystem, matched));
                }
              });
            }

            function repair() {
              for (const p of patches) {
                try { Object.defineProperty(p.object, p.name, p.descriptor); } catch (_) {}
              }
            }

            // pageshow and pagehide go through: they mark a document arriving
            // and leaving, not the user's attention, and apps such as YouTube
            // wait for pageshow before they render anything. They still
            // repair the patches (lifecycleTypes, below).
            const visibilityTypes = new Set(['visibilitychange', 'webkitvisibilitychange', 'freeze', 'resume']);
            const lifecycleTypes = new Set(['pagehide', 'pageshow']);
            const focusTypes = new Set(['focus', 'blur', 'focusin', 'focusout']);
            const boundaryTypes = new Set(['mouseenter', 'mouseleave', 'mouseover', 'mouseout',
                                           'pointerenter', 'pointerleave', 'pointerover', 'pointerout']);
            const leaveTypes = new Set(['mouseleave', 'mouseout', 'pointerleave', 'pointerout',
                                        'pointercancel', 'lostpointercapture', 'touchcancel']);
            const fullscreenTypes = new Set(['fullscreenchange', 'webkitfullscreenchange',
                                             'fullscreenerror', 'webkitfullscreenerror']);
            const selectionTypes = new Set(['selectionchange', 'selectstart', 'select']);
            const keyTypes = new Set(['keydown', 'keyup', 'keypress']);
            const clipboardTypes = new Set(['copy', 'cut', 'paste', 'beforecopy', 'beforecut', 'beforepaste']);
            // Listener wrappers cover every type that any setting can filter, so
            // changing settings later still applies to listeners added earlier.
            const filtered = new Set([...visibilityTypes, ...lifecycleTypes, ...focusTypes, ...boundaryTypes, ...leaveTypes,
              ...fullscreenTypes, ...selectionTypes, ...keyTypes, ...clipboardTypes, 'contextmenu', 'resize']);

            const editable = element => {
              if (!element || element.nodeType !== 1) return false;
              const tag = (element.tagName || '').toUpperCase();
              if (tag === 'TEXTAREA') return !element.readOnly && !element.disabled;
              if (tag === 'INPUT') {
                const type = (element.type || 'text').toLowerCase();
                return ['text', 'password', 'search', 'email', 'url', 'tel', 'number', ''].includes(type) &&
                  !element.readOnly && !element.disabled;
              }
              return !!element.isContentEditable || element.ownerDocument?.designMode === 'on';
            };
            const writing = target => {
              let element = target;
              if (element?.nodeType === 3) element = element.parentElement;
              return editable(element) || editable(d.activeElement);
            };
            // Characters typed into a text box reach the page; shortcuts and other keys do not.
            const characterKey = (event, target) => {
              const altGraph = !!event.getModifierState?.('AltGraph');
              if ((event.ctrlKey && !altGraph) || event.metaKey || (event.altKey && !altGraph) || !event.key) return false;
              if (event.key.length === 1) return true;
              if (event.key !== 'Enter') return false;
              let element = target;
              if (element?.nodeType === 3) element = element.parentElement;
              return element?.tagName === 'TEXTAREA' || !!element?.isContentEditable || element?.ownerDocument?.designMode === 'on';
            };

            const decisions = new WeakMap();
            const awayTargets = new WeakSet();
            function decide(event) {
              const type = event.type, trusted = event.isTrusted;
              if (opt.focusVisibility) {
                if (visibilityTypes.has(type)) return true;
                if (focusTypes.has(type)) {
                  const target = event.target;
                  if (target === w || target === d) return true;
                  // Moving focus between inputs still works. Focus lost or regained
                  // only because the browser window changed stays hidden.
                  if ((type === 'blur' || type === 'focusout') && trusted && !nativeHasFocus.call(d)) {
                    if (target) awayTargets.add(target);
                    return true;
                  }
                  if ((type === 'focus' || type === 'focusin') && target && awayTargets.has(target)) {
                    if (type === 'focusin') awayTargets.delete(target);
                    return true;
                  }
                  return false;
                }
                // The pointer leaving the page is never reported.
                if (trusted && leaveTypes.has(type) && (!boundaryTypes.has(type) || !event.relatedTarget)) return true;
              }
              if (opt.fullscreen && fullscreenTypes.has(type)) return true;
              if (!trusted) return false;
              if (opt.selection && (boundaryTypes.has(type) || selectionTypes.has(type))) return true;
              if (opt.fullscreen && (opt.native || opt.locked) && type === 'resize') return true;
              if (opt.keyboard && keyTypes.has(type)) {
                const target = event.composedPath?.()[0] || event.target;
                return !(writing(target) && characterKey(event, target));
              }
              if (opt.clipboardEvents && clipboardTypes.has(type)) return true;
              return opt.rightClick && type === 'contextmenu';
            }
            function blocks(event) {
              if (!event || !filtered.has(event.type)) return false;
              let decision = decisions.get(event);
              if (decision === undefined) { decision = decide(event); decisions.set(event, decision); }
              return decision;
            }
            // Script-dispatched events reach listeners unless they disclose
            // document visibility, window focus or fullscreen changes.
            function blocksDispatch(target, event) {
              const type = event?.type;
              if (opt.focusVisibility && (visibilityTypes.has(type) || (focusTypes.has(type) && (target === w || target === d)))) return true;
              return opt.fullscreen && fullscreenTypes.has(type);
            }
            const neutralize = event => {
              try {
                Object.defineProperty(event, 'preventDefault', { configurable: true, value() {} });
                Object.defineProperty(event, 'returnValue', { configurable: true, get: () => true, set() {} });
              } catch (_) {}
            };
            function suppress(event) {
              // Repair after lifecycle transitions, including back/forward-cache restoration.
              if (visibilityTypes.has(event.type) || lifecycleTypes.has(event.type)) repair();
              // The page cannot prevent the native context menu.
              if (opt.rightClick && event.type === 'contextmenu' && event.isTrusted) neutralize(event);
              if (blocks(event)) {
                event.stopImmediatePropagation();
                event.stopPropagation();
              }
            }
            // Restore text selection and input focus on the clicked branch only:
            // user-select:none is relaxed and mouse-down cancellation is ignored.
            function allowSelection(event) {
              if (!event.isTrusted || event.button !== 0) return;
              let element = event.composedPath?.()[0] || event.target;
              if (element?.nodeType === 3) element = element.parentElement;
              while (element?.style && element.ownerDocument === d) {
                const computed = w.getComputedStyle?.(element);
                if (computed?.userSelect === 'none' || computed?.webkitUserSelect === 'none') {
                  let properties = selectionStyles.get(element);
                  if (!properties) { properties = new Map(); selectionStyles.set(element, properties); }
                  for (const property of ['user-select', '-webkit-user-select']) {
                    if (!properties.has(property)) properties.set(property, {
                      value: element.style.getPropertyValue(property),
                      priority: element.style.getPropertyPriority(property)
                    });
                    element.style.setProperty(property, 'text', 'important');
                  }
                }
                element = element.parentElement || element.getRootNode?.().host;
              }
              neutralize(event);
            }

            const eventProto = w.EventTarget.prototype;
            const nativeAdd = w.__oasisActivityNativeAdd ?? eventProto.addEventListener;
            Object.defineProperty(w, '__oasisActivityNativeAdd', {
              value: nativeAdd, configurable: true
            });
            const nativeRemove = w.__oasisActivityNativeRemove ?? eventProto.removeEventListener;
            Object.defineProperty(w, '__oasisActivityNativeRemove', {
              value: nativeRemove, configurable: true
            });
            const nativeDispatch = eventProto.dispatchEvent;
            // Wrapper identity survives toggles so removeEventListener and once/AbortSignal
            // retain their native behavior. Off mode forwards to the original callback.
            const wrappers = w.__oasisActivityListenerWrappers ?? new WeakMap();
            Object.defineProperty(w, '__oasisActivityListenerWrappers', {
              value: wrappers, configurable: true
            });
            function wrapped(listener) {
              if (!listener || (typeof listener !== 'function' && typeof listener !== 'object')) return listener;
              let result = wrappers.get(listener);
              if (!result) {
                result = function(event) {
                  if (w[key]?.blocks?.(event)) return;
                  if (typeof listener === 'function') return listener.call(this, event);
                  return listener.handleEvent?.(event);
                };
                wrappers.set(listener, result);
              }
              return result;
            }
            patch(eventProto, 'addEventListener', { writable: true, value: function(type, listener, options) {
              return nativeAdd.call(this, type, filtered.has(String(type)) ? wrapped(listener) : listener, options);
            }});
            patch(eventProto, 'removeEventListener', { writable: true, value: function(type, listener, options) {
              nativeRemove.call(this, type, listener, options);
              const wrapper = listener && wrappers.get(listener);
              if (wrapper) nativeRemove.call(this, type, wrapper, options);
            }});
            patch(eventProto, 'dispatchEvent', { writable: true, value: function(event) {
              if (blocksDispatch(this, event)) return true;
              return nativeDispatch.call(this, event);
            }});
            const handlers = [];
            const handlerRecords = new WeakMap();
            const originals = new WeakMap();
            // onfocus/onkeydown/oncopy handlers do not go through addEventListener.
            // VisualViewport's onresize/onscroll too: a page that watches the
            // viewport there would see the window change size.
            for (const object of [w, w.Document.prototype, w.HTMLElement.prototype,
                                  w.SVGElement?.prototype, w.VisualViewport?.prototype]) {
              if (!object) continue;
              for (const type of filtered) {
                const name = 'on' + type;
                const descriptor = Object.getOwnPropertyDescriptor(object, name);
                if (!descriptor?.set || !descriptor?.get || !descriptor.configurable) continue;
                patch(object, name, {
                  get: function() {
                    const value = descriptor.get.call(this);
                    return originals.get(value) ?? value;
                  },
                  set: function(listener) {
                    const wrapper = typeof listener === 'function' ? wrapped(listener) : listener;
                    if (typeof wrapper === 'function') originals.set(wrapper, listener);
                    let records = handlerRecords.get(this);
                    if (!records) {
                      records = new Map(); handlerRecords.set(this, records);
                      handlers.push(new WeakRef(this));
                    }
                    records.set(name, {descriptor, wrapper, listener});
                    descriptor.set.call(this, wrapper);
                  }
                });
              }
            }
            // A parent can inspect a newly created about:blank frame synchronously,
            // before its load event or a MutationObserver callback.
            for (const frameProto of [w.HTMLIFrameElement.prototype, w.HTMLFrameElement?.prototype]) {
              if (!frameProto) continue;
              for (const name of ['contentWindow', 'contentDocument']) {
                const descriptor = Object.getOwnPropertyDescriptor(frameProto, name);
                if (!descriptor?.get || !descriptor.configurable) continue;
                patch(frameProto, name, { get: function() {
                  const value = descriptor.get.call(this);
                  try { install(name === 'contentWindow' ? value : value?.defaultView, false); } catch (_) {}
                  return value;
                }});
              }
            }
            // Stay active (savannah): a small pointer move over the page now
            // and then, in the top frame only, so a page that sets you away
            // after a few idle minutes (Teams) keeps showing you available.
            // The app adds a real one while the Mac is idle (SpoofPresence).
            if (opt.stayActive && w === w.top) {
              const clearTimer = w.clearInterval.bind(w);
              let active = true;
              const nudge = () => {
                if (!active) return;
                try {
                  const x = Math.round(w.innerWidth / 2 + Math.random() * 16 - 8);
                  const y = Math.round(w.innerHeight / 2 + Math.random() * 16 - 8);
                  const target = d.elementFromPoint(x, y) || d.body || d.documentElement;
                  const init = { bubbles: true, cancelable: true, composed: true, clientX: x, clientY: y,
                                 screenX: x, screenY: y, view: w };
                  if (w.PointerEvent) target.dispatchEvent(new w.PointerEvent('pointermove', { ...init, pointerType: 'mouse', isPrimary: true }));
                  target.dispatchEvent(new w.MouseEvent('mousemove', init));
                } catch (_) {}
              };
              const timer = w.setInterval(nudge, opt.nudgeEvery || 45000);
              cleanups.add(() => {
                active = false;
                try { clearTimer(timer); } catch (_) {}
              });
            }
            const listeners = [...filtered].map(type => [type, suppress]);
            if (opt.selection) listeners.push(['pointerdown', allowSelection], ['mousedown', allowSelection]);
            for (const [type, listener] of listeners) nativeAdd.call(w, type, listener, true);
            const state = { version: 18, signature, document: d, repair, blocks, stayActive: opt.stayActive, idlePresence,
              stopSharing(token) { sharingStops.get(token)?.(); },
              restore({ keepSharing = false, keepPresence = false } = {}) {
              if (!keepPresence) idlePresence?.stop();
              for (const cleanup of [...cleanups]) cleanup();
              if (!keepSharing) for (const stop of [...sharingStops.values()]) stop();
              for (const [type, listener] of listeners) nativeRemove.call(w, type, listener, true);
              for (const reference of handlers) {
                const target = reference.deref();
                if (!target) continue;
                for (const h of handlerRecords.get(target).values()) {
                  if (h.descriptor.get.call(target) === h.wrapper)
                    h.descriptor.set.call(target, h.listener);
                }
              }
              for (const [element, properties] of selectionStyles) {
                for (const [property, original] of properties) {
                  if (element.style.getPropertyValue(property) !== 'text' ||
                      element.style.getPropertyPriority(property) !== 'important') continue;
                  if (original.value) element.style.setProperty(property, original.value, original.priority);
                  else element.style.removeProperty(property);
                }
              }
              selectionStyles.clear();
              for (const p of [...patches].reverse()) {
                try {
                  // Keep callback identity stable across toggles so re-adding a listener
                  // while off cannot register its original alongside its wrapper.
                  if (p.object === eventProto && (p.name === 'addEventListener' || p.name === 'removeEventListener')) continue;
                  if (p.original) Object.defineProperty(p.object, p.name, p.original);
                  else delete p.object[p.name];
                } catch (_) {}
              }
              delete w[key];
            }};
            Object.defineProperty(w, key, { configurable: true, value: state });
            repair();
          }
          // An inaccessible frame must not prevent subsequent frames from being processed.
          if (traverse) {
            for (let i = 0; i < w.frames.length; i++) {
              try { install(w.frames[i]); } catch (_) {}
            }
          }
          return true;
        } catch (_) { return false; }
      }
      return install(window);
    })();
    """#

  static let restoreSource = """
    (() => {
      function restore(w, traverse = true) {
        try {
          w['\(stateKey)']?.restore();
          w.__oasisRestoreActivityPrivacy_v1?.();
          if (!traverse) return;
          for (let i = 0; i < w.frames.length; i++) {
            try { restore(w.frames[i]); } catch (_) {}
          }
        } catch (_) {}
      }
      restore(window);
    })();
    """

  static let frameRestoreSource = restoreSource.replacingOccurrences(of: "restore(window);", with: "restore(window, false);") + "\ntrue;"
}
