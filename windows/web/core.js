/* Pixmark core: small pure functions shared by the editor and its tests. No DOM access in here. */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.PixCore = factory();
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  const TOOLS = [
    { id: 'select',   key: 'v', title: 'Select',        hint: 'Click an object to move it. Drag its handles to resize. Delete removes it.' },
    { id: 'arrow',    key: 'a', title: 'Arrow',         hint: 'Drag to draw an arrow. Shift snaps to 45°.' },
    { id: 'line',     key: 'l', title: 'Line',          hint: 'Drag to draw a line. Shift snaps to 45°.' },
    { id: 'rect',     key: 'r', title: 'Rectangle',     hint: 'Drag to draw a rectangle. Shift makes a square.' },
    { id: 'ellipse',  key: 'o', title: 'Oval',          hint: 'Drag to draw an oval. Shift makes a circle.' },
    { id: 'text',     key: 't', title: 'Text',          hint: 'Click to type. Ctrl+Enter or click away to finish.' },
    { id: 'counter',  key: 'n', title: 'Step counter',  hint: 'Click to place the next numbered step.' },
    { id: 'draw',     key: 'd', title: 'Freehand',      hint: 'Drag to draw freehand.' },
    { id: 'highlight',key: 'h', title: 'Highlighter',   hint: 'Drag over what you want to highlight.' },
    { id: 'blur',     key: 'b', title: 'Blur',          hint: 'Drag over an area to blur it. For passwords use Redact.' },
    { id: 'pixelate', key: 'x', title: 'Pixelate',      hint: 'Drag over an area to pixelate it. For passwords use Redact.' },
    { id: 'redact',   key: 'e', title: 'Redact',        hint: 'Drag over something to cover it completely.' },
    { id: 'crop',     key: 'c', title: 'Crop',          hint: 'Drag the part to keep, then press Enter.' }
  ];

  const SWATCHES = ['#ff3b30', '#ff9500', '#ffcc00', '#34c759', '#0a84ff', '#af52de', '#111111', '#ffffff'];

  const RECT_KINDS = ['rect', 'ellipse', 'highlight', 'blur', 'pixelate', 'redact'];
  const LINE_KINDS = ['line', 'arrow'];

  function normRect(a, b) {
    return { x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), w: Math.abs(a.x - b.x), h: Math.abs(a.y - b.y) };
  }

  /** Moves b so the segment a→b lies on a multiple of 45°. */
  function snap45(a, b) {
    const dx = b.x - a.x, dy = b.y - a.y;
    const len = Math.hypot(dx, dy);
    if (len === 0) return { x: b.x, y: b.y };
    const step = Math.PI / 4;
    const angle = Math.round(Math.atan2(dy, dx) / step) * step;
    return { x: a.x + Math.cos(angle) * len, y: a.y + Math.sin(angle) * len };
  }

  /** Moves b so the box a→b is a square. */
  function squareOff(a, b) {
    const side = Math.max(Math.abs(b.x - a.x), Math.abs(b.y - a.y));
    return { x: a.x + (b.x >= a.x ? side : -side), y: a.y + (b.y >= a.y ? side : -side) };
  }

  function distToSegment(p, a, b) {
    const dx = b.x - a.x, dy = b.y - a.y;
    const len2 = dx * dx + dy * dy;
    const t = len2 === 0 ? 0 : Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2));
    return Math.hypot(p.x - a.x - t * dx, p.y - a.y - t * dy);
  }

  function fontSize(a) { return 10 + a.width * 3; }
  function counterRadius(a) { return 8 + a.width * 2.2; }

  /** Bounding box of an annotation in image pixels. `measure` returns the text width for a font size. */
  function bounds(a, measure) {
    switch (a.kind) {
      case 'text': {
        const size = fontSize(a);
        const lines = String(a.text || '').split('\n');
        let w = 0;
        for (const line of lines) w = Math.max(w, measure ? measure(line, size) : line.length * size * 0.6);
        const pad = size * 0.25;
        return { x: a.x1, y: a.y1, w: w + pad * 2, h: lines.length * size * 1.25 + pad * 2 };
      }
      case 'counter': {
        const r = counterRadius(a);
        return { x: a.x1 - r, y: a.y1 - r, w: r * 2, h: r * 2 };
      }
      case 'draw': {
        if (!a.points || !a.points.length) return { x: a.x1, y: a.y1, w: 0, h: 0 };
        let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
        for (const p of a.points) { x0 = Math.min(x0, p.x); y0 = Math.min(y0, p.y); x1 = Math.max(x1, p.x); y1 = Math.max(y1, p.y); }
        return { x: x0 - a.width, y: y0 - a.width, w: x1 - x0 + a.width * 2, h: y1 - y0 + a.width * 2 };
      }
      default:
        return normRect({ x: a.x1, y: a.y1 }, { x: a.x2, y: a.y2 });
    }
  }

  function inRect(p, r, pad) {
    return p.x >= r.x - pad && p.x <= r.x + r.w + pad && p.y >= r.y - pad && p.y <= r.y + r.h + pad;
  }

  function hit(a, p, tol, measure) {
    const reach = tol + (a.width || 0) / 2;
    switch (a.kind) {
      case 'line':
      case 'arrow':
        return distToSegment(p, { x: a.x1, y: a.y1 }, { x: a.x2, y: a.y2 }) <= reach;
      case 'rect':
      case 'ellipse': {
        const r = bounds(a);
        if (!inRect(p, r, reach)) return false;
        if (a.filled) return true;
        const inner = { x: r.x + reach, y: r.y + reach, w: r.w - reach * 2, h: r.h - reach * 2 };
        return !(inner.w > 0 && inner.h > 0 && inRect(p, inner, 0));
      }
      case 'draw': {
        const pts = a.points || [];
        if (pts.length === 1) return Math.hypot(p.x - pts[0].x, p.y - pts[0].y) <= reach;
        for (let i = 1; i < pts.length; i++) if (distToSegment(p, pts[i - 1], pts[i]) <= reach) return true;
        return false;
      }
      default:
        return inRect(p, bounds(a, measure), tol);
    }
  }

  /** Corner or end-point handles, in image pixels. */
  function handles(a) {
    if (LINE_KINDS.includes(a.kind)) return [{ x: a.x1, y: a.y1, id: 'p1' }, { x: a.x2, y: a.y2, id: 'p2' }];
    if (RECT_KINDS.includes(a.kind)) {
      const r = bounds(a);
      return [
        { x: r.x, y: r.y, id: 'nw' }, { x: r.x + r.w, y: r.y, id: 'ne' },
        { x: r.x + r.w, y: r.y + r.h, id: 'se' }, { x: r.x, y: r.y + r.h, id: 'sw' }
      ];
    }
    return [];
  }

  /** Applies a handle drag to the annotation in place. */
  function dragHandle(a, id, p) {
    if (id === 'p1') { a.x1 = p.x; a.y1 = p.y; return; }
    if (id === 'p2') { a.x2 = p.x; a.y2 = p.y; return; }
    const r = bounds(a);
    let x0 = r.x, y0 = r.y, x1 = r.x + r.w, y1 = r.y + r.h;
    if (id === 'nw') { x0 = p.x; y0 = p.y; }
    if (id === 'ne') { x1 = p.x; y0 = p.y; }
    if (id === 'se') { x1 = p.x; y1 = p.y; }
    if (id === 'sw') { x0 = p.x; y1 = p.y; }
    a.x1 = x0; a.y1 = y0; a.x2 = x1; a.y2 = y1;
  }

  function move(a, dx, dy) {
    a.x1 += dx; a.y1 += dy;
    if (typeof a.x2 === 'number') { a.x2 += dx; a.y2 += dy; }
    if (a.points) a.points = a.points.map(function (q) { return { x: q.x + dx, y: q.y + dy }; });
  }

  function clone(a) { return JSON.parse(JSON.stringify(a)); }

  function nextNumber(list) {
    let max = 0;
    for (const a of list) if (a.kind === 'counter' && a.number > max) max = a.number;
    return max + 1;
  }

  /**
   * Undo history. Each step is { base, anns } where `base` is a picture reference shared between
   * steps until a crop or rotation replaces it, and `anns` is a JSON string. `size(base)` gives bytes.
   * The history keeps at most `limit` steps and at most `budget` bytes of distinct pictures.
   */
  function createHistory(limit, budget, size) {
    const undo = [];
    const redo = [];
    function bytes(current) {
      const seen = new Set();
      let total = 0;
      for (const s of undo.concat(redo, [current])) {
        if (s && s.base && !seen.has(s.base)) { seen.add(s.base); total += size(s.base); }
      }
      return total;
    }
    return {
      push(step, current) {
        undo.push(step);
        redo.length = 0;
        while (undo.length > limit) undo.shift();
        while (undo.length > 3 && bytes(current) > budget) undo.shift();
      },
      undo(current) {
        if (!undo.length) return null;
        redo.push(current);
        return undo.pop();
      },
      redo(current) {
        if (!redo.length) return null;
        undo.push(current);
        return redo.pop();
      },
      get canUndo() { return undo.length > 0; },
      get canRedo() { return redo.length > 0; },
      get depth() { return undo.length; },
      clear() { undo.length = 0; redo.length = 0; }
    };
  }

  function pad(n, len) { return String(n).padStart(len || 2, '0'); }

  const BAD_NAME = /[\\/:*?"<>|\u0000-\u001f]/g;

  /** Expands {date}, {time} and {n} in a file name template and removes characters Windows cannot use. */
  function fileName(template, when, counter) {
    const d = when || new Date();
    const date = d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate());
    const time = pad(d.getHours()) + '.' + pad(d.getMinutes()) + '.' + pad(d.getSeconds());
    let name = String(template || 'Pixmark {date} {time}')
      .replace(/\{date\}/g, date).replace(/\{time\}/g, time).replace(/\{n\}/g, String(counter || 1))
      .replace(BAD_NAME, '-').trim().replace(/[. ]+$/, '');
    if (!name) name = 'Pixmark ' + date;
    if (/^(con|prn|aux|nul|com\d|lpt\d)$/i.test(name)) name = '_' + name;
    return name.slice(0, 120);
  }

  const KEY_NAMES = { ' ': 'Space', Escape: 'Esc', ArrowUp: 'Up', ArrowDown: 'Down', ArrowLeft: 'Left', ArrowRight: 'Right', PrintScreen: 'PrtSc' };

  /** Turns a keydown event into a shortcut { ctrl, alt, shift, win, key } or null while only modifiers are held. */
  function shortcutFromEvent(e) {
    const k = e.key;
    if (['Control', 'Shift', 'Alt', 'Meta', 'AltGraph'].includes(k)) return null;
    let key = KEY_NAMES[k] || (k.length === 1 ? k.toUpperCase() : k);
    return { ctrl: !!e.ctrlKey, alt: !!e.altKey, shift: !!e.shiftKey, win: !!e.metaKey, key };
  }

  function formatShortcut(s) {
    if (!s) return 'Not set';
    return [s.ctrl ? 'Ctrl' : '', s.alt ? 'Alt' : '', s.shift ? 'Shift' : '', s.win ? 'Win' : '', s.key].filter(Boolean).join(' + ');
  }

  /** A shortcut needs a modifier, except for F-keys and Print Screen. Returns an error text or ''. */
  function checkShortcut(s) {
    if (!s) return '';
    const fkey = /^F([1-9]|1[0-9]|2[0-4])$/.test(s.key) || s.key === 'PrtSc';
    const mod = s.ctrl || s.alt || s.win;
    if (!mod && !fkey) return 'Add Ctrl, Alt or Win, or use a function key.';
    if (s.ctrl && !s.alt && !s.shift && !s.win && ['C', 'V', 'X', 'Z', 'Y', 'A', 'S', 'P', 'W', 'N', 'O', 'F'].includes(s.key)) {
      return 'Ctrl + ' + s.key + ' is used by most apps. Choose another.';
    }
    if (s.win && !s.ctrl && !s.alt && !s.shift) return 'Windows reserves most Win shortcuts. Add Ctrl, Alt or Shift.';
    if (s.alt && !s.ctrl && !s.shift && !s.win && ['F4', 'Tab', 'Esc', 'Space'].includes(s.key)) return 'Alt + ' + s.key + ' is reserved by Windows.';
    return '';
  }

  function sameShortcut(a, b) {
    return !!a && !!b && a.ctrl === b.ctrl && a.alt === b.alt && a.shift === b.shift && a.win === b.win && a.key === b.key;
  }

  return {
    TOOLS, SWATCHES, RECT_KINDS, LINE_KINDS,
    normRect, snap45, squareOff, distToSegment, bounds, hit, handles, dragHandle, move, clone, nextNumber,
    fontSize, counterRadius, createHistory, fileName, shortcutFromEvent, formatShortcut, checkShortcut, sameShortcut
  };
});
