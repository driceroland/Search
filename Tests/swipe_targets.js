// node --expose-gc Tests/swipe_targets.js
// Keep the actual swipe listener alive after a gesture, as a long-lived
// document does. Nothing should keep a removed scroller alive with it.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '../Sources/Search/Swipe.swift'), 'utf8');
const script = source.match(/static let watch = """\n([\s\S]*?)\n    """/)[1];
assert.ok(global.gc, 'Run with node --expose-gc');

function swipe(nested) {
  const listeners = new Map(), timers = new Set(), replies = [];
  const window = {
    addEventListener: (type, fn) => listeners.set(type, fn),
    removeEventListener: type => listeners.delete(type),
    webkit: { messageHandlers: { officeScroll: { postMessage: m => replies.push(m.side) } } }
  };
  vm.runInNewContext(script, {
    window, document: { documentElement: {} }, getComputedStyle: el => el,
    setTimeout(fn) { timers.add(fn); return fn; },
    clearTimeout: fn => timers.delete(fn)
  });

  // At the inner edge. An outer box partway along can take the
  // gesture immediately, otherwise the decision waits for a scroll.
  const box = { nodeType: 1, overflowX: 'auto', scrollWidth: 600, clientWidth: 300, scrollLeft: 0 };
  if (nested) box.parentElement = { ...box, scrollLeft: 100 };
  window.__officeSwipeArm(500);
  listeners.get('wheel')({ target: box, deltaX: -20, deltaY: 0 });
  window.__officeSwipeArm(0);
  assert.deepEqual(replies, nested ? ['taken'] : []);
  for (const check of timers) check();
  timers.clear();
  assert.deepEqual(replies, [nested ? 'taken' : 'free']);
  return { window, target: new WeakRef(box) };
}

const pages = [swipe(false), swipe(true)];
// A newly created WeakRef keeps its target through the current job.
setImmediate(() => {
  global.gc();
  for (const page of pages) {
    assert.equal(page.target.deref(), undefined, 'last scroll area still retained');
    page.window.__officeSwipeArm(0);
  }
});
