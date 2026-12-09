// Headless Chromium test of the web export, emulating an Android phone in landscape.
// usage: node webtest.mjs [query] [screenshot]
//   query containing "controls" runs the touch-control checks (tap-fire, FIRE button
//   keeps the aim, JUMP button, double-tap-and-hold run) and exits 1 on failure.
import { chromium, devices } from 'playwright';
const q = process.argv[2] ?? '?status';
const shot = process.argv[3] ?? '/workspace/gore-shooter/screenshot.png';
const base = process.env.BASE || ('http://127.0.0.1:' + (process.env.PORT || 8917) + '/index.html');
const d = devices['Pixel 7 landscape'];
const browser = await chromium.launch({ headless: true, args: ['--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--use-gl=angle', '--use-angle=swiftshader'] });
const ctx = await browser.newContext({ ...d });
const page = await ctx.newPage();
const errors = [], logs = [];
const t0 = Date.now();
page.on('console', m => { const s = `[${((Date.now() - t0) / 1000).toFixed(1)}s] ${m.type()}: ${m.text()}`; logs.push(s); if (!/\[touch\]/.test(s)) console.log(s.slice(0, 300)); if (m.type() === 'error') errors.push(s); });
page.on('pageerror', e => { errors.push('PAGEERROR ' + e.message); console.log('PAGEERROR', e.message); });
await page.goto(base + q);
await page.waitForSelector('canvas');
await page.waitForTimeout(+(process.env.BOOT || 9000));
const vp = page.viewportSize();
const cdp = await ctx.newCDPSession(page);
const touch = async (type, pts) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: pts });
const wait = ms => page.waitForTimeout(ms);
// HUD layout is in the 1280x720-based canvas space (stretch "expand"): scale by height
const k = vp.height / 720;
const g = (x, y) => ({ x: x < 0 ? vp.width + x * k : x * k, y: vp.height + y * k });   // negative x = from the right
const since = (i, re) => logs.slice(i).find(l => re.test(l));
const results = [];
const check = (name, ok, info = '') => { results.push([name, ok]); console.log(`CHECK ${ok ? 'PASS' : 'FAIL'} ${name} ${info}`); };
const aimOf = l => { const m = /aim=\(([-\d.e]+), ([-\d.e]+)\)/.exec(l || ''); return m ? [+m[1], +m[2]] : null; };

if (q.includes('controls')) {
  // 1. tap-to-aim fires and aims at the finger (upper middle of the screen = up-right of the player)
  let i = logs.length;
  const T = { x: vp.width * 0.62, y: vp.height * 0.25, id: 7 };
  await touch('touchStart', [T]);
  await wait(400);
  for (let s = 1; s <= 6; s++) { await touch('touchMove', [{ ...T, x: T.x + s * 10 }]); await wait(40); }
  await wait(900);
  const fire = since(i, /\[event\] fire/);
  const st = since(i, /\[status\].*firing=true/);
  const a1 = aimOf(st);
  check('tap fires', !!fire && !!st, fire || '');
  check('tap aims up-right', !!a1 && a1[0] > 0.3 && a1[1] < -0.1, JSON.stringify(a1));
  await touch('touchEnd', []);
  await wait(1200);
  // 2. FIRE button fires without changing the aim
  i = logs.length;
  const F = { ...g(-290, -140), id: 3 };
  await touch('touchStart', [F]);
  await wait(1500);
  const st2 = since(i, /\[status\].*firing=true/);
  const a2 = aimOf(st2);
  check('fire button fires', !!st2);
  check('fire button keeps aim', !!a2 && !!a1 && Math.abs(a2[0] - a1[0]) < 0.15 && Math.abs(a2[1] - a1[1]) < 0.15, JSON.stringify([a1, a2]));
  await touch('touchEnd', []);
  await wait(500);
  // 3. JUMP button
  i = logs.length;
  const J = { ...g(-110, -130), id: 4 };
  await touch('touchStart', [J]);
  await wait(250);
  await touch('touchEnd', []);
  await wait(800);
  check('jump button', !!since(i, /\[event\] jump/));
  // 4. double-tap and hold the stick to run (then a running jump)
  i = logs.length;
  const L = { ...g(185, -190), id: 1 };
  await touch('touchStart', [L]); await wait(90); await touch('touchEnd', []); await wait(120);
  await touch('touchStart', [L]);
  for (let s = 1; s <= 8; s++) { await touch('touchMove', [{ ...L, x: L.x + s * 9 }]); await wait(40); }
  await wait(1500);
  check('double-tap run', !!since(i, /\[event\] run/));
  if (process.env.DEBUG) logs.slice(i).forEach(l => console.log('DBG', l.slice(0, 200)));
  await touch('touchStart', [{ ...L, x: L.x + 72 }, J]);
  await wait(200);
  await touch('touchEnd', [{ ...L, x: L.x + 72 }]);
  await wait(1200);
  check('running jump = mocap leap', !!since(i, /\[event\] jump leap=true/));
  // 5. GRAB button (above JUMP): its own dead zone, multi-touch with the stick
  i = logs.length;
  const G = { ...g(-110, -310), id: 5 };
  await touch('touchStart', [{ ...L, x: L.x + 30 }, { ...G, x: G.x + 60 * k }]);   // inside 1.2 r
  await wait(1300);
  check('grab button (dead zone, with stick held)', !!since(i, /\[status\].*grab=true/) && !since(i, /\[status\].*firing=true/));
  await touch('touchEnd', []);
  await wait(600);
  // 6. PUNCH and KICK (far right, above FIRE): dead zones, multi-touch with the stick
  for (const [name, x, y, id] of [['punch', -250, -320, 6], ['kick', -395, -280, 8]]) {
    i = logs.length;
    const B = { ...g(x, y), id };
    await touch('touchStart', [{ ...L, x: L.x + 30 }, { ...B, x: B.x + 52 * k }]);   // inside 1.2 r, stick held
    await wait(300);
    await touch('touchEnd', []);
    await wait(900);
    check(`${name} button (dead zone, with stick held)`, !!since(i, new RegExp(`\\[event\\] ${name}`)) && !since(i, /\[event\] fire/));
    await wait(300);
  }
  // hold stick + tap-aim for the screenshot
  await touch('touchStart', [{ ...L, x: L.x + 40 }, { x: vp.width * 0.7, y: vp.height * 0.4, id: 9 }]);
  await wait(600);
  await page.screenshot({ path: shot });
  await touch('touchEnd', []);
} else if (process.env.SHOTS) {
  // series of screenshots at the given ms offsets: shot-<ms>.png
  // (offsets count from the first log line matching $SYNC, e.g. "qa start")
  if (process.env.SYNC) {
    const re = new RegExp(process.env.SYNC);
    for (let n = 0; n < 600 && !logs.some(l => re.test(l)); n++) await wait(100);
  }
  let t = 0;
  for (const ms of process.env.SHOTS.split(',').map(Number)) {
    await wait(ms - t); t = ms;
    await page.screenshot({ path: shot.replace(/\.png$/, `-${ms}.png`) });
  }
} else {
  await wait(+(process.env.AFTER || (q.includes('autotest') ? 9000 : 1500)));
  await page.screenshot({ path: shot });
}
console.log('VIEWPORT', JSON.stringify(vp), 'ERRORS', errors.length);
errors.forEach(e => console.log('ERR>', e));
const failed = results.filter(r => !r[1]).length;
if (results.length) console.log(`CHECKS ${results.length - failed}/${results.length} passed`);
await browser.close();
process.exit(failed || errors.length ? 1 : 0);
