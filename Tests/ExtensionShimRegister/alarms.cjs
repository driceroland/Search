// alarms.create answers as Chrome's MV3 does: a promise without a callback
// (Claude's worker calls create(…).catch), the callback when one is given.
// Run: node Tests/ExtensionShimRegister/alarms.cjs
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const assert = require('node:assert/strict');
const source = fs.readFileSync(path.join(__dirname, '../../Sources/Search/ExtensionShims.swift'), 'utf8');
const script = source.split('nonisolated static let script = #"""\n')[1].split('\n    """#')[0]
  .replace(/\\#\([A-Za-z.]+\)/g, '');
const harness = fs.readFileSync(path.join(__dirname, '../ExtensionWorkerRecovery/shim-harness.js'), 'utf8');
const fixture = vm.runInNewContext(harness + '\nrecoveryFixture', { console });
const state = fixture(false);
const made = [];
// WebKit's create returns nothing.
state.root.chrome.alarms = { create(...args) { made.push(args); } };
vm.runInNewContext(script, state.root);
const alarms = state.root.chrome.alarms;
(async () => {
  const promise = alarms.create('a', { when: 1 });
  assert.equal(typeof (promise && promise.then), 'function');
  assert.equal(await promise, undefined);
  await new Promise((resolve) => alarms.create('b', { when: 2 }, resolve));
  assert.equal(JSON.stringify(made), JSON.stringify([['a', { when: 1 }], ['b', { when: 2 }]]));
  console.log('PASS alarms.create gives a promise without a callback and calls one given');
})().catch((e) => { console.error(e); process.exit(1); });
