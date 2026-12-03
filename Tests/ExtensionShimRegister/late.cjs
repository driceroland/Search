// chrome.scripting that comes later, from an optional permission granted
// while the worker runs, is mended once the permission is added: what is
// registered then reads back as registered (idea 1601, Trellus).
// Run: node Tests/ExtensionShimRegister/late.cjs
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
const events = () => {
  const listeners = new Set();
  return { addListener: (f) => listeners.add(f), removeListener: (f) => listeners.delete(f), hasListener: (f) => listeners.has(f),
    fire: (...args) => [...listeners].forEach((f) => f(...args)) };
};
const onAdded = events();
state.root.chrome.permissions = {
  onAdded, onRemoved: events(),
  contains: () => Promise.resolve(true), request: () => Promise.resolve(true),
  getAll: () => Promise.resolve({ permissions: [], origins: [] }), remove: () => Promise.resolve(true),
};
vm.runInNewContext(script, state.root);
assert.equal(state.root.chrome.scripting, undefined);
// Granted: WebKit's namespace shows up, as WebKit names worlds.
const held = [];
state.root.chrome.scripting = {
  registerContentScripts(scripts) { held.push(...scripts); return Promise.resolve(); },
  updateContentScripts() { return Promise.resolve(); },
  getRegisteredContentScripts() {
    return Promise.resolve(held.map((s) => ({ ...s, js: [...s.js], ...(s.world ? { world: s.world.toLowerCase() } : {}) })));
  },
};
onAdded.fire({ permissions: ['scripting'], origins: [] });
(async () => {
  const scripting = state.root.chrome.scripting;
  await scripting.registerContentScripts([
    { id: 'intercept', js: ['parallel-embedded.js'], matches: ['https://app.example.com/*'], world: 'MAIN', runAt: 'document_start' },
    { id: 'dialer', js: ['dialer.js'], matches: ['https://app.example.com/*'] },
  ]);
  assert.equal(JSON.stringify(held.map((s) => s.js)), JSON.stringify([['search-passkeys.js', 'parallel-embedded.js'], ['search-shim-content.js', 'dialer.js']]));
  const read = await scripting.getRegisteredContentScripts();
  assert.equal(JSON.stringify(read.map((s) => [s.id, s.js, s.world || ''])),
    JSON.stringify([['intercept', ['parallel-embedded.js'], 'MAIN'], ['dialer', ['dialer.js'], '']]));
  // Added again: mended once, not twice.
  onAdded.fire({ permissions: ['scripting'], origins: [] });
  await scripting.registerContentScripts([{ id: 'again', js: ['a.js'], matches: ['https://app.example.com/*'] }]);
  assert.equal(JSON.stringify(held[2].js), JSON.stringify(['search-shim-content.js', 'a.js']));
  console.log('PASS chrome.scripting granted later is mended once the permission is added');
})().catch((e) => { console.error(e); process.exit(1); });
