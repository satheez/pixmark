// Drives web/settings.html in headless Chrome with a fake WebView2 host.
// Run: NODE_PATH=$(npm root -g) node windows/tests/settings.e2e.js
const path = require('path'), http = require('http'), fs = require('fs');
const { chromium } = require('playwright');
const web = path.join(__dirname, '..', 'web');
const server = http.createServer((req, res) => {
  const name = req.url.split('?')[0] === '/' ? 'settings.html' : req.url.split('?')[0];
  const f = path.join(web, name);
  if (!fs.existsSync(f)) { res.writeHead(404); res.end(); return; }
  res.writeHead(200, { 'content-type': f.endsWith('.js') ? 'text/javascript' : f.endsWith('.css') ? 'text/css' : 'text/html' });
  fs.createReadStream(f).pipe(res);
});
let failures = 0;
const check = (n, ok, x) => { console.log((ok ? 'PASS ' : 'FAIL ') + n + (ok || !x ? '' : '  ' + x)); if (!ok) failures++; };

(async () => {
  await new Promise((r) => server.listen(0, r));
  const browser = await chromium.launch({ executablePath: '/usr/bin/google-chrome', args: ['--no-sandbox'] });
  const page = await browser.newPage({ viewport: { width: 860, height: 600 } });
  const errors = [];
  page.on('pageerror', (e) => errors.push(String(e)));
  page.on('console', (m) => { if (m.type() === 'error') errors.push(m.text()); });
  await page.addInitScript(() => {
    window.__sent = []; const ls = [];
    window.chrome = { webview: { postMessage: (m) => window.__sent.push(m), addEventListener: (t, f) => ls.push(f) } };
    window.__deliver = (m) => ls.forEach((f) => f({ data: m }));
  });
  await page.goto('http://127.0.0.1:' + server.address().port + '/');
  check('page announces ready', await page.evaluate(() => window.__sent.some((m) => m.t === 'ready')));
  await page.evaluate(() => window.__deliver({ t: 'settings', data: {
    values: { openEditor: true, replaceOld: false, escCopies: true, autoCopy: false, autoSave: false, captureCursor: false, keepHistory: true,
      keepLineBreaks: false, startWithWindows: true, nameTemplate: 'Shot {date} {time}', imageFormat: 'jpg', delaySeconds: 5 },
    shortcuts: { area: { ctrl: true, alt: true, shift: false, win: false, key: 'A' }, fullscreen: null, window: null, repeat: null, delayed: null, ocr: null },
    folder: 'C:\\Users\\me\\Pictures\\Pixmark', version: '1.0.0' } }));
  check('switches reflect saved values', await page.evaluate(() =>
    document.querySelector('[data-key=escCopies]').checked && !document.querySelector('[data-key=replaceOld]').checked && document.querySelector('[data-key=startWithWindows]').checked));
  check('select shows saved value', await page.evaluate(() => document.querySelector('[data-key=delaySeconds]').value === '5' && document.querySelector('[data-key=imageFormat]').value === 'jpg'));

  await page.click('#nav button[data-pane=shortcuts]');
  check('shortcut list shows 6 actions', (await page.locator('#shortcutList .row').count()) === 6);
  check('shortcut text is formatted', (await page.locator('#shortcutList .key').first().textContent()) === 'Ctrl + Alt + A');
  check('unset shortcuts say so', (await page.locator('#shortcutList .key').nth(1).textContent()) === 'Not set');

  await page.evaluate(() => (window.__sent = []));
  await page.locator('#shortcutList .key').nth(1).click();
  check('recording pauses shortcuts', await page.evaluate(() => window.__sent.some((m) => m.t === 'pauseShortcuts')));
  await page.keyboard.press('a');
  check('a bare letter is refused and recording continues', await page.evaluate(() => window.PixSettings.recording) && (await page.locator('#toast').isVisible()));
  await page.keyboard.press('Control+Alt+Shift+F');
  const set = await page.evaluate(() => window.__sent.find((m) => m.t === 'setShortcut'));
  check('valid shortcut is sent to the host', set && set.action === 'fullscreen' && set.shortcut.key === 'F' && set.shortcut.ctrl && set.shortcut.alt && set.shortcut.shift, JSON.stringify(set));
  check('recording stops and shortcuts resume', !(await page.evaluate(() => window.PixSettings.recording)) && await page.evaluate(() => window.__sent.some((m) => m.t === 'resumeShortcuts')));

  await page.evaluate(() => (window.__sent = []));
  await page.locator('#shortcutList .key').first().click();
  await page.keyboard.press('Backspace');
  const clear = await page.evaluate(() => window.__sent.find((m) => m.t === 'setShortcut'));
  check('Backspace clears a shortcut', clear && clear.action === 'area' && clear.shortcut === null);
  await page.locator('#shortcutList .key').first().click();
  await page.keyboard.press('Escape');
  check('Esc cancels recording', !(await page.evaluate(() => window.PixSettings.recording)));

  await page.click('#nav button[data-pane=output]');
  check('save folder is shown', (await page.locator('#folderPath').textContent()).includes('Pixmark'));
  check('file name preview is JPEG and expanded', /^Shot \d{4}-\d\d-\d\d \d\d\.\d\d\.\d\d\.jpg$/.test(await page.locator('#namePreview').textContent()), await page.locator('#namePreview').textContent());
  await page.evaluate(() => (window.__sent = []));
  await page.fill('#nameTemplate', 'a:b {n}');
  await page.locator('#nameTemplate').blur();
  const nm = await page.evaluate(() => window.__sent.find((m) => m.t === 'set' && m.key === 'nameTemplate'));
  check('name template is sent', nm && nm.value === 'a:b {n}');
  check('preview strips illegal characters', (await page.locator('#namePreview').textContent()) === 'a-b 1.jpg', await page.locator('#namePreview').textContent());

  await page.click('#nav button[data-pane=general]');
  await page.evaluate(() => (window.__sent = []));
  await page.locator('[data-key=autoCopy]').evaluate((e) => e.click()).catch(() => {});
  await page.click('#nav button[data-pane=capture]');
  await page.locator('[data-key=autoCopy]').click();
  const sw = await page.evaluate(() => window.__sent.find((m) => m.t === 'set' && m.key === 'autoCopy'));
  check('toggling a switch sends the new value', sw && sw.value === true, JSON.stringify(sw));
  await page.selectOption('[data-key=delaySeconds]', '10');
  const dl = await page.evaluate(() => window.__sent.find((m) => m.t === 'set' && m.key === 'delaySeconds'));
  check('number selects send numbers', dl && dl.value === 10, JSON.stringify(dl));

  await page.click('#nav button[data-pane=about]');
  check('about shows the version', (await page.locator('#version').textContent()).includes('1.0.0'));
  await page.screenshot({ path: '/tmp/settings-shot.png' });
  check('no console errors', errors.length === 0, errors.join(' | '));
  await browser.close(); server.close();
  console.log(failures ? failures + ' FAILED' : 'ALL PASSED');
  process.exit(failures ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(2); });
