// Makes the README screenshots of the Windows editor and settings pages.
// They are the real pages (web/), driven in headless Chrome with a fake host, using an invented sample picture.
// Run: NODE_PATH=$(npm root -g) node scripts/make-screenshots.js
const path = require('path'), http = require('http'), fs = require('fs');
const { chromium } = require('playwright');
const web = path.join(__dirname, '..', 'windows', 'web');
const out = path.join(__dirname, '..', 'docs', 'screenshots');
fs.mkdirSync(out, { recursive: true });

const server = http.createServer((req, res) => {
  const f = path.join(web, req.url.split('?')[0].replace(/^\//, ''));
  if (!fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); res.end(); return; }
  res.writeHead(200, { 'content-type': f.endsWith('.js') ? 'text/javascript' : f.endsWith('.css') ? 'text/css' : 'text/html' });
  fs.createReadStream(f).pipe(res);
});

const fakeHost = () => {
  window.__sent = []; const ls = [];
  window.chrome = { webview: { postMessage: (m) => window.__sent.push(m), addEventListener: (t, f) => ls.push(f) } };
  window.__deliver = (m) => ls.forEach((f) => f({ data: m }));
};

// An invented dashboard, so no real product or person appears in the pictures.
function samplePicture() {
  const c = document.createElement('canvas'); c.width = 1100; c.height = 660;
  const x = c.getContext('2d');
  const rr = (a, b, w, h, r, fill) => { x.fillStyle = fill; x.beginPath(); x.roundRect(a, b, w, h, r); x.fill(); };
  x.fillStyle = '#f4f6fa'; x.fillRect(0, 0, 1100, 660);
  rr(0, 0, 200, 660, 0, '#1e2a44');
  x.fillStyle = '#fff'; x.font = '700 22px Segoe UI, Arial'; x.fillText('Sample Co', 28, 48);
  ['Overview', 'Orders', 'Customers', 'Reports', 'Settings'].forEach((t, i) => {
    if (i === 1) rr(14, 84 + i * 48 - 8, 172, 38, 10, '#34508a');
    x.fillStyle = i === 1 ? '#fff' : '#a9b6d3'; x.font = '15px Segoe UI, Arial'; x.fillText(t, 36, 84 + i * 48 + 16);
  });
  x.fillStyle = '#1e2a44'; x.font = '700 26px Segoe UI, Arial'; x.fillText('Orders this week', 236, 56);
  x.fillStyle = '#6b778f'; x.font = '15px Segoe UI, Arial'; x.fillText('Signed in as  jordan.sample@example.com', 236, 84);
  [['Orders', '1,284', '#2f7bea'], ['Revenue', '$48.2k', '#14b8a6'], ['Refunds', '17', '#f0665a']].forEach((k, i) => {
    const left = 236 + i * 270; rr(left, 112, 250, 110, 16, '#fff');
    x.fillStyle = '#6b778f'; x.font = '15px Segoe UI, Arial'; x.fillText(k[0], left + 22, 148);
    x.fillStyle = k[2]; x.font = '700 34px Segoe UI, Arial'; x.fillText(k[1], left + 22, 196);
  });
  rr(236, 246, 520, 370, 16, '#fff');
  x.fillStyle = '#1e2a44'; x.font = '700 17px Segoe UI, Arial'; x.fillText('Daily orders', 262, 286);
  const bars = [120, 180, 150, 230, 200, 270, 215];
  bars.forEach((h, i) => rr(272 + i * 66, 590 - h, 40, h, 8, i === 5 ? '#2f7bea' : '#c9d7f2'));
  rr(780, 246, 300, 370, 16, '#fff');
  x.fillStyle = '#1e2a44'; x.font = '700 17px Segoe UI, Arial'; x.fillText('Latest orders', 806, 286);
  ['#1042', '#1041', '#1040', '#1039', '#1038'].forEach((id, i) => {
    x.fillStyle = '#1e2a44'; x.font = '15px Segoe UI, Arial'; x.fillText(id, 806, 332 + i * 56);
    x.fillStyle = '#8a95ab'; x.fillText('Paid', 930, 332 + i * 56);
    rr(806, 342 + i * 56, 250, 2, 1, '#e6ebf3');
  });
  return c.toDataURL('image/png');
}

(async () => {
  await new Promise((r) => server.listen(0, r));
  const base = 'http://127.0.0.1:' + server.address().port + '/';
  const browser = await chromium.launch({ executablePath: '/usr/bin/google-chrome', args: ['--no-sandbox'] });

  // ---------- Editor ----------
  const page = await browser.newPage({ viewport: { width: 1360, height: 860 }, deviceScaleFactor: 1 });
  await page.addInitScript(fakeHost);
  await page.goto(base + 'editor.html');
  const pic = await page.evaluate(samplePicture);
  await page.evaluate((u) => window.__deliver({ t: 'load', url: u, scale: 1, tool: 'arrow', width: 4, prefs: { escCopies: false } }), pic);
  await page.waitForFunction(() => window.Pix.state.base && window.Pix.state.base.w === 1100);
  const box = await page.locator('#ann').boundingBox();
  const z = await page.evaluate(() => window.Pix.state.zoom);
  const at = (x, y) => [box.x + x * z, box.y + y * z];
  async function drag(x1, y1, x2, y2) {
    const [a, b] = at(x1, y1), [c, d] = at(x2, y2);
    await page.mouse.move(a, b); await page.mouse.down();
    await page.mouse.move((a + c) / 2, (b + d) / 2, { steps: 4 }); await page.mouse.move(c, d, { steps: 4 });
    await page.mouse.up();
  }
  await page.keyboard.press('b'); await drag(330, 70, 560, 96);              // hide the e-mail address
  await page.keyboard.press('r'); await drag(250, 258, 744, 604);            // frame the chart
  await page.keyboard.press('a'); await drag(500, 352, 596, 338);          // arrow to the tallest bar
  await page.keyboard.press('n'); await drag(262, 238, 262, 238);
  await page.keyboard.press('n'); await drag(1040, 332, 1040, 332);
  await page.keyboard.press('t');
  const [tx, ty] = at(274, 318);
  await page.mouse.click(tx, ty);
  await page.keyboard.type('Peak day');
  await page.keyboard.press('Control+Enter');
  await page.keyboard.press('a');   // changing tool deselects, so no handles show in the picture
  await page.waitForTimeout(250);
  await page.screenshot({ path: path.join(out, 'editor.png') });

  // ---------- Settings ----------
  const sp = await browser.newPage({ viewport: { width: 860, height: 600 }, deviceScaleFactor: 1 });
  await sp.addInitScript(fakeHost);
  await sp.goto(base + 'settings.html');
  await sp.evaluate(() => window.__deliver({ t: 'settings', data: {
    values: { openEditor: true, replaceOld: true, escCopies: false, autoCopy: false, autoSave: false, captureCursor: false, keepHistory: true,
      keepLineBreaks: false, startWithWindows: true, nameTemplate: 'Pixmark {date} {time}', imageFormat: 'png', delaySeconds: 3 },
    shortcuts: { area: { ctrl: true, alt: true, shift: false, win: false, key: 'A' }, fullscreen: { ctrl: true, alt: true, shift: false, win: false, key: 'F' },
      window: { ctrl: true, alt: true, shift: false, win: false, key: 'W' }, repeat: { ctrl: true, alt: true, shift: false, win: false, key: 'R' },
      delayed: { ctrl: true, alt: true, shift: false, win: false, key: 'D' }, ocr: { ctrl: true, alt: true, shift: false, win: false, key: 'T' } },
    folder: 'C:\\Users\\you\\Pictures\\Pixmark', version: '1.0.0' } }));
  for (const pane of ['general', 'shortcuts', 'output']) {
    await sp.click('#nav button[data-pane=' + pane + ']');
    await sp.waitForTimeout(150);
    await sp.screenshot({ path: path.join(out, 'settings-' + pane + '.png') });
  }
  await browser.close(); server.close();
  console.log('Screenshots written to docs/screenshots');
})().catch((e) => { console.error(e); process.exit(1); });
