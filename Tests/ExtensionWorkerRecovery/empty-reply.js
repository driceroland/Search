// An extension page's message that a lost worker answers with nothing is
// sent again once the worker is back, and only then (see "an empty answer
// to one of the extension's own pages" in ExtensionShims.swift).
// Run: node Tests/ExtensionWorkerRecovery/empty-reply.js [shim.swift]
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');
const source = fs.readFileSync(process.argv[2] || path.join(__dirname, '../../Sources/Search/ExtensionShims.swift'), 'utf8');
const block = (text, name) => text.split('static let ' + name + ' = #"""\n')[1].split('\n    """#')[0];
// The shim as Swift writes it: its interpolations filled in.
const devtools = fs.readFileSync(path.join(__dirname, '../../Sources/Search/ExtensionDevtools.swift'), 'utf8');
const script = block(source, 'script')
  .replaceAll('\\#(storageGuard)', block(source, 'storageGuard'))
  .replaceAll('\\#(ExtensionDevtools.shim)', block(devtools, 'shim'))
  .replaceAll('\\#(guardMark)', source.match(/static let guardMark = "([^"]*)"/)[1])
  .replaceAll('\\#(guardFile)', source.match(/static let guardFile = "([^"]*)"/)[1]);
const harness = fs.readFileSync(path.join(__dirname, 'shim-harness.js'), 'utf8');
const fixture = vm.runInNewContext(harness + '\nrecoveryFixture', { console });

// worker: "dead" answers everything with nothing; "alive" answers the ping
// and the extension's own message; "silent" answers the ping only.
// revives: what the worker is after background.revive (wake leaves it be).
function load(worker, revives = 'alive') {
  const state = fixture(false);
  state.worker = worker;
  state.sent = [];
  const proto = Object.getPrototypeOf(state.runtime);
  proto.sendMessage = function (...args) {
    const message = typeof args[0] === 'string' ? args[1] : args[0];
    if (message && message.__searchPing) return Promise.resolve(state.worker === 'dead' ? undefined : 'pong');
    if (message && Object.keys(message).some(k => k.startsWith('__search'))) return Promise.resolve(undefined);
    state.sent.push(message);
    return Promise.resolve(state.worker === 'alive' ? { type: 'success', echo: message.type } : undefined);
  };
  const native = state.runtime.sendNativeMessage;
  state.runtime.sendNativeMessage = (application, message) => {
    if (message.api === 'background.revive') state.worker = revives;
    return native(application, message);
  };
  vm.runInNewContext(script.replaceAll('__SEARCH_WORKER_GENERATION__', '0'), state.root);
  return state;
}

const drain = async () => { for (let i = 0; i < 60; i++) await Promise.resolve(); };
// The fixture keeps timers; run them in order of delay until the answer lands.
async function settle(state, promise) {
  let done = false, value;
  promise.then(v => { done = true; value = v; });
  for (let round = 0; round < 200 && !done; round++) {
    await drain();
    if (done) break;
    const due = state.timers.splice(0).sort((a, b) => a.delay - b.delay);
    if (due.length) { state.now += due[0].delay; due[0].callback(); state.timers.push(...due.slice(1)); }
  }
  assert.ok(done, 'the answer came');
  return value;
}

let passed = 0;
async function test(name, run) { await run(); console.log('PASS ' + name); passed++; }
(async () => {
  await test('a lost worker brought back answers the message that found it gone', async () => {
    const state = load('dead');
    const reply = await settle(state, state.runtime.sendMessage(state.runtime.id, { type: 'CLIENT_INIT' }));
    assert.deepEqual(reply, { type: 'success', echo: 'CLIENT_INIT' });
    assert.equal(state.sent.length, 2, 'sent once to the lost worker, once to the new one');
    assert.ok(state.calls.includes('background.wake'));
    assert.ok(state.calls.includes('background.revive'));
  });
  await test('a running worker that says nothing is not sent the message again', async () => {
    const state = load('silent');
    const reply = await settle(state, state.runtime.sendMessage({ type: 'FIRE_AND_FORGET' }));
    assert.equal(reply, undefined);
    assert.equal(state.sent.length, 1);
    assert.ok(!state.calls.includes('background.revive'));
  });
  await test('a worker that never comes back leaves the page an empty answer, sent once', async () => {
    const state = load('dead', 'dead');
    const reply = await settle(state, state.runtime.sendMessage({ type: 'CLIENT_INIT' }));
    assert.equal(reply, undefined);
    assert.equal(state.sent.length, 1);
  });
  await test('messages that found it gone together share one recovery', async () => {
    const state = load('dead');
    const both = Promise.all([state.runtime.sendMessage({ type: 'A' }), state.runtime.sendMessage({ type: 'B' })]);
    const [a, b] = await settle(state, both);
    assert.equal(a.echo, 'A');
    assert.equal(b.echo, 'B');
    assert.equal(state.calls.filter(c => c === 'background.revive').length, 1);
  });
  await test('callback form gets the answer from the worker brought back', async () => {
    const state = load('dead');
    const reply = await settle(state, new Promise(resolve => state.runtime.sendMessage({ type: 'CB' }, resolve)));
    assert.equal(reply.echo, 'CB');
  });
  await test("another extension's silence wakes nothing here", async () => {
    const state = load('dead');
    const reply = await settle(state, state.runtime.sendMessage('other-extension-id', { type: 'HELLO' }));
    assert.equal(reply, undefined);
    assert.ok(!state.calls.includes('background.revive'));
  });
  console.log(passed + ' passed');
})().catch(error => { console.error(error); process.exit(1); });
