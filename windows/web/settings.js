/* Pixmark settings page. The host owns the values; this page asks it to change them. */
(function () {
  'use strict';
  const C = window.PixCore;
  const $ = (id) => document.getElementById(id);
  const bridge = window.chrome && window.chrome.webview;
  const send = (m) => { if (bridge) bridge.postMessage(m); };

  const ACTIONS = [
    ['area', 'Capture area'], ['fullscreen', 'Capture full screen'], ['window', 'Capture a window'],
    ['repeat', 'Repeat last area'], ['delayed', 'Delayed capture'], ['ocr', 'Copy text from screen']
  ];

  let state = { values: {}, shortcuts: {}, folder: '', version: '' };
  let recording = null;

  function toast(text) {
    const el = $('toast'); el.textContent = text; el.hidden = false;
    clearTimeout(toast.t); toast.t = setTimeout(() => { el.hidden = true; }, 2800);
  }

  function showPane(name) {
    document.querySelectorAll('.pane').forEach((p) => { p.hidden = p.id !== name; });
    document.querySelectorAll('#nav button').forEach((b) => {
      if (b.dataset.pane === name) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current');
    });
  }

  function renderShortcuts() {
    const list = $('shortcutList');
    list.textContent = '';
    for (const [id, title] of ACTIONS) {
      const row = document.createElement('div'); row.className = 'row';
      const label = document.createElement('span'); label.className = 'text';
      const b = document.createElement('b'); b.textContent = title; label.appendChild(b);
      const btn = document.createElement('button');
      btn.className = 'key' + (state.shortcuts[id] ? '' : ' unset');
      btn.textContent = C.formatShortcut(state.shortcuts[id]);
      btn.setAttribute('aria-label', title + ' shortcut: ' + C.formatShortcut(state.shortcuts[id]) + '. Click to change.');
      btn.addEventListener('click', () => startRecording(id, btn));
      row.append(label, btn);
      list.appendChild(row);
    }
  }

  function startRecording(id, btn) {
    stopRecording();
    recording = { id, btn };
    btn.classList.add('recording');
    btn.textContent = 'Press the keys…';
    send({ t: 'pauseShortcuts' });   // lets the host stop reacting to the old keys while you type
    btn.focus();
  }

  function stopRecording() {
    if (!recording) return;
    recording = null;
    send({ t: 'resumeShortcuts' });
    renderShortcuts();
  }

  document.addEventListener('keydown', (e) => {
    if (!recording) return;
    e.preventDefault(); e.stopPropagation();
    if (e.key === 'Escape') { stopRecording(); return; }
    if (e.key === 'Backspace' || e.key === 'Delete') {
      const id = recording.id; stopRecording(); send({ t: 'setShortcut', action: id, shortcut: null }); return;
    }
    const s = C.shortcutFromEvent(e);
    if (!s) return;
    const problem = C.checkShortcut(s);
    if (problem) { toast(problem); return; }
    const id = recording.id;
    stopRecording();
    send({ t: 'setShortcut', action: id, shortcut: s });
  }, true);

  document.addEventListener('focusout', (e) => { if (recording && e.target === recording.btn) stopRecording(); });

  function previewName() {
    const name = C.fileName($('nameTemplate').value, new Date(), 1);
    $('namePreview').textContent = name + '.' + (state.values.imageFormat === 'jpg' ? 'jpg' : 'png');
  }

  function apply(data) {
    state = data;
    document.querySelectorAll('[data-key]').forEach((el) => {
      const v = state.values[el.dataset.key];
      if (el.type === 'checkbox') el.checked = !!v;
      else if (v !== undefined) el.value = String(v);
    });
    $('nameTemplate').value = state.values.nameTemplate || '';
    $('folderPath').textContent = state.folder;
    $('version').textContent = 'Version ' + state.version;
    renderShortcuts();
    previewName();
  }

  document.querySelectorAll('#nav button').forEach((b) => b.addEventListener('click', () => showPane(b.dataset.pane)));
  document.querySelectorAll('[data-key]').forEach((el) => {
    el.addEventListener('change', () => {
      let v = el.type === 'checkbox' ? el.checked : el.value;
      if (el.dataset.number) v = Number(v);
      send({ t: 'set', key: el.dataset.key, value: v });
      if (el.dataset.key === 'imageFormat') { state.values.imageFormat = v; previewName(); }
    });
  });
  $('nameTemplate').addEventListener('input', () => { previewName(); });
  $('nameTemplate').addEventListener('change', () => send({ t: 'set', key: 'nameTemplate', value: $('nameTemplate').value }));
  $('chooseFolder').addEventListener('click', () => send({ t: 'chooseFolder' }));
  $('openFolder').addEventListener('click', () => send({ t: 'openFolder' }));
  $('openHistory').addEventListener('click', () => send({ t: 'openHistory' }));
  $('clearHistory').addEventListener('click', () => send({ t: 'clearHistory' }));
  $('resetShortcuts').addEventListener('click', () => send({ t: 'resetShortcuts' }));

  if (bridge) bridge.addEventListener('message', (e) => {
    const m = e.data;
    if (!m) return;
    if (m.t === 'settings') apply(m.data);
    else if (m.t === 'toast') toast(m.text);
    else if (m.t === 'pane') showPane(m.name);
  });
  window.PixSettings = { apply, showPane, get recording() { return !!recording; } };
  send({ t: 'ready' });
})();
