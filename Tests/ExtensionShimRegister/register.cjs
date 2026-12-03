const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const assert = require('node:assert/strict');
const source = fs.readFileSync(path.join(__dirname, '../../Sources/Search/ExtensionShims.swift'), 'utf8');
const script = source.split('nonisolated static let script = #"""\n')[1].split('\n    """#')[0]
  // Swift's interpolations, as the app fills them: here, left empty.
  .replace(/\\#\([A-Za-z.]+\)/g, '');
const harness = fs.readFileSync(path.join(__dirname, '../ExtensionWorkerRecovery/shim-harness.js'), 'utf8');
const fixture = vm.runInNewContext(harness + '\nrecoveryFixture', { console });
const state = fixture(false);
const seen = [];
// What WebKit holds: each registration as it reached WebKit, and one of
// Search's own for chrome.userScripts.
const held = [{ id: 'search-us-1', js: ['_search/us-1.js'], matches: ['*://*/*'] }];
state.root.chrome.scripting = {
  registerContentScripts(scripts) { seen.push(['register', scripts]); held.push(...scripts); return Promise.resolve(); },
  updateContentScripts(scripts) { seen.push(['update', scripts]); return Promise.resolve(); },
  getRegisteredContentScripts(filter) {
    const ids = filter && filter.ids;
    // WebKit names the world in lower case, and only when one was given.
    return Promise.resolve(held.filter((s) => !ids || ids.includes(s.id))
      .map((s) => ({ ...s, js: [...s.js], ...(s.world ? { world: s.world.toLowerCase() } : {}) })));
  },
};
vm.runInNewContext(script, state.root);
const scripting = state.root.chrome.scripting;
scripting.registerContentScripts([
  { id: 'isolated', js: ['page.js'] },
  { id: 'main', js: ['page.js'], world: 'MAIN' },
  { id: 'again', js: ['search-shim-content.js', 'page.js'] },
  { id: 'older', js: ['search-shim.js', 'page.js'] },
]);
scripting.updateContentScripts([{ id: 'plain', js: ['page.js'] }]);
const js = (name) => seen.find((entry) => entry[0] === name)[1].map((script) => script.js);
assert.equal(JSON.stringify(js('register')), JSON.stringify([
  ['search-shim-content.js', 'page.js'],
  ['search-passkeys.js', 'page.js'],
  ['search-shim-content.js', 'page.js'],
  ['search-shim-content.js', 'page.js'],
]));
assert.equal(JSON.stringify(js('update')), JSON.stringify([['search-passkeys.js', 'search-shim-content.js', 'page.js']]));
console.log('PASS runtime content scripts get the content shim, and the page world gets only the passkey patch');

// Read back as registered (idea 1601): Trellus compares the js lists, and
// took Search's files in front for a registration that failed.
(async () => {
  const all = await scripting.getRegisteredContentScripts();
  assert.equal(JSON.stringify(all.map((s) => [s.id, s.js])), JSON.stringify([
    ['isolated', ['page.js']], ['main', ['page.js']], ['again', ['page.js']], ['older', ['page.js']],
  ]));
  const some = await scripting.getRegisteredContentScripts({ ids: ['main', 'search-us-1'] });
  assert.equal(JSON.stringify(some.map((s) => [s.id, s.js, s.world])), JSON.stringify([['main', ['page.js'], 'MAIN']]));
  const called = await new Promise((resolve) => scripting.getRegisteredContentScripts({ ids: ['isolated'] }, resolve));
  assert.equal(JSON.stringify(called.map((s) => s.js)), JSON.stringify([['page.js']]));
  console.log('PASS getRegisteredContentScripts reads back what the extension registered, without Search\'s files or user scripts, its world named as in Chrome');
})().catch((e) => { console.error(e); process.exit(1); });
