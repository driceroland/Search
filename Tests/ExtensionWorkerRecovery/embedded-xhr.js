// Run: node Tests/ExtensionWorkerRecovery/embedded-xhr.js
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../../Sources/Search/ExtensionShims.swift'), 'utf8');
const start = '        if (embedded && typeof root.XMLHttpRequest === "function") {';
const end = '      // The same loss meets a worker';
const block = source.slice(source.indexOf(start), source.indexOf(end)).trimEnd();
const shim = new vm.Script(block.slice(0, block.lastIndexOf('\n')));
const location = { href: 'chrome-extension://fixture/panel.html', origin: 'chrome-extension://fixture' };
const api = 'https://api.example.test/account';
const token = 'Bearer fixture';

class ProgressEvent extends Event {}
class Document {}
class NativeXHR extends EventTarget {
  #state = 0;
  timeout = 0;
  responseType = '';
  withCredentials = false;
  nativeSends = [];
  get upload() { return {}; }
  get readyState() { return this.#state; }
  open() { this.#state = 1; }
  setRequestHeader() {}
  send(body) {
    if (this.nativeSends.length) throw new DOMException('Already sent', 'InvalidStateError');
    this.nativeSends.push(body);
    this.dispatchEvent(new Event('loadend'));
  }
  abort() { this.#state = 0; }
}

function fixture({ embedded = true, answer = () => new Response('{"ok":true}') } = {}) {
  const root = { XMLHttpRequest: NativeXHR };
  const requests = [];
  shim.runInNewContext({
    root, embedded, location, URL, Headers, AbortController, DOMException, Document, Event, ProgressEvent,
    setTimeout, clearTimeout, TextDecoder, Blob,
    throughBrowser(url, init, fallback, xhr) {
      requests.push({ url, init, xhr });
      return answer(fallback);
    },
  });
  return { req: new root.XMLHttpRequest(), requests, native: root.XMLHttpRequest === NativeXHR };
}

function open(req, { url = api, async = true, header = token, type = '', method = 'POST' } = {}) {
  req.open(method, url, async);
  req.responseType = type;
  if (header !== null) req.setRequestHeader('authorization', header);
}

function next(req, event = 'loadend') {
  return new Promise(resolve => req.addEventListener(event, resolve, { once: true }));
}

async function main() {
  assert.equal(fixture({ embedded: false }).native, true, 'top-level extension pages keep WebKit XHR');
  const nativeCases = {
    'explicit browser credentials': req => { open(req); req.withCredentials = true; },
    'synchronous request': req => open(req, { async: false }),
    'missing Authorization header': req => open(req, { header: null }),
    'empty Authorization header': req => open(req, { header: '' }),
    'document response': req => open(req, { type: 'document' }),
    'extension resource': req => open(req, { url: 'chrome-extension://fixture/private.json' }),
    'observed upload': req => { open(req); void req.upload; },
    'explicit URL login': req => { req.open('POST', api, true, 'fixture', 'fixture'); req.setRequestHeader('authorization', token); },
  };
  for (const [name, configure] of Object.entries(nativeCases)) {
    const { req, requests } = fixture();
    configure(req);
    req.send('body');
    assert.deepEqual(req.nativeSends, ['body'], name);
    assert.equal(requests.length, 0, name);
  }
  for (const [type, expected] of [['', '{"ok":true}'], ['text', '{"ok":true}'], ['json', true], ['arraybuffer', 11], ['blob', 11]]) {
    const { req, requests } = fixture();
    open(req, { type });
    const end = next(req);
    req.send('body');
    await end;
    assert.equal(req.status, 200);
    const value = type === 'json' ? req.response.ok :
      type === 'arraybuffer' ? req.response.byteLength : type === 'blob' ? req.response.size : req.responseText;
    assert.equal(value, expected, type);
    assert.equal(requests.length, 1);
    assert.equal(requests[0].xhr, true);
    assert.equal(requests[0].init.credentials, 'omit');
    assert.equal(requests[0].init.headers.get('authorization'), token);
    assert.equal(req.nativeSends.length, 0);
  }
  {
    const { req, requests } = fixture({ answer: fallback => fallback() });
    open(req);
    const end = next(req);
    req.send('body');
    await end;
    assert.deepEqual(req.nativeSends, ['body']);
    assert.throws(() => req.send(), { name: 'InvalidStateError' });
    assert.equal(requests.length, 1, 'a declined request falls back exactly once');
  }
  {
    const { req } = fixture({ answer: () => Promise.reject(new TypeError('network error')) });
    open(req);
    const error = next(req, 'error');
    req.send('body');
    await error;
    assert.equal(req.status, 0);
    assert.equal(req.nativeSends.length, 0, 'an attempted POST is never replayed');
  }
  for (const reason of ['abort', 'timeout']) {
    let finish;
    const { req, requests } = fixture({ answer: () => new Promise(resolve => { finish = resolve; }) });
    open(req);
    if (reason === 'timeout') req.timeout = 10;
    const event = next(req, reason);
    req.send();
    if (reason === 'abort') req.abort();
    await event;
    finish(null);
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(requests[0].init.signal.aborted, true, reason);
    assert.equal(req.nativeSends.length, 0, reason);
    assert.equal(req.status, 0, reason);
  }
  console.log('Embedded XHR routing and lifecycle matrix passed');
}
main().catch(error => { console.error(error); process.exitCode = 1; });
