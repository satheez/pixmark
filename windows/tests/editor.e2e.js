// Drives web/editor.html in headless Chrome with a fake WebView2 host.
// Run: NODE_PATH=$(npm root -g) node windows/tests/editor.e2e.js   (needs playwright and Chrome)
const path = require('path');
const http = require('http');
const fs = require('fs');
const { chromium } = require('playwright');

const web = path.join(__dirname, '..', 'web');
const server = http.createServer((req, res) => {
  const f = path.join(web, req.url.split('?')[0] === '/' ? 'editor.html' : req.url.split('?')[0]);
  if (!fs.existsSync(f)) { res.writeHead(404); res.end(); return; }
  const type = f.endsWith('.js') ? 'text/javascript' : f.endsWith('.css') ? 'text/css' : 'text/html';
  res.writeHead(200, { 'content-type': type });
  fs.createReadStream(f).pipe(res);
});

let failures = 0;
function check(name, ok, extra) {
  console.log((ok ? 'PASS ' : 'FAIL ') + name + (ok || !extra ? '' : '  ' + extra));
  if (!ok) failures++;
}

(async () => {
  await new Promise((r) => server.listen(0, r));
  const url = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch({ executablePath: '/usr/bin/google-chrome', args: ['--no-sandbox'] });
  const page = await browser.newPage({ viewport: { width: 1280, height: 800 } });
  const errors = [];
  page.on('pageerror', (e) => errors.push(String(e)));
  page.on('console', (m) => { if (m.type() === 'error') errors.push(m.text()); });
  await page.addInitScript(() => {
    window.__sent = [];
    const listeners = [];
    window.chrome = { webview: { postMessage: (m) => window.__sent.push(m), addEventListener: (t, f) => listeners.push(f) } };
    window.__deliver = (m) => listeners.forEach((f) => f({ data: m }));
  });
  await page.goto(url);

  // Build a test picture: 800x500, two colour halves with a tiny text-like stripe pattern.
  const dataUrl = await page.evaluate(() => {
    const c = document.createElement('canvas'); c.width = 800; c.height = 500;
    const x = c.getContext('2d');
    x.fillStyle = '#2d6cdf'; x.fillRect(0, 0, 400, 500);
    x.fillStyle = '#f2f2f2'; x.fillRect(400, 0, 400, 500);
    x.fillStyle = '#222';
    for (let i = 0; i < 40; i++) x.fillRect(420, 20 + i * 11, 60 + (i * 37) % 200, 4);
    return c.toDataURL('image/png');
  });
  await page.evaluate((u) => window.__deliver({ t: 'load', url: u, scale: 1, prefs: { escCopies: false } }), dataUrl);
  await page.waitForFunction(() => window.Pix.state.base && window.Pix.state.base.w === 800);
  check('image loads at full size', true);
  check('host told editor opened', await page.evaluate(() => window.__sent.some((m) => m.t === 'opened' && m.width === 800)));

  const box = await page.locator('#ann').boundingBox();
  const z = await page.evaluate(() => window.Pix.state.zoom);
  const at = (x, y) => [box.x + x * z, box.y + y * z];
  async function drag(x1, y1, x2, y2, opts) {
    const [a, b] = at(x1, y1), [c, d] = at(x2, y2);
    if (opts && opts.shift) await page.keyboard.down('Shift');
    await page.mouse.move(a, b); await page.mouse.down();
    await page.mouse.move((a + c) / 2, (b + d) / 2, { steps: 3 }); await page.mouse.move(c, d, { steps: 3 });
    await page.mouse.up();
    if (opts && opts.shift) await page.keyboard.up('Shift');
  }
  const st = () => page.evaluate(() => {
    const s = window.Pix.state;
    return { n: s.anns.length, kinds: s.anns.map((a) => a.kind), dirty: s.dirty, depth: s.depth, tool: s.tool, base: s.base };
  });

  // First draw works immediately (the earlier Mac bug)
  await page.keyboard.press('r');
  await drag(50, 50, 200, 150);
  let s = await st();
  check('first rectangle draws on the first try', s.n === 1 && s.kinds[0] === 'rect' && s.dirty);

  await page.keyboard.press('a'); await drag(250, 60, 380, 200);
  await page.keyboard.press('l'); await drag(250, 220, 380, 220, { shift: true });
  await page.keyboard.press('o'); await drag(60, 250, 200, 330);
  await page.keyboard.press('d'); await drag(60, 380, 300, 420);
  await page.keyboard.press('h'); await drag(420, 18, 700, 40);
  await page.keyboard.press('n'); await drag(100, 460, 100, 460);
  await page.keyboard.press('n'); await drag(160, 460, 160, 460);
  await page.keyboard.press('b'); await drag(420, 100, 600, 160);
  await page.keyboard.press('x'); await drag(420, 200, 600, 260);
  await page.keyboard.press('e'); await drag(420, 300, 520, 330);
  s = await st();
  check('all shape tools create annotations', s.n === 11 && ['rect','arrow','line','ellipse','draw','highlight','counter','counter','blur','pixelate','redact'].every((k, i) => s.kinds[i] === k), JSON.stringify(s.kinds));
  const counters = await page.evaluate(() => window.Pix.state.anns.filter((a) => a.kind === 'counter').map((a) => a.number));
  check('step counters are numbered 1, 2', counters.join() === '1,2', counters.join());
  const lineFlat = await page.evaluate(() => { const a = window.Pix.state.anns.find((x) => x.kind === 'line'); return Math.abs(a.y2 - a.y1) < 1e-6; });
  check('Shift snaps a line to horizontal', lineFlat);

  // Pixel-level checks on the composite
  const px = await page.evaluate(() => {
    const cv = window.Pix.composite(); const x = cv.getContext('2d');
    const get = (a, b) => Array.from(x.getImageData(a, b, 1, 1).data);
    return { redact: get(470, 315), blurIn: get(500, 130), untouched: get(10, 10), rectEdge: get(50, 100), pixel: [get(430, 205), get(445, 205)] };
  });
  check('redact is solid black', px.redact[0] < 5 && px.redact[1] < 5 && px.redact[2] < 5 && px.redact[3] === 255, px.redact.join());
  check('untouched pixels are unchanged', px.untouched[0] === 45 && px.untouched[2] === 223, px.untouched.join());
  check('rectangle outline is red', px.rectEdge[0] > 200 && px.rectEdge[1] < 90, px.rectEdge.join());

  // Undo / redo
  const depth = s.depth;
  await page.keyboard.press('Control+z'); await page.keyboard.press('Control+z');
  s = await st();
  check('undo removes steps', s.n === 9, String(s.n));
  await page.keyboard.press('Control+y');
  s = await st();
  check('redo restores a step', s.n === 10, String(s.n));
  await page.keyboard.press('Control+Shift+z');
  s = await st();
  check('Ctrl+Shift+Z also redoes', s.n === 11, String(s.n));

  // Select, move, delete
  await page.keyboard.press('v');
  const rectCenterEdge = at(50, 100);
  await page.mouse.click(rectCenterEdge[0], rectCenterEdge[1]);
  const sel = await page.evaluate(() => window.Pix.state.selected && window.Pix.state.selected.kind);
  check('select tool picks an object', sel === 'rect', String(sel));
  await page.keyboard.press('Delete');
  s = await st();
  check('Delete removes the selected object', s.n === 10 && !s.kinds.includes('rect'), JSON.stringify(s.kinds));
  await page.keyboard.press('Control+z');
  s = await st();
  check('undo brings the deleted object back', s.n === 11);

  // Text
  await page.keyboard.press('t');
  const [tx, ty] = at(450, 380);
  await page.mouse.click(tx, ty);
  await page.keyboard.type('Hello Pixmark');
  await page.keyboard.press('Control+Enter');
  s = await st();
  const text = await page.evaluate(() => (window.Pix.state.anns.find((a) => a.kind === 'text') || {}).text);
  check('text is added', s.kinds.includes('text') && text === 'Hello Pixmark', String(text));
  await page.keyboard.press('Control+z');
  s = await st();
  check('undo removes the text', !s.kinds.includes('text'));

  // Crop
  await page.keyboard.press('c');
  await drag(100, 100, 500, 400);
  await page.keyboard.press('Enter');
  s = await st();
  check('crop resizes the picture to 400x300', s.base.w === 400 && s.base.h === 300, JSON.stringify(s.base));
  const shifted = await page.evaluate(() => window.Pix.state.anns.find((a) => a.kind === 'ellipse'));
  check('annotations move with the crop', shifted && Math.round(shifted.x1) === -40, shifted && String(shifted.x1));
  await page.keyboard.press('Control+z');
  s = await st();
  check('undo restores the uncropped picture', s.base.w === 800 && s.base.h === 500, JSON.stringify(s.base));

  // Export messages
  await page.evaluate(() => (window.__sent = []));
  await page.keyboard.press('Control+c');
  const copy = await page.evaluate(() => window.__sent.find((m) => m.t === 'copy'));
  check('copy sends a PNG to the host', copy && copy.png.startsWith('data:image/png;base64,') && copy.png.length > 5000);
  check('copy marks the picture as exported', !(await st()).dirty);
  await page.keyboard.press('Control+s');
  const save = await page.evaluate(() => window.__sent.find((m) => m.t === 'save'));
  check('save sends a PNG to the host', save && save.as === false);
  const dims = await page.evaluate((u) => new Promise((r) => { const i = new Image(); i.onload = () => r([i.width, i.height]); i.src = u; }), copy.png);
  check('exported PNG has the original size', dims[0] === 800 && dims[1] === 500, dims.join('x'));

  // Close flow: clean picture closes at once, edited one asks
  await page.evaluate(() => window.__sent = []);
  await page.evaluate(() => window.__deliver({ t: 'beforeClose' }));
  check('clean picture closes without a prompt', await page.evaluate(() => window.__sent.some((m) => m.t === 'closeNow')));
  await page.keyboard.press('r'); await drag(10, 10, 60, 60);
  await page.evaluate(() => { window.__sent = []; window.__deliver({ t: 'beforeClose' }); });
  check('edited picture asks first', await page.locator('#modal').isVisible() && !(await page.evaluate(() => window.__sent.some((m) => m.t === 'closeNow'))));
  await page.click('#mDiscard');
  check('Discard closes', await page.evaluate(() => window.__sent.some((m) => m.t === 'closeNow')));

  // Esc closes through the host
  await page.evaluate(() => { window.__sent = []; });
  await page.keyboard.press('Escape'); await page.keyboard.press('Escape');
  check('Esc asks the host to close', await page.evaluate(() => window.__sent.some((m) => m.t === 'close')));

  // Zoom
  await page.click('#zoomIn');
  const z2 = await page.evaluate(() => window.Pix.state.zoom);
  check('zoom in works', z2 > z);
  await page.screenshot({ path: '/tmp/editor-shot.png' });

  check('no console errors', errors.length === 0, errors.join(' | '));
  await browser.close(); server.close();
  console.log(failures ? failures + ' FAILED' : 'ALL PASSED');
  process.exit(failures ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(2); });
