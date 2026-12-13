// Run with: node --test windows/tests
const test = require('node:test');
const assert = require('node:assert');
const C = require('../web/core.js');

test('snap45 snaps to multiples of 45 degrees and keeps length', () => {
  const p = C.snap45({ x: 0, y: 0 }, { x: 100, y: 12 });
  assert.ok(Math.abs(p.y) < 1e-9);
  assert.ok(Math.abs(p.x - Math.hypot(100, 12)) < 1e-9);
  const d = C.snap45({ x: 10, y: 10 }, { x: 60, y: 70 });
  assert.ok(Math.abs((d.x - 10) - (d.y - 10)) < 1e-9);
});

test('squareOff keeps the drag direction', () => {
  assert.deepStrictEqual(C.squareOff({ x: 10, y: 10 }, { x: 40, y: -10 }), { x: 40, y: -20 });
});

test('hit testing: outline vs filled rectangle', () => {
  const r = { kind: 'rect', x1: 10, y1: 10, x2: 110, y2: 60, width: 4, filled: false };
  assert.ok(C.hit(r, { x: 10, y: 30 }, 4));
  assert.ok(!C.hit(r, { x: 60, y: 35 }, 4));
  assert.ok(C.hit({ ...r, filled: true }, { x: 60, y: 35 }, 4));
});

test('hit testing: line, freehand and text', () => {
  const l = { kind: 'line', x1: 0, y1: 0, x2: 100, y2: 0, width: 4 };
  assert.ok(C.hit(l, { x: 50, y: 5 }, 4));
  assert.ok(!C.hit(l, { x: 50, y: 30 }, 4));
  const d = { kind: 'draw', x1: 0, y1: 0, points: [{ x: 0, y: 0 }, { x: 50, y: 50 }], width: 3 };
  assert.ok(C.hit(d, { x: 25, y: 26 }, 4));
  const t = { kind: 'text', x1: 20, y1: 20, text: 'Hello', width: 4 };
  assert.ok(C.hit(t, { x: 30, y: 30 }, 4, () => 50));
  assert.ok(!C.hit(t, { x: 300, y: 300 }, 4, () => 50));
});

test('dragHandle resizes rectangles and moves line ends', () => {
  const r = { kind: 'rect', x1: 10, y1: 10, x2: 50, y2: 50, width: 2 };
  C.dragHandle(r, 'se', { x: 80, y: 90 });
  assert.deepStrictEqual([r.x1, r.y1, r.x2, r.y2], [10, 10, 80, 90]);
  C.dragHandle(r, 'nw', { x: 0, y: 5 });
  assert.deepStrictEqual([r.x1, r.y1, r.x2, r.y2], [0, 5, 80, 90]);
  const l = { kind: 'arrow', x1: 0, y1: 0, x2: 10, y2: 10, width: 2 };
  C.dragHandle(l, 'p2', { x: 30, y: 40 });
  assert.deepStrictEqual([l.x2, l.y2], [30, 40]);
});

test('move shifts every coordinate', () => {
  const a = { kind: 'draw', x1: 1, y1: 1, points: [{ x: 1, y: 1 }, { x: 2, y: 3 }] };
  C.move(a, 5, 7);
  assert.deepStrictEqual(a.points, [{ x: 6, y: 8 }, { x: 7, y: 10 }]);
  assert.strictEqual(a.x1, 6);
});

test('nextNumber counts counters only', () => {
  assert.strictEqual(C.nextNumber([]), 1);
  assert.strictEqual(C.nextNumber([{ kind: 'counter', number: 1 }, { kind: 'rect' }, { kind: 'counter', number: 4 }]), 5);
});

test('history: undo/redo order and redo cleared by a new step', () => {
  const h = C.createHistory(40, 1e9, () => 1);
  const s = (n) => ({ base: { n: 0 }, anns: String(n) });
  h.push(s(0), s(1));
  h.push(s(1), s(2));
  let step = h.undo(s(2));
  assert.strictEqual(step.anns, '1');
  assert.ok(h.canRedo);
  step = h.redo(s(1));
  assert.strictEqual(step.anns, '2');
  h.undo(s(2));
  h.push(s(1), s(9));
  assert.ok(!h.canRedo);
});

test('history: depth limit and byte budget', () => {
  const h = C.createHistory(5, 1e9, () => 1);
  const base = {};
  for (let i = 0; i < 20; i++) h.push({ base, anns: String(i) }, { base, anns: 'x' });
  assert.strictEqual(h.depth, 5);

  const big = C.createHistory(40, 250, (b) => b.bytes);
  for (let i = 0; i < 10; i++) big.push({ base: { bytes: 100 }, anns: '' }, { base: { bytes: 100 }, anns: '' });
  assert.ok(big.depth <= 4 && big.depth >= 3, 'depth ' + big.depth);
});

test('fileName expands the template and removes characters Windows rejects', () => {
  const when = new Date(2026, 11, 13, 9, 5, 7);
  assert.strictEqual(C.fileName('Pixmark {date} {time}', when), 'Pixmark 2026-12-13 09.05.07');
  assert.strictEqual(C.fileName('a:b*c?', when), 'a-b-c-');
  assert.strictEqual(C.fileName('', when), 'Pixmark 2026-12-13 09.05.07');
  assert.strictEqual(C.fileName('...', when), 'Pixmark 2026-12-13');
  assert.strictEqual(C.fileName('con', when), '_con');
  assert.strictEqual(C.fileName('shot {n}', when, 3), 'shot 3');
  assert.ok(!C.fileName('name. ', when).endsWith('.'));
});

test('shortcuts: formatting, checks and equality', () => {
  const s = C.shortcutFromEvent({ key: 's', ctrlKey: true, altKey: false, shiftKey: true, metaKey: false });
  assert.strictEqual(C.formatShortcut(s), 'Ctrl + Shift + S');
  assert.strictEqual(C.shortcutFromEvent({ key: 'Control', ctrlKey: true }), null);
  assert.strictEqual(C.checkShortcut({ ctrl: false, alt: false, shift: false, win: false, key: 'A' }) !== '', true);
  assert.strictEqual(C.checkShortcut({ ctrl: false, alt: false, shift: false, win: false, key: 'F8' }), '');
  assert.strictEqual(C.checkShortcut({ ctrl: true, alt: false, shift: false, win: false, key: 'C' }) !== '', true);
  assert.strictEqual(C.checkShortcut({ ctrl: true, alt: false, shift: true, win: false, key: 'C' }), '');
  assert.strictEqual(C.checkShortcut({ ctrl: false, alt: false, shift: false, win: false, key: 'PrtSc' }), '');
  assert.ok(C.sameShortcut(s, { ...s }));
  assert.ok(!C.sameShortcut(s, null));
});
