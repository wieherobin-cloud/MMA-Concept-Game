// Phase 2 browser test: striking, hit detection, blocking, health and stamina, driven by
// real keyboard input against the production build. Also measures FPS while both
// fighters throw strikes continuously.
//
// Usage: npm run build && node scripts/e2e-phase2.mjs [outDir] [--gpu]
// Same browser options as e2e-phase1.mjs: --gpu / MMA_E2E_GPU=1, MMA_E2E_CHANNEL,
// MMA_E2E_HEADLESS, MMA_E2E_UNCAPPED.
import { createRequire } from 'node:module';
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const { chromium } = createRequire(import.meta.url)('playwright');

const cliArgs = process.argv.slice(2);
const outDir = path.resolve(cliArgs.find((a) => !a.startsWith('--')) ?? 'test-results/phase2');
mkdirSync(outDir, { recursive: true });
const PORT = 4173;
const useGpu = process.env.MMA_E2E_GPU === '1' || cliArgs.includes('--gpu');

const server = spawn(process.execPath, ['node_modules/vite/bin/vite.js', 'preview', '--port', String(PORT), '--strictPort'], { stdio: 'pipe' });
await new Promise((resolve, reject) => {
  const t = setTimeout(() => reject(new Error('preview server timeout')), 20000);
  server.stdout.on('data', (d) => {
    if (String(d).includes(String(PORT))) {
      clearTimeout(t);
      resolve();
    }
  });
});

