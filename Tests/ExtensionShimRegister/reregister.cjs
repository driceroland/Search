// Scripts taken out and put back as they were (React Developer Tools, at
// every start of its worker) never reach WebKit again: each time they did,
// every tab was sent them once more and the main process kept the copies.
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const assert = require('node:assert/strict');
const source = fs.readFileSync(path.join(__dirname, '../../Sources/Search/ExtensionShims.swift'), 'utf8');
const script = source.split('nonisolated static let script = #"""\n')[1].split('\n    """#')[0]
  .replace(/\\#\([A-Za-z.]+\)/g, '');
const harness = fs.readFileSync(path.join(__dirname, '../ExtensionWorkerRecovery/shim-harness.js'), 'utf8');

// WebKit's scripting, as it answers: the world read back in lower case,
// Chrome's error for an id it doesn't hold.
function webkit() {
  const held = [];
  const calls = [];
  return {
    held, calls,
    api: {
      registerContentScripts(scripts) {
        calls.push(['register', scripts.map((s) => s.id)]);
        for (const s of scripts) if (held.some((h) => h.id === s.id)) return Promise.reject(new Error(`Duplicate script ID '${s.id}'`));
        held.push(...scripts.map((s) => ({ ...s })));
        return Promise.resolve();
      },
      updateContentScripts(scripts) { calls.push(['update', scripts.map((s) => s.id)]); return Promise.resolve(); },
      unregisterContentScripts(filter) {
        const ids = filter && filter.ids;
        calls.push(['unregister', ids ? [...ids] : 'all']);
        if (ids) for (const id of ids) if (!held.some((h) => h.id === id)) return Promise.reject(new Error(`Nonexistent script ID '${id}'`));
        for (let i = held.length - 1; i >= 0; i--) if (!ids || ids.includes(held[i].id)) held.splice(i, 1);
        return Promise.resolve();
      },
      getRegisteredContentScripts(filter) {
        const ids = filter && filter.ids;
        return Promise.resolve(held.filter((s) => !ids || ids.includes(s.id))
          .map((s) => ({ ...s, js: [...s.js], ...(s.world ? { world: s.world.toLowerCase() } : {}) })));
      },
    },
  };
}
function start({ background = true, age = 0 } = {}) {
  const fixture = vm.runInNewContext(harness + '\nrecoveryFixture', { console });
  const state = fixture(false);
  const kit = webkit();
  state.root.chrome.scripting = kit.api;
  const context = vm.createContext(state.root);
  const own = vm.runInContext('globalThis', context);
  if (background) state.root.chrome.extension = { getBackgroundPage: () => own };
  vm.runInContext(script, context);
  state.now += age;
  const fire = () => { for (const t of state.timers.splice(0)) t.callback(); };
  return { scripting: state.root.chrome.scripting, kit, fire };
}
// React Developer Tools' list, as its worker registers it.
const react = [
  { id: 'proxy', js: ['build/proxy.js'], matches: ['<all_urls>'], persistAcrossSessions: true, runAt: 'document_start', world: 'ISOLATED' },
  { id: 'hook', js: ['build/installHook.js'], matches: ['<all_urls>'], persistAcrossSessions: true, runAt: 'document_start', world: 'MAIN' },
];
const ids = (list) => JSON.stringify(list.map((s) => s.id));
const settled = () => new Promise((resolve) => setImmediate(resolve));

(async () => {
  {
    const { scripting, kit, fire } = start();
    await scripting.registerContentScripts(react);
    kit.calls.length = 0;
    // A worker's start, again and again.
    for (let n = 0; n < 3; n++) {
      await scripting.unregisterContentScripts();
      await scripting.registerContentScripts(react);
      fire();
      await settled();
    }
    assert.equal(JSON.stringify(kit.calls), '[]', 'nothing sent to WebKit: ' + JSON.stringify(kit.calls));
    assert.equal(ids(await scripting.getRegisteredContentScripts()), ids(react));
    assert.equal(JSON.stringify((await scripting.getRegisteredContentScripts()).map((s) => s.js)),
      JSON.stringify([['build/proxy.js'], ['build/installHook.js']]));
    console.log('PASS scripts unregistered and registered again as they were never reach WebKit again');
  }
  {
    const { scripting, kit, fire } = start();
    await scripting.registerContentScripts(react);
    kit.calls.length = 0;
    await scripting.unregisterContentScripts();
    const changed = [{ ...react[0], matches: ['https://example.com/*'] }];
    await scripting.registerContentScripts(changed);
    assert.equal(JSON.stringify(kit.calls), JSON.stringify([['unregister', ['proxy', 'hook']], ['register', ['proxy']]]));
    assert.equal(JSON.stringify(kit.held.map((s) => [s.id, s.matches])), JSON.stringify([['proxy', ['https://example.com/*']]]));
    fire();
    console.log('PASS a script registered again with a change is taken out first and registered as changed; one not registered again goes');
  }
  {
    const { scripting, kit, fire } = start();
    await scripting.registerContentScripts(react);
    kit.calls.length = 0;
    await scripting.unregisterContentScripts({ ids: ['hook'] });
    fire();
    await settled();
    assert.equal(JSON.stringify(kit.calls), JSON.stringify([['unregister', ['hook']]]));
    assert.equal(ids(kit.held), '["proxy"]');
    console.log('PASS a script unregistered and not registered again goes once the turn is over');
  }
  {
    const { scripting, kit } = start();
    await scripting.registerContentScripts(react);
    await assert.rejects(scripting.unregisterContentScripts({ ids: ['nope'] }), /Nonexistent script ID 'nope'/);
    await scripting.unregisterContentScripts({ ids: ['hook'] });
    await assert.rejects(scripting.unregisterContentScripts({ ids: ['hook'] }), /Nonexistent script ID 'hook'/);
    await assert.rejects(scripting.updateContentScripts([{ id: 'hook', matches: ['<all_urls>'] }]).then(() => {
      if (!kit.held.some((s) => s.id === 'hook')) throw new Error('hook updated after it went');
    }), /hook updated after it went/);
    console.log('PASS ids it does not hold, or already took out, get WebKit\'s own answer, and an update comes after the removal');
  }
  {
    const { scripting, kit } = start();
    await scripting.registerContentScripts(react);
    kit.calls.length = 0;
    const answered = await new Promise((resolve) => scripting.unregisterContentScripts(() => resolve('called')));
    assert.equal(answered, 'called');
    const again = await new Promise((resolve) => scripting.registerContentScripts(react, () => resolve('called')));
    assert.equal(again, 'called');
    assert.equal(JSON.stringify(kit.calls), '[]');
    console.log('PASS the callback forms are answered too');
  }
  {
    const { scripting, kit } = start();
    await scripting.registerContentScripts(react);
    kit.calls.length = 0;
    await scripting.unregisterContentScripts();
    assert.equal(ids(await scripting.getRegisteredContentScripts()), '[]');
    assert.equal(ids(kit.held), '[]');
    console.log('PASS read in between, they are gone, from WebKit too');
  }
  {
    // Not waited for, as some extensions write it.
    const { scripting, kit, fire } = start();
    await scripting.registerContentScripts(react);
    kit.calls.length = 0;
    scripting.unregisterContentScripts();
    await scripting.registerContentScripts(react);
    fire();
    await settled();
    assert.equal(ids(kit.held), ids(react));
    scripting.unregisterContentScripts();
    await scripting.registerContentScripts([{ ...react[0], runAt: 'document_idle' }]);
    fire();
    await settled();
    assert.equal(JSON.stringify(kit.held.map((s) => [s.id, s.runAt])), JSON.stringify([['proxy', 'document_idle']]));
    console.log('PASS registered without waiting for the unregister, in the order asked');
  }
  {
    // One that differs, or a field not compared: the list goes whole.
    const { scripting, kit } = start();
    await scripting.registerContentScripts(react);
    await scripting.unregisterContentScripts();
    kit.calls.length = 0;
    await scripting.registerContentScripts([react[0], { ...react[1], cssOrigin: 'user' }]);
    assert.equal(JSON.stringify(kit.calls), JSON.stringify([['unregister', ['proxy', 'hook']], ['register', ['proxy', 'hook']]]));
    // And back: what is there has an origin the new one doesn't name.
    kit.calls.length = 0;
    await scripting.unregisterContentScripts();
    await scripting.registerContentScripts(react);
    assert.equal(JSON.stringify(kit.calls), JSON.stringify([['unregister', ['proxy', 'hook']], ['register', ['proxy', 'hook']]]));
    console.log('PASS with one that differs, WebKit gets the whole list');
  }
  for (const [what, how] of [['a popup, which may close at once', { background: false }], ['a background started a while ago', { age: 6000 }]]) {
    const { scripting, kit } = start(how);
    await scripting.registerContentScripts(react);
    kit.calls.length = 0;
    const going = scripting.unregisterContentScripts();
    assert.equal(JSON.stringify(kit.calls), JSON.stringify([['unregister', 'all']]));
    await going;
    assert.equal(ids(kit.held), '[]');
    console.log(`PASS from ${what}, an unregister reaches WebKit at once`);
  }
})().catch((e) => { console.error(e); process.exit(1); });
