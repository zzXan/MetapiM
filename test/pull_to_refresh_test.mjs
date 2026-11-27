import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';

function page({ rootTop = 0, nestedTop, ignore = false } = {}) {
  const listeners = new Map();
  const messages = [];
  const root = { scrollTop: rootTop };
  const scrollBox = nestedTop == null ? null : {
    scrollTop: nestedTop, scrollHeight: 900, clientHeight: 400,
    overflowY: 'auto', parentElement: root,
  };
  const target = { parentElement: scrollBox || root, closest: () => ignore };
  const document = {
    addEventListener(type, callback) {
      const handlers = listeners.get(type) || [];
      handlers.push(callback);
      listeners.set(type, handlers);
    },
    scrollingElement: root,
  };
  const window = {
    MetapiMPullRefresh: { postMessage: (message) => messages.push(message) },
    getComputedStyle: (node) => ({ overflowY: node.overflowY || 'visible' }),
  };
  const context = vm.createContext({ window, document });
  const script = readFileSync(new URL('../assets/webview/pull_to_refresh.js', import.meta.url), 'utf8');
  const install = () => vm.runInContext(script, context);
  install();
  function emit(type, x, y, fingers = 1) {
    const point = { identifier: 3, clientX: x, clientY: y };
    const event = {
      target, touches: type === 'touchend' ? [] : Array(fingers).fill(point),
      changedTouches: [point],
    };
    for (const handler of listeners.get(type) || []) handler(event);
  }
  const pull = (dx = 0, dy = 100) => {
    emit('touchstart', 80, 50);
    emit('touchmove', 80 + dx / 2, 50 + dy / 2);
    emit('touchend', 80 + dx, 50 + dy);
  };
  return { messages, pull, emit, install, root, scrollBox };
}

test('a top-edge pull refreshes once on release, even if the bridge is installed twice', () => {
  const p = page();
  p.install();
  p.emit('touchstart', 80, 50);
  p.emit('touchmove', 84, 125);
  assert.deepEqual(p.messages, []);
  p.emit('touchend', 85, 150);
  assert.deepEqual(p.messages, ['refresh']);
});

test('normal scroll, diagonal swipe, short pull, and editable gestures do not refresh', () => {
  for (const p of [page({ rootTop: 12 }), page({ nestedTop: 12 }), page({ ignore: true })]) {
    p.pull();
    assert.deepEqual(p.messages, []);
  }
  const p = page();
  p.pull(90, 95);
  p.pull(0, 50);
  p.pull(0, -120);
  assert.deepEqual(p.messages, []);
});

test('nested top-edge pull works, but multi-touch and cancelled gestures are discarded', () => {
  const p = page({ nestedTop: 0 });
  p.emit('touchstart', 80, 50);
  p.emit('touchmove', 80, 120, 2);
  p.emit('touchend', 80, 160);
  p.emit('touchstart', 80, 50);
  p.emit('touchcancel', 80, 80);
  p.emit('touchend', 80, 160);
  assert.deepEqual(p.messages, []);
  p.pull();
  assert.deepEqual(p.messages, ['refresh']);
});

test('a pull that scrolls an inner or outer scroller between press and release does not reload', () => {
  const p = page({ nestedTop: 0 });
  p.emit('touchstart', 80, 50);
  p.scrollBox.scrollTop = 90;
  p.emit('touchend', 80, 170);
  assert.deepEqual(p.messages, []);
});