const results = [];
const check = (name, ok, detail = '') => {
  results.push({ name, ok, detail });
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${name}${detail ? '  — ' + detail : ''}`);
};

const browser = await chromium.launch(
  useGpu
    ? {
        channel: process.env.MMA_E2E_CHANNEL ?? 'msedge',
        headless: process.env.MMA_E2E_HEADLESS === '1',
        args: [
          '--ignore-gpu-blocklist',
          '--enable-gpu-rasterization',
          '--enable-precise-memory-info',
          ...(process.platform === 'win32' ? ['--use-angle=d3d11'] : []),
          ...(process.env.MMA_E2E_UNCAPPED === '1' ? ['--disable-gpu-vsync', '--disable-frame-rate-limit'] : []),
        ],
      }
    : {
        ...(process.env.MMA_E2E_CHANNEL ? { channel: process.env.MMA_E2E_CHANNEL } : {}),
        args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--enable-precise-memory-info'],
      },
);

try {
  const page = await browser.newPage({ viewport: { width: 960, height: 540 } });
  await page.addInitScript(() => localStorage.setItem('mma.quality', 'low'));
  const errors = [];
  page.on('console', (m) => {
    if (m.type() === 'error' || m.type() === 'warning') errors.push(`[${m.type()}] ${m.text()}`);
  });
  page.on('pageerror', (e) => errors.push(`[pageerror] ${e.message}`));

  await page.goto(`http://localhost:${PORT}/?debug`);
  await page.waitForFunction(() => window.__mma && window.__mma.loop.stepCount > 30, null, { timeout: 30000 });
  const gl = await page.evaluate(() => {
    const g = window.__mma.renderer.getContext();
    const ext = g.getExtension('WEBGL_debug_renderer_info');
    return ext ? g.getParameter(ext.UNMASKED_RENDERER_WEBGL) : g.getParameter(g.RENDERER);
  });
  console.log('WebGL renderer:', gl);

  /** Place both fighters facing each other at a centre-to-centre distance, full health/stamina. */
  const setup = (dist, autoBlock = false) =>
    page.evaluate(
      ([d, ab]) => {
        const g = window.__mma;
        g.resetFight();
        g.red.movement.reset(-d / 2, 0, Math.PI / 2);
        g.blue.movement.reset(d / 2, 0, -Math.PI / 2);
        g.autoBlock = ab;
      },
      [dist, autoBlock],
    );
  const snap = () =>
    page.evaluate(() => {
      const g = window.__mma;
      const f = (x) => ({ health: { ...x.health }, stamina: x.combat.stamina, x: x.movement.x, z: x.movement.z });
      return { red: f(g.red), blue: f(g.blue), stats: { ...g.combatStats }, sim: g.simTime };
    });
  const press = async (key, holdMs = 40) => {
    await page.keyboard.down(key);
    await page.waitForTimeout(holdMs);
    await page.keyboard.up(key);
  };
  const lost = (before, after, zone) => before.blue.health[zone] - after.blue.health[zone];

  await page.waitForTimeout(500);

  // 1. Jab at close range lands on the head and costs stamina.
  await setup(0.9);
  await page.waitForTimeout(300);
  let s0 = await snap();
  await press('KeyJ');
  await page.waitForTimeout(600);
  let s1 = await snap();
  check('jab at close range hits the head', lost(s0, s1, 'head') > 0.5, `head ${s0.blue.health.head.toFixed(1)} → ${s1.blue.health.head.toFixed(1)}, hits ${s1.stats.hits - s0.stats.hits}`);
  check('throwing a strike costs stamina', s1.red.stamina < s0.red.stamina, `stamina ${s0.red.stamina.toFixed(1)} → ${s1.red.stamina.toFixed(1)}`);

  // 2. Stamina regenerates after a pause.
  await page.waitForTimeout(2000);
  const s2 = await snap();
  check('stamina regenerates', s2.red.stamina > s1.red.stamina, `${s1.red.stamina.toFixed(1)} → ${s2.red.stamina.toFixed(1)}`);

  // 3. Out of range: no damage.
  await setup(2.4);
  await page.waitForTimeout(300);
  s0 = await snap();
  await press('KeyJ');
  await page.waitForTimeout(600);
  s1 = await snap();
  check('jab out of range misses', s1.stats.hits === s0.stats.hits && lost(s0, s1, 'head') === 0, `hits +${s1.stats.hits - s0.stats.hits}`);

  // 4. Combo: jab then cross both land.
  await setup(0.9);
  await page.waitForTimeout(300);
  s0 = await snap();
  await press('KeyJ');
  await page.waitForTimeout(120);
  await press('KeyK');
  await page.waitForTimeout(900);
  s1 = await snap();
  check('jab-cross combo lands twice', s1.stats.hits - s0.stats.hits >= 2, `hits +${s1.stats.hits - s0.stats.hits}, head −${lost(s0, s1, 'head').toFixed(1)}`);
  await page.screenshot({ path: path.join(outDir, 'phase2-combo.png') });

  // 5. Body-level punch with Q held damages the body, not the head.
  await setup(0.9);
  await page.waitForTimeout(300);
  s0 = await snap();
  await page.keyboard.down('KeyQ');
  await press('KeyK');
  await page.waitForTimeout(600);
  await page.keyboard.up('KeyQ');
  s1 = await snap();
  check('Q + cross targets the body', lost(s0, s1, 'body') > 0.5 && lost(s0, s1, 'head') === 0, `body −${lost(s0, s1, 'body').toFixed(1)}, head −${lost(s0, s1, 'head').toFixed(1)}`);

  // 6. Blocking: an auto-blocking opponent takes only chip damage from a cross and loses stamina.
  await setup(0.9, false);
  await page.waitForTimeout(300);
  s0 = await snap();
  await press('KeyK');
  await page.waitForTimeout(700);
  s1 = await snap();
  const clean = lost(s0, s1, 'head');
  await setup(0.9, true);
  await page.waitForTimeout(400);
  s0 = await snap();
  await press('KeyK');
  await page.waitForTimeout(700);
  s1 = await snap();
  const chip = lost(s0, s1, 'head');
  check('block reduces head damage to chip', s1.stats.blocked > s0.stats.blocked && chip < clean * 0.4, `clean −${clean.toFixed(1)}, blocked −${chip.toFixed(1)}`);
  check('blocking costs the defender stamina', s1.blue.stamina < s0.blue.stamina, `${s0.blue.stamina.toFixed(1)} → ${s1.blue.stamina.toFixed(1)}`);
  await page.screenshot({ path: path.join(outDir, 'phase2-block.png') });

  // 7. Leg kick goes through the guard and damages a leg.
  await setup(1.0, true);
  await page.waitForTimeout(400);
  s0 = await snap();
  await press('KeyN');
  await page.waitForTimeout(900);
  s1 = await snap();
  const legDmg = lost(s0, s1, 'legL') + lost(s0, s1, 'legR');
  check('leg kick ignores the guard and damages a leg', legDmg > 0.5, `legs −${legDmg.toFixed(1)}`);

  // 8. Head kick from mid range lands.
  await setup(1.2, false);
  await page.waitForTimeout(300);
  s0 = await snap();
  await press('KeyL');
  await page.waitForTimeout(250);
  await page.screenshot({ path: path.join(outDir, 'phase2-headkick.png') });
  await page.waitForTimeout(800);
  s1 = await snap();
  check('head kick lands at 1.2 m', lost(s0, s1, 'head') > 5, `head −${lost(s0, s1, 'head').toFixed(1)}`);

  // 9. Debug opponent can strike back (numpad).
  await setup(0.9, false);
  await page.waitForTimeout(300);
  s0 = await snap();
  await press('Numpad2');
  await page.waitForTimeout(700);
  s1 = await snap();
  check('debug opponent strikes with the numpad', s0.red.health.head - s1.red.health.head > 0.5, `red head −${(s0.red.health.head - s1.red.health.head).toFixed(1)}`);

  // 10. Spamming strikes drains stamina but never below 0; health never below 0.
  await setup(0.9, false);
  for (let i = 0; i < 30; i++) {
    await press(['KeyJ', 'KeyK', 'KeyU', 'KeyI', 'KeyO', 'KeyN', 'KeyM', 'KeyL'][i % 8], 30);
    await page.waitForTimeout(90);
  }
  await page.waitForTimeout(600);
  s1 = await snap();
  const minHealth = Math.min(...Object.values(s1.blue.health));
  check('stamina and health stay in range under spam', s1.red.stamina >= 0 && s1.red.stamina < 60 && minHealth >= 0, `red stamina ${s1.red.stamina.toFixed(1)}, blue min zone ${minHealth.toFixed(1)}`);
  await page.screenshot({ path: path.join(outDir, 'phase2-spam.png') });

  // Performance at 1920×1080 while both fighters strike continuously.
  await page.setViewportSize({ width: 1920, height: 1080 });
  const perf = {};
  for (const q of ['low', 'medium', 'high']) {
    await page.evaluate((q) => window.__mma.setQuality(q), q);
    await setup(1.0, false);
    await page.waitForTimeout(500);
    await page.evaluate(() => {
      const m = (window.__mmaMeasure = { frames: 0, start: 0, last: 0, worst: 0, over20: 0, run: true });
      const tick = (t) => {
        if (!m.run) return;
        const dt = t - m.last;
        m.last = t;
        m.frames++;
        if (dt > m.worst) m.worst = dt;
        if (dt > 20) m.over20++;
        requestAnimationFrame(tick);
      };
      requestAnimationFrame((t) => { m.start = m.last = t; requestAnimationFrame(tick); });
    });
    const keys = ['KeyJ', 'KeyK', 'KeyN', 'KeyU', 'KeyM', 'KeyI', 'KeyL', 'KeyO'];
    const pkeys = ['Numpad1', 'Numpad2', 'Numpad7', 'Numpad4', 'Numpad8', 'Numpad5', 'Numpad9', 'Numpad6'];
    for (let i = 0; i < 16; i++) {
      await page.keyboard.down(keys[i % 8]);
      await page.keyboard.down(pkeys[(i + 3) % 8]);
      await page.waitForTimeout(30);
      await page.keyboard.up(keys[i % 8]);
      await page.keyboard.up(pkeys[(i + 3) % 8]);
      await page.waitForTimeout(170);
    }
    perf[q] = await page.evaluate(() => {
      const m = window.__mmaMeasure;
      m.run = false;
      const secs = (m.last - m.start) / 1000;
      return { ...window.__mma.perf.stats, windowFps: m.frames / secs, windowWorstMs: m.worst, windowFramesOver20ms: m.over20, windowSecs: secs };
    });
    const p = perf[q];
    console.log(`  [${q}] window fps ${p.windowFps.toFixed(1)} over ${p.windowSecs.toFixed(1)} s (worst ${p.windowWorstMs.toFixed(1)} ms, ${p.windowFramesOver20ms} frames > 20 ms)  cpu ${p.cpuMs.toFixed(2)} ms  anim+cam ${p.logicMs.toFixed(3)} ms  draws ${p.drawCalls}  tris ${p.triangles}`);
    check(`[${q}] draw calls < 120 while fighting`, p.drawCalls < 120, String(p.drawCalls));
    if (useGpu) check(`[${q}] ≥ 55 FPS while fighting (real GPU)`, p.windowFps >= 55, `${p.windowFps.toFixed(1)} FPS`);
  }

  // Heap: 15 s of continuous striking must not grow the heap (pooled events, no per-frame allocation).
  await page.evaluate(() => window.__mma.setQuality('medium'));
  await setup(1.0, false);
  const heap = [];
  for (let i = 0; i < 10; i++) {
    for (let j = 0; j < 5; j++) {
      await press(['KeyJ', 'KeyK', 'Numpad1', 'KeyN', 'Numpad2'][j], 30);
      await page.waitForTimeout(250);
    }
    await page.evaluate(() => window.__mma.resetFight());
    heap.push(await page.evaluate(() => performance.memory?.usedJSHeapSize / 1048576));
  }
  console.log('  heap MB samples:', heap.map((h) => h.toFixed(1)).join(', '));
  check('JS heap stable while fighting (< 5 MB growth)', heap[heap.length - 1] - heap[0] < 5, `${heap[0].toFixed(1)} → ${heap[heap.length - 1].toFixed(1)} MB`);
  const hudNodes = await page.evaluate(() => document.getElementById('ui-root').getElementsByTagName('*').length);
  check('HUD DOM does not grow', hudNodes < 400, `${hudNodes} elements`);

  const realErrors = errors.filter((e) => !/GPU stall|swiftshader|ReadPixels|WebGL-/i.test(e));
  check('no console errors', realErrors.length === 0, realErrors.slice(0, 5).join(' | '));

  writeFileSync(path.join(outDir, 'phase2-results.json'), JSON.stringify({ gl, results, perf, heap, consoleMessages: errors }, null, 2));
} finally {
  await browser.close();
  server.kill();
}
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length ? 1 : 0);
