namespace Search.Windows;

internal static partial class WebMIDIWindows
{
    // Document-start on every frame. The native permission handler also denies
    // access in frames where Chromium exposes its own API before this runs.
    internal const string Hide = """
        ;(() => {
          delete Navigator.prototype.requestMIDIAccess;
          for (const name of ['MIDIAccess', 'MIDIPort', 'MIDIInput', 'MIDIOutput',
                              'MIDIConnectionEvent', 'MIDIMessageEvent', 'MIDIInputMap', 'MIDIOutputMap'])
            delete window[name];
        })();
        """;

    internal const string World = "Search.WebMIDI";
    internal const string Binding = "__searchMIDIHost";
    internal const string Bridge = """
        ;(() => {
          if (!isSecureContext || top !== window || typeof __searchMIDIHost !== 'function') return;
          const send = __searchMIDIHost;
          const activation = navigator.userActivation;
          let lastInput = -Infinity;
          for (const type of ['pointerdown', 'pointerup', 'touchend', 'click', 'keydown'])
            addEventListener(type, event => {
              if (event.isTrusted && activation?.isActive) lastInput = performance.now();
            }, true);
          addEventListener('pagehide', () => { lastInput = -Infinity; }, true);
          const replies = new Set();
          globalThis.__searchMIDIReply = response => {
            if (!replies.has(response.token)) return;
            if (response.error) replies.delete(response.token);
            dispatchEvent(new CustomEvent('search-midi-response', { detail: JSON.stringify(response) }));
          };
          addEventListener('search-midi-request', event => {
            let request;
            try { request = JSON.parse(event.detail); } catch { return; }
            if (typeof request?.token !== 'string' || request.token.length !== 36) return;
            const { token, action } = request;
            if (action === 'request') {
              const policy = document.permissionsPolicy ?? document.featurePolicy;
              if (!activation?.isActive || performance.now() - lastInput > 5000 ||
                  (policy && !policy.allowsFeature('midi'))) {
                dispatchEvent(new CustomEvent('search-midi-response', {
                  detail: JSON.stringify({ token, error: 'NotAllowedError' })
                }));
                return;
              }
              replies.add(token);
            } else if (action === 'close') {
              if (!replies.delete(token)) return;
            } else return;
            send(JSON.stringify({ token, action, origin: location.origin }));
          });
        })();
        """;

    internal const string Offer = """
        ;(() => {
          if (!isSecureContext || top !== window || navigator.requestMIDIAccess) return;
          if (location.protocol !== 'https:' &&
              !(location.protocol === 'http:' && ['localhost', '127.0.0.1', '[::1]'].includes(location.hostname))) return;
          const uuid = crypto.randomUUID.bind(crypto);

          function post(action, token) {
            dispatchEvent(new CustomEvent('search-midi-request', { detail: JSON.stringify({ action, token }) }));
          }

          class MIDIConnectionEvent extends Event {
            constructor(type, init = {}) {
              super(type, init);
              this.port = init.port ?? null;
            }
          }

          class MIDIMessageEvent extends Event {
            constructor(type, init = {}) {
              super(type, init);
              this.data = init.data ?? null;
              this.receivedTime = this.timeStamp;
            }
          }

          function attribute(proto, type) {
            const listeners = new WeakMap();
            Object.defineProperty(proto, 'on' + type, {
              enumerable: true, configurable: true,
              get() { return listeners.get(this) ?? null; },
              set(fn) {
                const old = listeners.get(this);
                if (old) this.removeEventListener(type, old);
                listeners.delete(this);
                if (typeof fn === 'function') {
                  listeners.set(this, fn);
                  this.addEventListener(type, fn);
                }
              }
            });
          }

          class MIDIPort extends EventTarget {
            constructor(access, info) {
              super();
              this.access = access;
              Object.assign(this, info);
              this.type = 'input';
              this.state = 'connected';
              this.connection = 'closed';
            }
            changed() {
              for (const target of [this, this.access])
                target.dispatchEvent(new MIDIConnectionEvent('statechange', { port: this }));
            }
            async open() {
              const next = this.state === 'connected' ? 'open' : 'pending';
              if (this.connection !== next) {
                this.connection = next;
                this.changed();
              }
              return this;
            }
            async close() {
              if (this.connection !== 'closed') {
                this.connection = 'closed';
                this.changed();
              }
              return this;
            }
          }
          attribute(MIDIPort.prototype, 'statechange');

          class MIDIInput extends MIDIPort {
            addEventListener(type, listener, options) {
              super.addEventListener(type, listener, options);
              if (type === 'midimessage' && listener) this.open();
            }
          }
          attribute(MIDIInput.prototype, 'midimessage');

          class MIDIAccess extends EventTarget {
            constructor() {
              super();
              this.inputs = new Map();
              this.outputs = new Map();
              this.sysexEnabled = false;
            }
          }
          attribute(MIDIAccess.prototype, 'statechange');
          for (const ctor of [MIDIAccess, MIDIPort, MIDIInput, MIDIConnectionEvent, MIDIMessageEvent]) {
            Object.defineProperty(ctor.prototype, Symbol.toStringTag, { value: ctor.name });
            Object.defineProperty(window, ctor.name, { value: ctor, configurable: true, writable: true });
          }

          const access = new MIDIAccess();
          const known = new Map();
          function update(inputs) {
            const ids = new Set(inputs.map(input => input.id));
            for (const [id, port] of access.inputs) {
              if (ids.has(id)) continue;
              access.inputs.delete(id);
              port.state = 'disconnected';
              if (port.connection === 'open') port.connection = 'pending';
              port.changed();
            }
            for (const info of inputs) {
              const port = known.get(info.id) ?? new MIDIInput(access, info);
              known.set(info.id, port);
              Object.assign(port, info);
              if (access.inputs.has(info.id)) continue;
              access.inputs.set(info.id, port);
              port.state = 'connected';
              if (port.connection === 'pending') port.connection = 'open';
              port.changed();
            }
          }

          let session;
          function end(error) {
            const current = session;
            if (!current) return;
            session = undefined;
            post('close', current.token);
            current.reject(new DOMException('MIDI input access ended.', error));
            update([]);
            known.clear();
          }
          addEventListener('pagehide', () => end('AbortError'), true);
          addEventListener('search-midi-response', event => {
            let response;
            try { response = JSON.parse(event.detail); } catch { return; }
            if (!session || response?.token !== session.token) return;
            if (response.error) { end(response.error); return; }
            if (response.inputs) update(response.inputs);
            if (response.ready) session.resolve(access);
            for (const message of response.messages ?? []) {
              if (session?.token !== response.token) break;
              const port = access.inputs.get(message.id);
              if (port?.connection === 'open')
                port.dispatchEvent(new MIDIMessageEvent('midimessage', { data: new Uint8Array(message.data) }));
            }
          });

          Object.defineProperty(Navigator.prototype, 'requestMIDIAccess', {
            configurable: true, writable: true,
            async value(options) {
              if (options?.sysex)
                throw new DOMException('System exclusive messages are unavailable.', 'NotSupportedError');
              if (!session) {
                const current = { token: uuid() };
                current.ready = new Promise((resolve, reject) => Object.assign(current, { resolve, reject }));
                session = current;
                post('request', current.token);
                return current.ready;
              }
              return session.ready;
            }
          });
        })();
        """;
}
