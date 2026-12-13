/* Pixmark editor. Talks to the Windows host through chrome.webview messages. */
(function () {
  'use strict';
  const C = window.PixCore;
  const $ = (id) => document.getElementById(id);

  // ---------- Host bridge ----------
  const bridge = window.chrome && window.chrome.webview;
  function send(message) { if (bridge) bridge.postMessage(message); }

  // ---------- State ----------
  const baseCv = $('base'), annCv = $('ann'), stage = $('stage'), sheet = $('sheet');
  const bctx = baseCv.getContext('2d', { willReadFrequently: false });
  const actx = annCv.getContext('2d');

  let base = null;               // { canvas, w, h }  the picture without annotations
  let anns = [];                 // annotations, in drawing order
  let tool = 'arrow';
  let color = C.SWATCHES[0];
  let widthUnits = 4;            // slider value; real width is widthUnits * scale image pixels
  let filled = false;
  let scale = 1;                 // screen scale of the capture (1 = 96 dpi)
  let zoom = 1;
  let fitMode = true;
  let selected = null;
  let dragging = null;           // current pointer interaction
  let cropRegion = null;
  let textBox = null;            // active <textarea> editor
  let prefs = { escCopies: false, autoCopy: false };
  let rev = 0, exportedRev = 0;
  let pendingClose = false;
  let modifiedSent = false;
  let loaded = false;

  const history = C.createHistory(40, 192 * 1024 * 1024, (b) => b.w * b.h * 4);

  const measureCtx = document.createElement('canvas').getContext('2d');
  function measure(line, size) {
    measureCtx.font = '700 ' + size + 'px "Segoe UI", system-ui, sans-serif';
    return measureCtx.measureText(line).width;
  }
  const bnds = (a) => C.bounds(a, measure);

  // ---------- Icons ----------
  const ICONS = {
    select: '<path d="M5 3l14 8-6 2-3 6z"/>',
    arrow: '<path d="M5 19L19 5M9 5h10v10"/>',
    line: '<path d="M5 19L19 5"/>',
    rect: '<rect x="4" y="6" width="16" height="12" rx="1"/>',
    ellipse: '<ellipse cx="12" cy="12" rx="8" ry="6"/>',
    text: '<path d="M5 6V4h14v2M12 4v16M9 20h6"/>',
    counter: '<circle cx="12" cy="12" r="8"/><path d="M10.5 10l1.5-1.5V15"/>',
    draw: '<path d="M4 17c3-8 5-8 6-3s3 4 5-1 3-4 5-2"/>',
    highlight: '<path d="M9 17l-4 3h5l1-1M14 4l6 6-8 8-6-6z"/>',
    blur: '<path d="M12 3s6 6.5 6 11a6 6 0 01-12 0c0-4.500 6-11 6-11z"/>',
    pixelate: '<path d="M4 4h6v6H4zM14 4h6v6h-6zM9 14h6v6H9z"/>',
    redact: '<rect x="3" y="8" width="18" height="8" rx="1" fill="currentColor"/>',
    crop: '<path d="M6 2v14a2 2 0 002 2h14M2 6h14a2 2 0 012 2v14"/>',
    undo: '<path d="M9 7L4 12l5 5M4 12h10a6 6 0 010 12" transform="translate(0 -3)"/>',
    redo: '<path d="M15 7l5 5-5 5M20 12H10a6 6 0 000 12" transform="translate(0 -3)"/>',
    fill: '<rect x="4" y="5" width="16" height="14" rx="2" fill="currentColor" fill-opacity=".35"/>',
    ocr: '<path d="M4 8V5a1 1 0 011-1h3M16 4h3a1 1 0 011 1v3M20 16v3a1 1 0 01-1 1h-3M8 20H5a1 1 0 01-1-1v-3M8 9h8M12 9v7"/>',
    pin: '<path d="M9 4h6l-1 6 3 3H7l3-3zM12 13v7"/>'
  };
  const svg = (name) => '<svg viewBox="0 0 24 24" aria-hidden="true">' + (ICONS[name] || '') + '</svg>';

  function buildToolbar() {
    const tools = $('tools');
    for (const t of C.TOOLS) {
      const b = document.createElement('button');
      b.className = 'icon';
      b.dataset.tool = t.id;
      b.setAttribute('role', 'radio');
      b.title = t.title + ' (' + t.key.toUpperCase() + ')';
      b.setAttribute('aria-label', t.title);
      b.innerHTML = svg(t.id);
      b.addEventListener('click', () => setTool(t.id));
      tools.appendChild(b);
    }
    const sw = $('swatches');
    C.SWATCHES.forEach((hex, i) => {
      const b = document.createElement('button');
      b.style.background = hex;
      b.dataset.color = hex;
      b.setAttribute('role', 'radio');
      b.title = ['Red', 'Orange', 'Yellow', 'Green', 'Blue', 'Purple', 'Black', 'White'][i];
      b.setAttribute('aria-label', b.title);
      b.addEventListener('click', () => setColor(hex));
      sw.appendChild(b);
    });
    $('undo').innerHTML = svg('undo');
    $('redo').innerHTML = svg('redo');
    $('fill').innerHTML = svg('fill');
    $('ocr').innerHTML = svg('ocr');
    $('pin').innerHTML = svg('pin');
  }

  function refreshToolbar() {
    for (const b of $('tools').children) b.setAttribute('aria-checked', String(b.dataset.tool === tool));
    for (const b of $('swatches').children) b.setAttribute('aria-checked', String(b.dataset.color === color));
    $('fill').setAttribute('aria-pressed', String(filled));
    $('undo').disabled = !history.canUndo;
    $('redo').disabled = !history.canRedo;
    const def = C.TOOLS.find((t) => t.id === tool);
    $('hint').textContent = def ? def.hint : '';
  }

  // ---------- Toast ----------
  let toastTimer = 0;
  function toast(text, ms) {
    const el = $('toast');
    el.textContent = text;
    el.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { el.hidden = true; }, ms || 1800);
  }

  // ---------- Loading ----------
  function loadImage(url) {
    return new Promise((resolve, reject) => {
      const img = new Image();
      // The picture is served from another virtual host; without this the canvas could not be exported.
      img.crossOrigin = 'anonymous';
      img.onload = () => resolve(img);
      img.onerror = () => reject(new Error('Could not load the picture'));
      img.src = url;
    });
  }

  async function open(msg) {
    const img = await loadImage(msg.url);
    const cv = document.createElement('canvas');
    cv.width = img.naturalWidth; cv.height = img.naturalHeight;
    cv.getContext('2d').drawImage(img, 0, 0);
    img.src = '';
    base = { canvas: cv, w: cv.width, h: cv.height };
    scale = Math.max(1, msg.scale || 1);
    prefs = Object.assign(prefs, msg.prefs || {});
    if (msg.tool && C.TOOLS.some((t) => t.id === msg.tool)) tool = msg.tool;
    if (msg.width) { widthUnits = msg.width; $('size').value = String(widthUnits); }
    anns = []; selected = null; cropRegion = null; rev = 0; exportedRev = 0; modifiedSent = false;
    history.clear();
    applyBase();
    loaded = true;
    fitZoom();
    refreshToolbar();
    render();
    send({ t: 'opened', width: base.w, height: base.h });
  }

  function applyBase() {
    baseCv.width = annCv.width = base.w;
    baseCv.height = annCv.height = base.h;
    bctx.clearRect(0, 0, base.w, base.h);
    bctx.drawImage(base.canvas, 0, 0);
    $('info').textContent = base.w + ' × ' + base.h;
  }

  // ---------- Zoom ----------
  function setZoom(z, keepFit) {
    zoom = Math.min(8, Math.max(0.1, z));
    if (!keepFit) fitMode = false;
    const w = Math.round(base.w * zoom), h = Math.round(base.h * zoom);
    for (const cv of [baseCv, annCv]) { cv.style.width = w + 'px'; cv.style.height = h + 'px'; }
    $('zoomLabel').textContent = Math.round(zoom * 100) + '%';
  }
  function fitZoom() {
    fitMode = true;
    const aw = Math.max(100, stage.clientWidth - 56), ah = Math.max(100, stage.clientHeight - 56);
    setZoom(Math.min(1, aw / base.w, ah / base.h), true);
  }

  // ---------- Rendering ----------
  const tmp = document.createElement('canvas');

  function pxWidth() { return widthUnits * scale; }

  function drawArrowHead(ctx, a) {
    const ang = Math.atan2(a.y2 - a.y1, a.x2 - a.x1);
    const len = Math.max(14 * scale, a.width * 4.5), spread = 0.5;
    ctx.beginPath();
    ctx.moveTo(a.x2, a.y2);
    ctx.lineTo(a.x2 - len * Math.cos(ang - spread), a.y2 - len * Math.sin(ang - spread));
    ctx.lineTo(a.x2 - len * Math.cos(ang + spread), a.y2 - len * Math.sin(ang + spread));
    ctx.closePath();
    ctx.fill();
  }

  function contrast(hex) {
    const n = parseInt(hex.slice(1), 16);
    const r = (n >> 16) & 255, g = (n >> 8) & 255, b = n & 255;
    return (0.299 * r + 0.587 * g + 0.114 * b) / 255 > 0.65 ? '#000000' : '#ffffff';
  }

  function drawAnn(ctx, a) {
    ctx.save();
    ctx.lineCap = 'round'; ctx.lineJoin = 'round';
    ctx.strokeStyle = a.color; ctx.fillStyle = a.color; ctx.lineWidth = a.width;
    const r = C.normRect({ x: a.x1, y: a.y1 }, { x: a.x2, y: a.y2 });
    switch (a.kind) {
      case 'line':
        ctx.beginPath(); ctx.moveTo(a.x1, a.y1); ctx.lineTo(a.x2, a.y2); ctx.stroke();
        break;
      case 'arrow': {
        const ang = Math.atan2(a.y2 - a.y1, a.x2 - a.x1);
        const len = Math.max(14 * scale, a.width * 4.5);
        // Stop the shaft inside the head so a thick line does not poke out of the tip.
        ctx.beginPath(); ctx.moveTo(a.x1, a.y1);
        ctx.lineTo(a.x2 - Math.cos(ang) * len * 0.6, a.y2 - Math.sin(ang) * len * 0.6); ctx.stroke();
        drawArrowHead(ctx, a);
        break;
      }
      case 'rect':
        if (a.filled) ctx.fillRect(r.x, r.y, r.w, r.h); else ctx.strokeRect(r.x, r.y, r.w, r.h);
        break;
      case 'ellipse':
        ctx.beginPath(); ctx.ellipse(r.x + r.w / 2, r.y + r.h / 2, r.w / 2, r.h / 2, 0, 0, Math.PI * 2);
        if (a.filled) ctx.fill(); else ctx.stroke();
        break;
      case 'highlight':
        ctx.globalAlpha = 0.4; ctx.fillRect(r.x, r.y, r.w, r.h);
        break;
      case 'redact':
        ctx.fillStyle = '#000'; ctx.fillRect(r.x, r.y, r.w, r.h);
        break;
      case 'blur':
        ctx.beginPath(); ctx.rect(r.x, r.y, r.w, r.h); ctx.clip();
        ctx.filter = 'blur(' + Math.max(4, Math.round(9 * scale)) + 'px)';
        ctx.drawImage(baseCv, 0, 0);
        break;
      case 'pixelate': {
        const block = Math.max(4, Math.round(10 * scale));
        const sw = Math.max(1, Math.ceil(r.w / block)), sh = Math.max(1, Math.ceil(r.h / block));
        tmp.width = sw; tmp.height = sh;
        const t = tmp.getContext('2d');
        t.imageSmoothingEnabled = true;
        t.drawImage(baseCv, r.x, r.y, r.w, r.h, 0, 0, sw, sh);
        ctx.beginPath(); ctx.rect(r.x, r.y, r.w, r.h); ctx.clip();
        ctx.imageSmoothingEnabled = false;
        ctx.drawImage(tmp, 0, 0, sw, sh, r.x, r.y, sw * block, sh * block);
        break;
      }
      case 'draw': {
        const pts = a.points || [];
        if (!pts.length) break;
        ctx.beginPath(); ctx.moveTo(pts[0].x, pts[0].y);
        if (pts.length === 1) { ctx.lineTo(pts[0].x + 0.01, pts[0].y); }
        for (let i = 1; i < pts.length - 1; i++) {
          const mx = (pts[i].x + pts[i + 1].x) / 2, my = (pts[i].y + pts[i + 1].y) / 2;
          ctx.quadraticCurveTo(pts[i].x, pts[i].y, mx, my);
        }
        if (pts.length > 1) ctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y);
        ctx.stroke();
        break;
      }
      case 'counter': {
        const rad = C.counterRadius(a);
        ctx.beginPath(); ctx.arc(a.x1, a.y1, rad, 0, Math.PI * 2); ctx.fill();
        ctx.fillStyle = contrast(a.color);
        ctx.font = '700 ' + Math.round(rad * 1.1) + 'px "Segoe UI", system-ui, sans-serif';
        ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
        ctx.fillText(String(a.number), a.x1, a.y1 + rad * 0.05);
        break;
      }
      case 'text': {
        const size = C.fontSize(a), pad = size * 0.25;
        const b = bnds(a);
        if (a.filled) {
          ctx.beginPath();
          if (ctx.roundRect) ctx.roundRect(b.x, b.y, b.w, b.h, size * 0.2); else ctx.rect(b.x, b.y, b.w, b.h);
          ctx.fill();
          ctx.fillStyle = contrast(a.color);
        }
        ctx.font = '700 ' + size + 'px "Segoe UI", system-ui, sans-serif';
        ctx.textBaseline = 'top';
        String(a.text).split('\n').forEach((line, i) => ctx.fillText(line, a.x1 + pad, a.y1 + pad + i * size * 1.25));
        break;
      }
    }
    ctx.restore();
  }

  function drawOverlay(ctx) {
    const hs = 5 / zoom;
    if (selected && anns.includes(selected)) {
      const b = bnds(selected);
      ctx.save();
      ctx.lineWidth = 1 / zoom; ctx.setLineDash([5 / zoom, 4 / zoom]); ctx.strokeStyle = '#5059e6';
      ctx.strokeRect(b.x - 3 / zoom, b.y - 3 / zoom, b.w + 6 / zoom, b.h + 6 / zoom);
      ctx.setLineDash([]); ctx.fillStyle = '#fff'; ctx.strokeStyle = '#5059e6';
      for (const h of C.handles(selected)) { ctx.beginPath(); ctx.rect(h.x - hs, h.y - hs, hs * 2, hs * 2); ctx.fill(); ctx.stroke(); }
      ctx.restore();
    }
    if (cropRegion) {
      const r = cropRegion;
      ctx.save();
      ctx.fillStyle = 'rgba(0,0,0,.55)';
      ctx.beginPath(); ctx.rect(0, 0, base.w, base.h); ctx.rect(r.x, r.y, r.w, r.h);
      ctx.fill('evenodd');
      ctx.strokeStyle = '#fff'; ctx.lineWidth = 1.5 / zoom; ctx.strokeRect(r.x, r.y, r.w, r.h);
      ctx.restore();
      const label = Math.round(r.w) + ' × ' + Math.round(r.h);
      ctx.save();
      const fs = 13 / zoom;
      ctx.font = '600 ' + fs + 'px "Segoe UI", system-ui, sans-serif';
      const tw = ctx.measureText(label).width + 12 / zoom;
      ctx.fillStyle = 'rgba(0,0,0,.78)';
      ctx.fillRect(r.x, Math.max(0, r.y - fs * 1.9), tw, fs * 1.7);
      ctx.fillStyle = '#fff'; ctx.textBaseline = 'middle';
      ctx.fillText(label, r.x + 6 / zoom, Math.max(0, r.y - fs * 1.9) + fs * 0.85);
      ctx.restore();
    }
  }

  let queued = false;
  function render() {
    if (queued) return;
    queued = true;
    requestAnimationFrame(() => {
      queued = false;
      if (!base) return;
      actx.clearRect(0, 0, base.w, base.h);
      for (const a of anns) if (a !== (textBox && textBox.ann)) drawAnn(actx, a);
      drawOverlay(actx);
    });
  }

  // ---------- History ----------
  function snapshot() { return { base: base, anns: JSON.stringify(anns) }; }
  function restore(step) {
    const changed = step.base !== base;
    base = step.base;
    anns = JSON.parse(step.anns);
    selected = null; cropRegion = null;
    if (changed) { applyBase(); setZoom(zoom, true); if (fitMode) fitZoom(); }
  }
  /** Call with the snapshot taken before a change, after the change is done. */
  function commit(before) {
    history.push(before, snapshot());
    rev++;
    if (!modifiedSent) { modifiedSent = true; send({ t: 'modified' }); }
    refreshToolbar();
  }
  function undo() {
    if (textBox) return;
    const step = history.undo(snapshot());
    if (!step) return;
    restore(step); rev++; refreshToolbar(); render();
  }
  function redo() {
    if (textBox) return;
    const step = history.redo(snapshot());
    if (!step) return;
    restore(step); rev++; refreshToolbar(); render();
  }
  const isDirty = () => history.canUndo && rev !== exportedRev;

  // ---------- Tools ----------
  function setTool(id) {
    finishText();
    if (id !== 'crop') cropRegion = null;
    tool = id;
    if (id !== 'select') selected = null;
    annCv.style.cursor = id === 'select' ? 'default' : 'crosshair';
    refreshToolbar(); render();
    send({ t: 'tool', tool: id });
  }
  // Restyling the selected object in quick succession (a slider or colour wheel) is one undo step.
  let restyleAnn = null, restyleAt = 0;
  function restyle(change) {
    if (!selected || textBox) return;
    const now = performance.now();
    if (restyleAnn === selected && now - restyleAt < 800) { change(selected); rev++; }
    else { const before = snapshot(); change(selected); commit(before); }
    restyleAnn = selected; restyleAt = now;
  }

  function setColor(hex) {
    color = hex;
    $('custom').value = hex;
    if (selected && selected.color !== hex) restyle((a) => { a.color = hex; });
    if (textBox) textBox.el.style.color = hex;
    refreshToolbar(); render();
  }

  function pt(e) {
    const r = annCv.getBoundingClientRect();
    return { x: (e.clientX - r.left) * base.w / r.width, y: (e.clientY - r.top) * base.h / r.height };
  }
  const clampPt = (p) => ({ x: Math.min(Math.max(p.x, 0), base.w), y: Math.min(Math.max(p.y, 0), base.h) });

  function topHit(p) {
    const tol = 6 / zoom;
    for (let i = anns.length - 1; i >= 0; i--) if (C.hit(anns[i], p, tol, measure)) return anns[i];
    return null;
  }
  function handleAt(p) {
    if (!selected) return null;
    const tol = 9 / zoom;
    for (const h of C.handles(selected)) if (Math.abs(h.x - p.x) <= tol && Math.abs(h.y - p.y) <= tol) return h.id;
    return null;
  }

  function newAnn(kind, p) {
    return { kind, x1: p.x, y1: p.y, x2: p.x, y2: p.y, color, width: pxWidth(), filled, text: '', number: 1, points: [] };
  }

  function onDown(e) {
    if (!base || e.button !== 0) return;
    if (textBox) finishText();
    annCv.setPointerCapture(e.pointerId);
    const p = clampPt(pt(e));
    const before = snapshot();
    if (tool === 'select') {
      const h = handleAt(p);
      if (h) { dragging = { mode: 'handle', id: h, before }; return; }
      const hitAnn = topHit(p);
      selected = hitAnn;
      if (hitAnn) {
        if (e.detail === 2 && hitAnn.kind === 'text') { startText(hitAnn, null); return; }
        dragging = { mode: 'move', last: p, before, moved: false };
      }
      render();
      return;
    }
    if (tool === 'crop') { dragging = { mode: 'crop', origin: p }; cropRegion = { x: p.x, y: p.y, w: 0, h: 0 }; return; }
    if (tool === 'text') { startText(null, p); return; }
    if (tool === 'counter') {
      const a = newAnn('counter', p);
      a.number = C.nextNumber(anns);
      anns.push(a); selected = null;
      commit(before); render();
      return;
    }
    const a = newAnn(tool, p);
    if (tool === 'draw') a.points = [p];
    anns.push(a);
    dragging = { mode: 'draw', ann: a, origin: p, before };
    render();
  }

  function onMove(e) {
    if (!base) return;
    const p = clampPt(pt(e));
    $('info').textContent = base.w + ' × ' + base.h + '   ·   ' + Math.round(p.x) + ', ' + Math.round(p.y);
    if (!dragging) {
      if (tool === 'select') annCv.style.cursor = handleAt(p) ? 'nwse-resize' : (topHit(p) ? 'move' : 'default');
      return;
    }
    if (dragging.mode === 'draw') {
      const a = dragging.ann;
      if (a.kind === 'draw') { a.points.push(p); }
      else {
        let q = p;
        if (e.shiftKey && C.LINE_KINDS.includes(a.kind)) q = C.snap45(dragging.origin, p);
        else if (e.shiftKey && (a.kind === 'rect' || a.kind === 'ellipse')) q = C.squareOff(dragging.origin, p);
        a.x2 = q.x; a.y2 = q.y;
      }
    } else if (dragging.mode === 'move' && selected) {
      const dx = p.x - dragging.last.x, dy = p.y - dragging.last.y;
      if (dx || dy) { C.move(selected, dx, dy); dragging.last = p; dragging.moved = true; }
    } else if (dragging.mode === 'handle' && selected) {
      let q = p;
      if (e.shiftKey && C.LINE_KINDS.includes(selected.kind)) q = C.snap45(dragging.id === 'p1' ? { x: selected.x2, y: selected.y2 } : { x: selected.x1, y: selected.y1 }, p);
      C.dragHandle(selected, dragging.id, q);
      dragging.moved = true;
    } else if (dragging.mode === 'crop') {
      cropRegion = C.normRect(dragging.origin, p);
    }
    render();
  }

  function onUp(e) {
    if (!dragging) return;
    const d = dragging;
    dragging = null;
    try { annCv.releasePointerCapture(e.pointerId); } catch (err) { /* already released */ }
    if (d.mode === 'draw') {
      const a = d.ann;
      const tiny = a.kind !== 'draw' && Math.hypot(a.x2 - a.x1, a.y2 - a.y1) < 4;
      if (tiny) { anns.splice(anns.indexOf(a), 1); }
      else {
        if (!C.LINE_KINDS.includes(a.kind) && a.kind !== 'draw') { /* shapes keep drag order; bounds() normalises */ }
        selected = null;
        commit(d.before);
      }
    } else if ((d.mode === 'move' || d.mode === 'handle') && d.moved) {
      commit(d.before);
    } else if (d.mode === 'crop') {
      if (!cropRegion || cropRegion.w < 4 || cropRegion.h < 4) cropRegion = null;
    }
    render();
  }

  // ---------- Text ----------
  function startText(existing, p) {
    const before = snapshot();
    const a = existing || newAnn('text', p);
    const el = document.createElement('textarea');
    const size = C.fontSize(a);
    el.value = a.text;
    el.style.left = (a.x1 * zoom) + 'px';
    el.style.top = (a.y1 * zoom) + 'px';
    el.style.fontSize = (size * zoom) + 'px';
    el.style.color = a.color;
    el.style.padding = (size * 0.25 * zoom) + 'px';
    el.style.minWidth = (size * 4 * zoom) + 'px';
    el.rows = Math.max(1, a.text.split('\n').length);
    el.setAttribute('aria-label', 'Annotation text');
    sheet.appendChild(el);
    textBox = { el, ann: a, before, isNew: !existing };
    selected = a;
    const fit = () => {
      el.style.height = 'auto'; el.style.width = 'auto';
      el.rows = Math.max(1, el.value.split('\n').length);
      el.style.width = Math.max(size * 4 * zoom, el.scrollWidth + 4) + 'px';
      el.style.height = (el.scrollHeight + 2) + 'px';
    };
    el.addEventListener('input', fit);
    el.addEventListener('keydown', (ev) => {
      ev.stopPropagation();
      if ((ev.key === 'Enter' && (ev.ctrlKey || ev.metaKey)) || ev.key === 'Escape') { ev.preventDefault(); finishText(); }
    });
    el.addEventListener('blur', () => setTimeout(finishText, 0));
    fit();
    el.focus();
    setTimeout(() => { if (textBox && textBox.el === el) el.focus(); }, 0);
    render();
  }

  function finishText() {
    if (!textBox) return;
    const { el, ann, before, isNew } = textBox;
    textBox = null;
    const value = el.value.replace(/\s+$/, '');
    el.remove();
    if (!value) {
      const i = anns.indexOf(ann);
      if (!isNew && i >= 0) { anns.splice(i, 1); selected = null; commit(before); }
      render();
      return;
    }
    const changed = isNew || ann.text !== value;
    ann.text = value;
    if (isNew) anns.push(ann);
    if (changed) commit(before);
    render();
  }

  // ---------- Crop ----------
  function applyCrop() {
    if (!cropRegion || !base) return;
    const r = {
      x: Math.round(cropRegion.x), y: Math.round(cropRegion.y),
      w: Math.round(cropRegion.w), h: Math.round(cropRegion.h)
    };
    if (r.w < 2 || r.h < 2) return;
    const before = snapshot();
    const cv = document.createElement('canvas');
    cv.width = r.w; cv.height = r.h;
    cv.getContext('2d').drawImage(base.canvas, r.x, r.y, r.w, r.h, 0, 0, r.w, r.h);
    base = { canvas: cv, w: r.w, h: r.h };
    for (const a of anns) C.move(a, -r.x, -r.y);
    cropRegion = null; selected = null;
    applyBase(); fitZoom();
    commit(before);
    render();
  }

  // ---------- Export ----------
  function composite() {
    const cv = document.createElement('canvas');
    cv.width = base.w; cv.height = base.h;
    const ctx = cv.getContext('2d');
    ctx.drawImage(base.canvas, 0, 0);
    // blur and pixelate read the base canvas element on screen, so draw into a context that shares it.
    const shownSelection = selected;
    selected = null;
    for (const a of anns) drawAnnOn(ctx, a);
    selected = shownSelection;
    return cv;
  }

  /** Draws one annotation onto another canvas. Effects read from that canvas's own picture. */
  function drawAnnOn(ctx, a) {
    if (a.kind === 'blur' || a.kind === 'pixelate') {
      // Use the untouched base as the source, not the partly annotated target.
      const src = base.canvas;
      const r = C.normRect({ x: a.x1, y: a.y1 }, { x: a.x2, y: a.y2 });
      ctx.save();
      ctx.beginPath(); ctx.rect(r.x, r.y, r.w, r.h); ctx.clip();
      if (a.kind === 'blur') {
        ctx.filter = 'blur(' + Math.max(4, Math.round(9 * scale)) + 'px)';
        ctx.drawImage(src, 0, 0);
      } else {
        const block = Math.max(4, Math.round(10 * scale));
        const sw = Math.max(1, Math.ceil(r.w / block)), sh = Math.max(1, Math.ceil(r.h / block));
        tmp.width = sw; tmp.height = sh;
        const t = tmp.getContext('2d');
        t.drawImage(src, r.x, r.y, r.w, r.h, 0, 0, sw, sh);
        ctx.imageSmoothingEnabled = false;
        ctx.drawImage(tmp, 0, 0, sw, sh, r.x, r.y, sw * block, sh * block);
      }
      ctx.restore();
      return;
    }
    drawAnn(ctx, a);
  }

  function finishAll() { finishText(); }

  function pngData() {
    finishAll();
    const cv = composite();
    const data = cv.toDataURL('image/png');
    cv.width = cv.height = 0;
    return data;
  }

  function doCopy(silent) {
    send({ t: 'copy', png: pngData() });
    exportedRev = rev;
    if (!silent) toast('Copied to clipboard');
  }
  function doSave(as, thenClose) { send({ t: 'save', png: pngData(), as: !!as, thenClose: !!thenClose }); }
  function doPin() { send({ t: 'pin', png: pngData() }); toast('Pinned to the screen'); }
  function doOcr() { send({ t: 'ocr', png: pngData() }); toast('Reading text…'); }

  // ---------- Close flow ----------
  function showModal(show) {
    $('modal').hidden = !show;
    if (show) { send({ t: 'prompting' }); $('mCopy').focus(); }
  }
  function closeNow() { send({ t: 'closeNow' }); }

  function beforeClose() {
    finishAll();
    if (!isDirty()) { closeNow(); return; }
    showModal(true);
  }

  // ---------- Host messages ----------
  function onHost(e) {
    const m = e.data;
    if (!m || typeof m !== 'object') return;
    switch (m.t) {
      case 'load': open(m).catch((err) => { toast(err.message, 4000); send({ t: 'openFailed', message: String(err.message) }); }); break;
      case 'toast': toast(m.text, m.ms); break;
      case 'saved':
        exportedRev = rev;
        toast('Saved ' + (m.name || ''));
        if (pendingClose || m.thenClose) { pendingClose = false; closeNow(); }
        break;
      case 'saveFailed': pendingClose = false; toast(m.text || 'Could not save', 4000); break;
      case 'beforeClose': beforeClose(); break;
    }
  }

  // ---------- Wiring ----------
  function wire() {
    // Without this the click that places text moves focus away from the new text box and closes it.
    annCv.addEventListener('mousedown', (e) => e.preventDefault());
    annCv.addEventListener('pointerdown', onDown);
    annCv.addEventListener('pointermove', onMove);
    annCv.addEventListener('pointerup', onUp);
    annCv.addEventListener('pointercancel', onUp);
    annCv.addEventListener('contextmenu', (e) => e.preventDefault());

    $('undo').addEventListener('click', undo);
    $('redo').addEventListener('click', redo);
    $('fill').addEventListener('click', () => {
      filled = !filled;
      if (selected && (selected.kind === 'rect' || selected.kind === 'ellipse' || selected.kind === 'text')) {
        restyle((a) => { a.filled = filled; });
      }
      refreshToolbar(); render();
    });
    $('size').addEventListener('input', (e) => {
      widthUnits = Number(e.target.value);
      send({ t: 'width', width: widthUnits });
      if (selected) { restyle((a) => { a.width = pxWidth(); }); render(); }
    });
    $('custom').addEventListener('input', (e) => setColor(e.target.value));
    $('copy').addEventListener('click', () => doCopy(false));
    $('save').addEventListener('click', () => doSave(false));
    $('saveas').addEventListener('click', () => doSave(true));
    $('pin').addEventListener('click', doPin);
    $('ocr').addEventListener('click', doOcr);
    $('zoomIn').addEventListener('click', () => setZoom(zoom * 1.25));
    $('zoomOut').addEventListener('click', () => setZoom(zoom / 1.25));
    $('zoomLabel').addEventListener('click', fitZoom);
    window.addEventListener('resize', () => { if (base && fitMode) fitZoom(); });
    stage.addEventListener('wheel', (e) => {
      if (!e.ctrlKey || !base) return;
      e.preventDefault();
      setZoom(zoom * (e.deltaY < 0 ? 1.1 : 1 / 1.1));
    }, { passive: false });

    $('mCopy').addEventListener('click', () => { doCopy(true); showModal(false); closeNow(); });
    $('mSave').addEventListener('click', () => { showModal(false); pendingClose = true; doSave(false, true); });
    $('mCancel').addEventListener('click', () => showModal(false));
    $('mDiscard').addEventListener('click', () => { showModal(false); closeNow(); });

    window.addEventListener('keydown', onKey);
    if (bridge) bridge.addEventListener('message', onHost);
  }

  function onKey(e) {
    if (!base || textBox) return;
    if (!$('modal').hidden) { if (e.key === 'Escape') showModal(false); return; }
    const ctrl = e.ctrlKey || e.metaKey;
    const k = e.key.toLowerCase();
    if (ctrl) {
      if (k === 'z' && !e.shiftKey) { e.preventDefault(); undo(); }
      else if (k === 'y' || (k === 'z' && e.shiftKey)) { e.preventDefault(); redo(); }
      else if (k === 'c') { e.preventDefault(); doCopy(false); }
      else if (k === 's') { e.preventDefault(); doSave(e.shiftKey); }
      else if (k === 'd' && selected) {
        e.preventDefault();
        const before = snapshot();
        const copy = C.clone(selected);
        C.move(copy, 14 * scale, 14 * scale);
        if (copy.kind === 'counter') copy.number = C.nextNumber(anns);
        anns.push(copy); selected = copy; commit(before); render();
      }
      else if (k === '0') { e.preventDefault(); fitZoom(); }
      else if (k === '1') { e.preventDefault(); setZoom(1); }
      else if (k === '=' || k === '+') { e.preventDefault(); setZoom(zoom * 1.25); }
      else if (k === '-') { e.preventDefault(); setZoom(zoom / 1.25); }
      return;
    }
    if (e.key === 'Delete' || e.key === 'Backspace') {
      if (selected) {
        e.preventDefault();
        const before = snapshot();
        anns.splice(anns.indexOf(selected), 1); selected = null; commit(before); render();
      }
      return;
    }
    if (e.key === 'Enter' && cropRegion) { e.preventDefault(); applyCrop(); return; }
    if (e.key === 'Escape') {
      e.preventDefault();
      if (cropRegion) { cropRegion = null; render(); return; }
      if (selected) { selected = null; render(); return; }
      if (prefs.escCopies) doCopy(true);
      send({ t: 'close' });
      return;
    }
    if (e.key.startsWith('Arrow') && selected) {
      e.preventDefault();
      const step = (e.shiftKey ? 10 : 1) * scale;
      const before = snapshot();
      C.move(selected, e.key === 'ArrowLeft' ? -step : e.key === 'ArrowRight' ? step : 0, e.key === 'ArrowUp' ? -step : e.key === 'ArrowDown' ? step : 0);
      commit(before); render();
      return;
    }
    const def = C.TOOLS.find((t) => t.key === k);
    if (def && !e.altKey) { setTool(def.id); }
  }

  buildToolbar();
  wire();
  annCv.style.cursor = 'crosshair';
  refreshToolbar();

  // Hooks for the host and for tests.
  window.Pix = {
    open, setTool, setColor, undo, redo, applyCrop, composite, pngData,
    get state() { return { tool, anns, base: base && { w: base.w, h: base.h }, rev, dirty: isDirty(), zoom, selected, depth: history.depth }; },
    deliver: onHost
  };
  send({ t: 'ready' });
})();
