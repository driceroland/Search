/// Main-frame Web MIDI input. A pending reply belongs to the requesting
/// document, so a newly navigated page cannot receive its predecessor's notes.
enum WebMIDIScript {
    static let source = #"""
    (() => {
      if (!isSecureContext || top !== window || navigator.requestMIDIAccess) return;
      const uuid = crypto.randomUUID.bind(crypto);
      const pending = new Map();
      window.addEventListener('search-midi-response', event => {
        let response;
        try { response = JSON.parse(event.detail); } catch { return; }
        const reply = pending.get(response?.id);
        if (!reply) return;
        pending.delete(response.id);
        if (response.error) reply.reject(new Error(response.error));
        else reply.resolve(response.value);
      });
      function post({ action, token }) {
        return new Promise((resolve, reject) => {
          const id = uuid();
          pending.set(id, { resolve, reject });
          window.dispatchEvent(new CustomEvent('search-midi-request', {
            detail: JSON.stringify({ id, action, token })
          }));
        });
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

      // Attribute listeners coexist with listeners registered by libraries.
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
        if (!(ctor.name in window))
          Object.defineProperty(window, ctor.name, { value: ctor, configurable: true, writable: true });
      }

      // Retain disconnected ports to restore listeners when a piano returns.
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
      function stop(current) {
        if (!current || session !== current) return;
        session = undefined;
        post({ action: 'close', token: current.token }).catch(() => {});
        update([]);
      }
      addEventListener('pagehide', () => stop(session), true);
      async function listen(current) {
        try {
          while (session === current) {
            const events = await post({ action: 'next', token: current.token });
            for (const event of events) {
              if (session !== current) return;
              if (event.inputs) {
                update(event.inputs);
                continue;
              }
              const port = access.inputs.get(event.id);
              if (port?.connection === 'open')
                port.dispatchEvent(new MIDIMessageEvent('midimessage', {
                  data: new Uint8Array(event.data)
                }));
            }
          }
        } catch {
          stop(current);
        }
      }
      async function connect(current) {
        try {
          const result = await post({ action: 'request', token: current.token });
          if (session !== current) throw new Error('AbortError');
          update(result.inputs);
          listen(current);
          return access;
        } catch (error) {
          stop(current);
          const name = ['NotAllowedError', 'AbortError', 'InvalidStateError']
            .find(value => String(error).includes(value)) ?? 'InvalidStateError';
          throw new DOMException('MIDI input access was not granted.', name);
        }
      }
      Object.defineProperty(Navigator.prototype, 'requestMIDIAccess', {
        configurable: true, writable: true,
        async value(options) {
          if (options?.sysex)
            throw new DOMException('System exclusive messages are unavailable.', 'NotSupportedError');
          if (!session) {
            session = { token: uuid() };
            session.ready = connect(session);
          }
          return session.ready;
        }
      });
    })();
    """#
}
