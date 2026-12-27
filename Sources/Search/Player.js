(() => {
  const key = '__SEARCH_PLAYER_KEY__';
  const post = globalThis.chrome?.webview?.postMessage?.bind(globalThis.chrome.webview);
  if (!post || globalThis[key]) return;

  const documentId = Array.from(crypto.getRandomValues(new Uint32Array(2)), n => n.toString(16)).join('-');
  const media = HTMLMediaElement.prototype;
  const play = media.play, pause = media.pause;
  const listen = EventTarget.prototype.addEventListener;
  const sessionPrototype = globalThis.MediaSession?.prototype;
  const session = () => navigator.mediaSession;
  const actions = new Map(), playing = new Set(), watched = new WeakSet();
  let held = [], heldSession = false, previous, queued = false;

  const available = el => !el.paused && !el.ended && !el.error;
  const active = () => [...playing].filter(available);
  const sessionPlaying = () => session()?.playbackState === 'playing';
  const sessionReady = () => actions.has('pause') && session()?.playbackState !== 'paused';
  const clean = value => String(value ?? '').trim().slice(0, 256);

  function changed() {
    if (queued) return;
    queued = true;
    queueMicrotask(() => {
      queued = false;
      const current = active().find(el => !el.muted && el.volume > 0);
      const metadata = session()?.metadata;
      const snapshot = current || sessionPlaying() || sessionReady() || held.length || heldSession ? {
        documentId,
        playing: Boolean(current || sessionPlaying()),
        ready: sessionReady(),
        title: clean(metadata?.title) || clean((current || held[0]?.el)?.title),
        artist: clean(metadata?.artist),
        previous: actions.has('previoustrack'),
        next: actions.has('nexttrack')
      } : { documentId, playing: false };
      const value = JSON.stringify(snapshot);
      if (value === previous) return;
      if (previous !== undefined || snapshot.playing || snapshot.ready) post(key + ':' + value);
      previous = value;
    });
  }

  function observe(event) {
    const el = event.target;
    if (!event.isTrusted || !(el instanceof HTMLMediaElement)) return;
    if (event.type === 'playing') playing.add(el);
    if (['emptied', 'ended', 'error', 'loadstart', 'pause'].includes(event.type)) playing.delete(el);
    changed();
  }

  const events = ['playing', 'pause', 'ended', 'error', 'emptied', 'loadstart', 'volumechange'];
  for (const name of events) document.addEventListener(name, observe, true);
  // An Audio object or a player in a shadow tree can play outside the document's event path.
  media.play = function (...args) {
    const result = play.apply(this, args);
    if (!watched.has(this)) {
      watched.add(this);
      for (const name of events) listen.call(this, name, observe);
    }
    return result;
  };

  function observeSetter(prototype, name, onChange = changed) {
    const descriptor = Object.getOwnPropertyDescriptor(prototype, name);
    if (!descriptor?.set) return;
    Object.defineProperty(prototype, name, {
      ...descriptor, set(value) { descriptor.set.call(this, value); onChange(this); }
    });
  }

  if (sessionPrototype) {
    const setActionHandler = sessionPrototype.setActionHandler;
    sessionPrototype.setActionHandler = function (action, handler) {
      const result = setActionHandler.call(this, action, handler);
      if (this === session() && ['play', 'pause', 'previoustrack', 'nexttrack'].includes(action)) {
        if (typeof handler === 'function') actions.set(action, handler);
        else actions.delete(action);
        changed();
      }
      return result;
    };
    observeSetter(sessionPrototype, 'metadata');
    observeSetter(sessionPrototype, 'playbackState');
    if (globalThis.MediaMetadata) {
      for (const name of ['title', 'artist']) {
        observeSetter(MediaMetadata.prototype, name, metadata => {
          if (session()?.metadata === metadata) changed();
        });
      }
    }
  }

  function send(action) {
    const handler = actions.get(action);
    if (!handler) return false;
    try {
      Promise.resolve(handler({ action })).catch(() => {});
      return true;
    } catch { return false; }
  }

  Object.defineProperty(globalThis, key, { value(action, expected, primary) {
    if (expected && expected !== documentId) return 0;
    if (action === 'discard') {
      held = [];
      heldSession = false;
    } else if (action === 'pause') {
      const elements = [...new Set([...active(), ...document.querySelectorAll('audio,video')])].filter(available);
      held = elements.map(el => ({ el, src: el.currentSrc, stream: el.srcObject, connected: el.isConnected }));
      heldSession = primary && (elements.length > 0 || sessionPlaying() || sessionReady()) && send('pause');
      if (!heldSession) for (const el of elements) pause.call(el);
      changed();
      return elements.length || Number(heldSession);
    } else if (action === 'play') {
      const elements = held.filter(({ el, src, stream, connected }) =>
        !el.ended && !el.error && el.currentSrc === src && el.srcObject === stream && (!connected || el.isConnected));
      const handled = heldSession && (held.length === 0 || elements.length > 0) && send('play');
      heldSession = false;
      held = [];
      if (!handled) for (const { el } of elements) if (el.paused) play.call(el).catch(() => {});
      changed();
      return elements.length || Number(handled);
    } else {
      return Number(send(action));
    }
    changed();
    return 0;
  } });
})();
