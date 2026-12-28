// Phase 1 browser test: boots the production build, checks console errors, drives the
// player with real keyboard input, verifies movement/collision/camera, samples performance
// and heap usage, and writes screenshots.
//
// Usage: npm run build && node scripts/e2e-phase1.mjs [outDir] [--gpu]
import { createRequire } from 'node:module';
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';

// Use the project's playwright if installed, otherwise the globally pre-installed one.
const { chromium } = createRequire(import.meta.url)('playwright');

const cliArgs = process.argv.slice(2);
const outDir = path.resolve(cliArgs.find((a) => !a.startsWith('--')) ?? 'test-results');
mkdirSync(outDir, { recursive: true });
const PORT = 4173;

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

// --gpu (or MMA_E2E_GPU=1) measures on the real GPU: a system browser (MMA_E2E_CHANNEL, default msedge),
// hardware ANGLE and, unless MMA_E2E_HEADLESS=1, a visible window. vsync stays on, so FPS is
// capped at the display refresh rate (see MMA_E2E_UNCAPPED below). Otherwise the default is headless software WebGL.
const useGpu = process.env.MMA_E2E_GPU === '1' || cliArgs.includes('--gpu');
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
          // MMA_E2E_UNCAPPED=1 turns vsync off to show headroom above the refresh rate.
          ...(process.env.MMA_E2E_UNCAPPED === '1' ? ['--disable-gpu-vsync', '--disable-frame-rate-limit'] : []),
        ],
      }
    : {
        // Software WebGL. MMA_E2E_CHANNEL (e.g. msedge) uses an installed browser instead of
        // Playwright's downloaded headless shell.
        ...(process.env.MMA_E2E_CHANNEL ? { channel: process.env.MMA_E2E_CHANNEL } : {}),
        // MMA_E2E_EXECUTABLE: a specific Chromium binary (e.g. a pre-installed one in CI/cloud).
        ...(process.env.MMA_E2E_EXECUTABLE ? { executablePath: process.env.MMA_E2E_EXECUTABLE } : {}),
        args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--enable-precise-memory-info'],
      },
);
try {
  // Mechanics are checked at a small viewport on LOW so the software (CPU) WebGL renderer
  // in headless Chromium can keep up; performance is measured at 1920×1080 afterwards.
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

  const state = () =>
    page.evaluate(() => {
      const g = window.__mma;
      const f = (x) => ({ x: x.movement.x, z: x.movement.z, yaw: x.movement.yaw, speed: x.movement.speed, vf: x.movement.localForwardSpeed });
      const cam = g.cameraCtl.camera.position;
      return { red: f(g.red), blue: f(g.blue), cam: { x: cam.x, y: cam.y, z: cam.z, t: performance.now() }, steps: g.loop.stepCount, sim: g.simTime };
    });

  await page.waitForTimeout(800);
  await page.screenshot({ path: path.join(outDir, 'phase1-start.png') });
  const s0 = await state();
  check('fighters spawn facing each other', Math.abs(Math.abs(s0.red.yaw - s0.blue.yaw) - Math.PI) < 0.05, `red yaw ${s0.red.yaw.toFixed(2)}, blue yaw ${s0.blue.yaw.toFixed(2)}`);

  // Fixed timestep: simulation time should track wall time at 60 Hz.
  const a = await page.evaluate(() => ({ s: window.__mma.loop.stepCount, t: performance.now() }));
  await page.waitForTimeout(2000);
  const b = await page.evaluate(() => ({ s: window.__mma.loop.stepCount, t: performance.now(), d: window.__mma.loop.droppedSteps }));
  const hz = ((b.s - a.s) * 1000) / (b.t - a.t);
  check('fixed simulation rate ≈ 60 Hz', hz > 54 && hz < 61, `${hz.toFixed(1)} Hz, dropped steps ${b.d}`);

  // Movement: the camera starts side-on, so D (screen right) moves red toward blue.
  const before = await state();
  await page.keyboard.down('KeyD');
  await page.waitForTimeout(150);
  const early = await state();
  await page.waitForTimeout(450);
  const mid = await state();
  await page.keyboard.up('KeyD');
  await page.waitForTimeout(600);
  const after = await state();
  const moved = Math.hypot(after.red.x - before.red.x, after.red.z - before.red.z);
  check('player moves with keyboard input', moved > 0.4, `moved ${moved.toFixed(2)} m`);
  check('acceleration is not instant', early.red.speed < 1.95, `speed after ~150 ms: ${early.red.speed.toFixed(2)} m/s`);
  check('reaches ~2.0 m/s forward', Math.abs(mid.red.speed - 2.0 * 1.03) < 0.15, `speed ${mid.red.speed.toFixed(2)} m/s (forward ${mid.red.vf.toFixed(2)})`);
  check('decelerates to stop after release', after.red.speed < 0.01, `speed ${after.red.speed.toFixed(3)}`);
  await page.screenshot({ path: path.join(outDir, 'phase1-close.png') });

  // Collision: push straight into the opponent for 2 s with fast movement.
  await page.keyboard.down('ShiftLeft');
  await page.keyboard.down('KeyD');
  await page.waitForTimeout(2000);
  const push = await state();
  await page.keyboard.up('KeyD');
  await page.keyboard.up('ShiftLeft');
  const sep = Math.hypot(push.red.x - push.blue.x, push.red.z - push.blue.z);
  check('fighters never overlap', sep >= 0.67, `separation ${sep.toFixed(3)} m`);

  // Cage: run the blue fighter into the fence with arrow keys.
  await page.keyboard.down('ArrowRight');
  await page.waitForTimeout(3500);
  await page.keyboard.up('ArrowRight');
  const cage = await page.evaluate(() => {
    const g = window.__mma;
    return { blue: g.arena.bounds.distanceToFence(g.blue.movement.x, g.blue.movement.z), red: g.arena.bounds.distanceToFence(g.red.movement.x, g.red.movement.z) };
  });
  check('cage contains fighters', cage.blue >= 0.33 && cage.red >= 0.33, `blue ${cage.blue.toFixed(3)} m from fence`);
  await page.waitForTimeout(2500);
  const camSide = await page.evaluate(() => {
    const g = window.__mma;
    const mx = (g.red.movement.x + g.blue.movement.x) / 2;
    const mz = (g.red.movement.z + g.blue.movement.z) / 2;
    const c = g.cameraCtl.camera.position;
    return ((c.x - mx) * mx + (c.z - mz) * mz) / Math.hypot(mx, mz);
  });
  check('near the fence the camera shoots from the arena interior', camSide < 0, `outward component ${camSide.toFixed(2)} m`);
  await page.screenshot({ path: path.join(outDir, 'phase1-fence.png') });

  // Circle-strafe and verify the camera follows smoothly and stays out of the cage/crowd.
  await page.keyboard.press('KeyR');
  await page.waitForTimeout(500);
  let maxCamJump = 0;
  let prev = (await state()).cam;
  let camOk = true;
  await page.keyboard.down('KeyW');
  for (let i = 0; i < 30; i++) {
    await page.waitForTimeout(100);
    const s = await state();
    const jump = Math.hypot(s.cam.x - prev.x, s.cam.y - prev.y, s.cam.z - prev.z) / ((s.cam.t - prev.t) / 1000);
    maxCamJump = Math.max(maxCamJump, jump);
    const r = Math.hypot(s.cam.x, s.cam.z);
    if (s.cam.y < 3.0 || r > 8.7) camOk = false;
    prev = s.cam;
  }
  await page.keyboard.up('KeyW');
  // Orbit is capped at 1.4 rad/s; at ≤ 8.6 m radius that bounds camera speed to ≈ 6–7 m/s.
  check('camera moves smoothly while circling (speed < 7 m/s, no snaps)', maxCamJump < 7, `max camera speed ${maxCamJump.toFixed(2)} m/s`);
  check('camera stays above fence and inside arena ring', camOk);
  const circ = await state();
  await page.screenshot({ path: path.join(outDir, 'phase1-circle.png') });
  check('fighters keep facing each other while moving', (() => {
    const dx = circ.blue.x - circ.red.x;
    const dz = circ.blue.z - circ.red.z;
    const want = Math.atan2(dx, dz);
    const d = Math.abs(((circ.red.yaw - want + Math.PI * 3) % (Math.PI * 2)) - Math.PI);
    return d < 0.1;
  })());

  // Performance at each preset during movement at 1920×1080 (headless => software rendering!).
  await page.setViewportSize({ width: 1920, height: 1080 });
  const perf = {};
  for (const q of ['low', 'medium', 'high']) {
    await page.evaluate((q) => window.__mma.setQuality(q), q);
    await page.waitForTimeout(500); // let shader compiles / shadow-map reallocation settle
    // Count frames for exactly this preset's movement window (the panel's avgFps is a
    // 600-frame rolling window, which at high refresh rates spans the previous preset).
    await page.evaluate(() => {
      const m = (window.__mmaMeasure = { frames: 0, start: performance.now(), last: performance.now(), worst: 0, over20: 0, run: true });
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
    await page.keyboard.down('KeyA');
    await page.waitForTimeout(1500);
    await page.keyboard.up('KeyA');
    await page.keyboard.down('KeyD');
    await page.waitForTimeout(1500);
    await page.keyboard.up('KeyD');
    await page.waitForTimeout(400);
    perf[q] = await page.evaluate(() => {
      const m = window.__mmaMeasure;
      m.run = false;
      const secs = (m.last - m.start) / 1000;
      return { ...window.__mma.perf.stats, windowFps: m.frames / secs, windowWorstMs: m.worst, windowFramesOver20ms: m.over20, windowSecs: secs };
    });
    await page.screenshot({ path: path.join(outDir, `phase1-${q}.png`) });
    const p = perf[q];
    console.log(`  [${q}] window fps ${p.windowFps.toFixed(1)} over ${p.windowSecs.toFixed(1)} s (worst ${p.windowWorstMs.toFixed(1)} ms, ${p.windowFramesOver20ms} frames > 20 ms)  panel avg ${p.avgFps.toFixed(1)}  p99 ${p.p99FrameMs.toFixed(1)} ms  frame ${p.frameMs.toFixed(1)} ms  cpu ${p.cpuMs.toFixed(2)} ms  anim+cam ${p.logicMs.toFixed(3)} ms  draws ${p.drawCalls}  tris ${p.triangles}  geos ${p.geometries}  tex ${p.textures}`);
    check(`[${q}] triangles ≤ 200k`, p.triangles <= 200000, String(p.triangles));
    check(`[${q}] draw calls < 120`, p.drawCalls < 120, String(p.drawCalls));
  }

  // Heap stability: 20 s of continuous movement on medium.
  await page.evaluate(() => window.__mma.setQuality('medium'));
  await page.waitForTimeout(300); // let a frame re-upload geometry the quality switch disposed
  const heap = [];
  const geo0 = await page.evaluate(() => window.__mma.renderer.info.memory.geometries);
  for (let i = 0; i < 10; i++) {
    await page.keyboard.down(i % 2 ? 'KeyA' : 'KeyD');
    await page.keyboard.down('KeyW');
    await page.waitForTimeout(2000);
    await page.keyboard.up(i % 2 ? 'KeyA' : 'KeyD');
    await page.keyboard.up('KeyW');
    heap.push(await page.evaluate(() => performance.memory?.usedJSHeapSize / 1048576));
  }
  const geo1 = await page.evaluate(() => window.__mma.renderer.info.memory.geometries);
  console.log('  heap MB samples:', heap.map((h) => h.toFixed(1)).join(', '));
  check('JS heap stable over 20 s (< 5 MB growth)', heap[heap.length - 1] - heap[0] < 5, `${heap[0].toFixed(1)} → ${heap[heap.length - 1].toFixed(1)} MB`);
  check('GPU geometry count stable', geo1 === geo0, `${geo0} → ${geo1}`);

  // Quality switching back and forth must not leak geometries.
  for (let i = 0; i < 5; i++) {
    for (const q of ['low', 'high', 'medium']) {
      await page.evaluate((q) => window.__mma.setQuality(q), q);
      await page.waitForTimeout(150);
    }
  }
  const geo2 = await page.evaluate(() => window.__mma.renderer.info.memory.geometries);
  check('no geometry leak on repeated quality switches', geo2 <= geo1, `${geo1} → ${geo2}`);

  const realErrors = errors.filter((e) => !/GPU stall|swiftshader|ReadPixels|WebGL-/i.test(e));
  check('no console errors', realErrors.length === 0, realErrors.slice(0, 5).join(' | '));

  writeFileSync(path.join(outDir, 'phase1-results.json'), JSON.stringify({ gl, results, perf, heap, consoleMessages: errors }, null, 2));
} finally {
  await browser.close();
  server.kill();
}
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length ? 1 : 0);
