// Headless Chromium smoke test of the web export, emulating an Android phone in landscape.
// usage: node webtest.mjs [query] [screenshot]
import { chromium, devices } from 'playwright';
const q = process.argv[2] ?? '?status';
const shot = process.argv[3] ?? '/workspace/gore-shooter/screenshot.png';
const base = 'http://127.0.0.1:' + (process.env.PORT || 8917) + '/index.html';
const d = devices['Pixel 7 landscape'];
const browser = await chromium.launch({ headless: true, args: ['--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=swiftshader'] });
const ctx = await browser.newContext({ ...d });
const page = await ctx.newPage();
const errors = [], logs = [];
const t0 = Date.now();
page.on('console', m => { const s = `[${((Date.now() - t0) / 1000).toFixed(1)}s] ${m.type()}: ${m.text()}`; logs.push(s); console.log(s.slice(0, 400)); if (m.type() === 'error') errors.push(s); });
page.on('pageerror', e => { errors.push('PAGEERROR ' + e.message); console.log('PAGEERROR', e.message); });
await page.goto(base + q);
await page.waitForSelector('canvas');
await page.waitForTimeout(+(process.env.BOOT || 9000));
const vp = page.viewportSize();
const cdp = await ctx.newCDPSession(page);
const touch = async (type, pts) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: pts });
if (q.includes('touch')) {
  // multi-touch: left stick walk right, right stick aim up-right, then hold FIRE
  const L = { x: vp.width * 0.15, y: vp.height * 0.75, id: 1 };
  const R = { x: vp.width * 0.85, y: vp.height * 0.7, id: 2 };
  await touch('touchStart', [L]);
  await touch('touchStart', [L, R]);
  for (let i = 1; i <= 10; i++) {
    await touch('touchMove', [{ ...L, x: L.x + i * 6 }, { ...R, x: R.x + i * 4, y: R.y - i * 2 }]);
    await page.waitForTimeout(30);
  }
  await page.waitForTimeout(2500);
  // shoot button sits at (w-330, h-95) in the 1280x720-based canvas space
  const s = vp.height / 720;
  const S = { x: vp.width - 330 * s, y: vp.height - 95 * s, id: 3 };
  await touch('touchStart', [{ ...L, x: L.x + 60 }, { ...R, x: R.x + 40, y: R.y - 20 }, S]);
  await page.waitForTimeout(2500);
  await touch('touchEnd', []);
}
await page.waitForTimeout(+(process.env.AFTER || (q.includes('autotest') ? 9000 : 1500)));
await page.screenshot({ path: shot });
console.log('VIEWPORT', JSON.stringify(vp), 'ERRORS', errors.length);
errors.forEach(e => console.log('ERR>', e));
await browser.close();
