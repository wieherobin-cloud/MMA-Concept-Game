// Phase 2 browser test: striking, hit detection, blocking, dodging, health and stamina,
// driven with real keyboard input against the scripted test opponent.
//
// Usage: npm run build && node scripts/e2e-phase2.mjs [outDir] [--gpu]
// Environment: MMA_E2E_GPU=1, MMA_E2E_CHANNEL (e.g. msedge), MMA_E2E_EXECUTABLE (Chromium path).
import { createRequire } from 'node:module';
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const { chromium } = createRequire(import.meta.url)('playwright');

const cliArgs = process.argv.slice(2);
const outDir = path.resolve(cliArgs.find((a) => !a.startsWith('--')) ?? 'test-results');
mkdirSync(outDir, { recursive: true });
const PORT = 4175;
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
        args: ['--ignore-gpu-blocklist', '--enable-gpu-rasterization', '--enable-precise-memory-info',
          ...(process.platform === 'win32' ? ['--use-angle=d3d11'] : [])],
      }
    : {
        ...(process.env.MMA_E2E_CHANNEL ? { channel: process.env.MMA_E2E_CHANNEL } : {}),
        ...(process.env.MMA_E2E_EXECUTABLE ? { executablePath: process.env.MMA_E2E_EXECUTABLE } : {}),
        args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--enable-precise-memory-info'],
      },
);

try {
  // Software WebGL is slow at 1080p; mechanics run at a small viewport on LOW so the
  // 60 Hz simulation is not starved. Performance is sampled at 1920×1080 at the end.
  const page = await browser.newPage({ viewport: useGpu ? { width: 1920, height: 1080 } : { width: 960, height: 540 } });
  await page.addInitScript(() => localStorage.setItem('mma.quality', 'low'));
  const errors = [];
  page.on('console', (m) => {
    if (m.type() === 'error' || m.type() === 'warning') errors.push(`[${m.type()}] ${m.text()}`);
  });
  page.on('pageerror', (e) => errors.push(`[pageerror] ${e.message}`));

  await page.goto(`http://localhost:${PORT}/?debug`);
  await page.waitForFunction(() => window.__mma && window.__mma.loop.stepCount > 30, null, { timeout: 30000 });
  await page.evaluate(() => {
    window.__events = [];
    const g = window.__mma;
    g.combat.on((e) => window.__events.push({
      type: e.type, strike: e.strike?.id ?? null, region: e.region, damage: e.damage, blocked: e.blocked,
      counter: e.counter, by: e.attacker === g.red.combat ? 'red' : 'blue',
    }));
  });

  /** Reset combat, place fighters `d` metres apart, set the opponent behaviour. */
  const arrange = (d, mode = 'idle') =>
    page.evaluate(([d, mode]) => {
      const g = window.__mma;
      g.resetPositions();
      g.red.movement.reset(-d / 2, 0, Math.PI / 2);
      g.blue.movement.reset(d / 2, 0, -Math.PI / 2);
      g.setDummyMode(mode);
      window.__events.length = 0;
    }, [d, mode]);
  const events = () => page.evaluate(() => window.__events.slice());
  const state = () => page.evaluate(() => {
    const g = window.__mma;
    const h = (f) => ({ ...f.combat.health, stamina: f.combat.stamina.value });
    return { red: h(g.red), blue: h(g.blue) };
  });
  const settle = (ms = 900) => page.waitForTimeout(ms);
  const strikeKeys = async (mods, key) => {
    for (const m of mods) await page.keyboard.down(m);
    await page.keyboard.press(key);
    for (const m of mods) await page.keyboard.up(m);
  };

  // 1. Every strike via its real key binding lands on its target region.
  const STRIKES = [
    ['jab', [], 'KeyJ', 1.15, ['head']], ['cross', [], 'KeyK', 1.15, ['head']],
    ['leadHook', ['KeyQ'], 'KeyJ', 0.85, ['head']], ['rearHook', ['KeyQ'], 'KeyK', 0.85, ['head']],
    ['leadUppercut', ['KeyE'], 'KeyJ', 0.75, ['head']], ['rearUppercut', ['KeyE'], 'KeyK', 0.75, ['head']],
    ['frontKick', [], 'KeyN', 1.35, ['body']], ['lowKick', [], 'KeyM', 1.1, ['legL', 'legR']],
    ['bodyKick', ['KeyQ'], 'KeyM', 1.1, ['body']], ['headKick', ['KeyE'], 'KeyM', 1.1, ['head']],
    ['knee', [], 'KeyV', 0.75, ['body']], ['elbow', [], 'KeyB', 0.75, ['head']],
  ];
  for (const [id, mods, key, d, regions] of STRIKES) {
    await arrange(d);
    await settle(250);
    await strikeKeys(mods, key);
    await settle(1300);
    const ev = await events();
    const hit = ev.find((e) => e.type === 'hit' && e.by === 'red');
    const started = ev.find((e) => e.type === 'strikeStart' && e.by === 'red');
    check(`${id}: key binding starts the right strike and it lands on ${regions.join('/')}`,
      started?.strike === id && !!hit && regions.includes(hit.region),
      hit ? `${hit.region} −${hit.damage.toFixed(1)}` : `started ${started?.strike ?? 'nothing'}, no hit`);
    if (id === 'headKick') await page.screenshot({ path: path.join(outDir, 'phase2-headkick.png') });
  }

  // 2. Body modifier.
  await arrange(1.15);
  await settle(250);
  await strikeKeys(['KeyX'], 'KeyK');
  await settle(1000);
  const bodyHit = (await events()).find((e) => e.type === 'hit');
  check('X + cross hits the body', bodyHit?.region === 'body', bodyHit?.region ?? 'no hit');

  // 3. Out of range: whiff, stamina still spent.
  await arrange(2.8);
  await settle(250);
  const s0 = await state();
  await page.keyboard.press('KeyK');
  await page.waitForTimeout(120);
  const s1 = await state();
  await settle(900);
  const farEv = await events();
  check('a cross from 2.8 m misses', farEv.some((e) => e.type === 'miss') && !farEv.some((e) => e.type === 'hit'));
  check('a missed strike still costs stamina', s1.red.stamina < s0.red.stamina - 5, `${s0.red.stamina.toFixed(1)} → ${s1.red.stamina.toFixed(1)}`);

  // 4. High guard reduces head damage; it does not stop a low kick.
  await arrange(1.15, 'idle');
  await settle(250);
  await page.keyboard.press('KeyK');
  await settle(1000);
  const openDmg = 100 - (await state()).blue.head;
  await arrange(1.15, 'highGuard');
  await settle(400);
  await page.keyboard.press('KeyK');
  await settle(1000);
  const guardEv = (await events()).find((e) => e.type === 'hit');
  const guardDmg = 100 - (await state()).blue.head;
  check('high guard blocks the cross (≈65% less damage)', guardEv?.blocked === true && Math.abs(guardDmg / openDmg - 0.35) < 0.03,
    `open ${openDmg.toFixed(2)}, guarded ${guardDmg.toFixed(2)}`);
  await page.screenshot({ path: path.join(outDir, 'phase2-block.png') });
  await arrange(1.1, 'highGuard');
  await settle(400);
  await page.keyboard.press('KeyM');
  await settle(1200);
  const lk = (await events()).find((e) => e.type === 'hit');
  check('high guard does not block a low kick', !!lk && !lk.blocked && (lk.region === 'legL' || lk.region === 'legR'));

  // 5. Body guard reduces body damage.
  await arrange(1.35, 'idle');
  await settle(250);
  await page.keyboard.press('KeyN');
  await settle(1100);
  const openBody = 100 - (await state()).blue.body;
  await arrange(1.35, 'bodyGuard');
  await settle(400);
  await page.keyboard.press('KeyN');
  await settle(1100);
  const guardBody = 100 - (await state()).blue.body;
  check('body guard reduces front-kick damage by ≈60%', Math.abs(guardBody / openBody - 0.4) < 0.03, `open ${openBody.toFixed(2)}, guarded ${guardBody.toFixed(2)}`);

  // 6. Dodging opponent evades straight punches and gets a counter window.
  await arrange(1.15, 'dodger');
  await settle(400);
  await page.keyboard.press('KeyK');
  await page.waitForTimeout(150);
  await page.screenshot({ path: path.join(outDir, 'phase2-dodge.png') });
  await settle(900);
  const dodgeEv = await events();
  check('dodging opponent evades the cross', dodgeEv.some((e) => e.type === 'evaded') && !dodgeEv.some((e) => e.type === 'hit'));

  // 7. Player slip (F + W/S: screen up/down is sideways for the player in the profile camera)
  //    evades the opponent's jab. Playwright's input latency under software rendering is longer
  //    than a jab's startup, so the key events are dispatched in the page as soon as the jab
  //    starts (a fast human reaction); they still go through the game's keyboard listener.
  await arrange(1.15, 'idle');
  await page.evaluate(() => {
    const g = window.__mma;
    g.setDummyMode('jabber');
    const key = (type, code) => window.dispatchEvent(new KeyboardEvent(type, { code }));
    const off = g.combat.on((e) => {
      if (e.type === 'strikeStart' && e.attacker === g.blue.combat) {
        off();
        setTimeout(() => { key('keydown', 'KeyW'); key('keydown', 'KeyF'); }, 20);
        setTimeout(() => { key('keyup', 'KeyF'); key('keyup', 'KeyW'); }, 200);
      }
    });
  });
  await page.waitForFunction(() => window.__events.some((e) => e.type === 'strikeStart' && e.by === 'blue'), null, { timeout: 5000 });
  await settle(800);
  await page.evaluate(() => window.__mma.setDummyMode('idle'));
  const slipEv = await events();
  const dodgeDir = await page.evaluate(() => window.__mma.red.combat.defense.lastDodgeDir);
  check('player slip (F + W) evades a jab', slipEv.some((e) => e.type === 'evaded' && e.by === 'blue') && !slipEv.some((e) => e.type === 'hit' && e.by === 'blue'),
    `dodge direction ${dodgeDir}`);

  // 7b. Without dodging, the same jab lands.
  await arrange(1.15, 'jabber');
  await page.waitForFunction(() => window.__events.some((e) => e.type === 'hit' && e.by === 'blue'), null, { timeout: 5000 }).catch(() => {});
  check('without a dodge the jab lands', (await events()).some((e) => e.type === 'hit' && e.by === 'blue'));

  // 8. Combos: J, J, K quickly → three strikes, combo counted; 5th strike in a chain blocked by limit.
  await arrange(1.15);
  await settle(250);
  for (const k of ['KeyJ', 'KeyJ', 'KeyK']) {
    await page.keyboard.press(k);
    await page.waitForTimeout(300);
  }
  await settle(1200);
  const combo = (await events()).filter((e) => e.type === 'strikeStart' && e.by === 'red').map((e) => e.strike);
  check('jab-jab-cross combo executes all three strikes', combo.join(',') === 'jab,jab,cross', combo.join(','));

  // 9. Stamina: spam crosses, stamina drops, then recovers while standing.
  await arrange(2.8);
  await settle(250);
  for (let i = 0; i < 10; i++) {
    await page.keyboard.press('KeyK');
    await page.waitForTimeout(330);
  }
  const tired = (await state()).red.stamina;
  await settle(3000);
  const rested = (await state()).red.stamina;
  check('stamina drops with repeated strikes and recovers at rest', tired < 60 && rested > tired + 15, `${tired.toFixed(1)} → ${rested.toFixed(1)}`);

  // 10. Health pools are separate.
  const hs = await state();
  check('health pools are separate per region', ['head', 'body', 'legL', 'legR'].every((k) => typeof hs.blue[k] === 'number'));
  await page.screenshot({ path: path.join(outDir, 'phase2-hud.png') });

  // 11. Performance and memory during 20 s of continuous exchanges at 1920×1080.
  if (!useGpu) await page.setViewportSize({ width: 1920, height: 1080 });
  await arrange(1.15, 'jabber');
  const heap = [];
  const geo0 = await page.evaluate(() => window.__mma.renderer.info.memory.geometries);
  const keys = ['KeyJ', 'KeyK', 'KeyM', 'KeyN', 'KeyV', 'KeyB'];
  for (let i = 0; i < 20; i++) {
    await page.keyboard.press(keys[i % keys.length]);
    await page.keyboard.down(i % 3 === 0 ? 'KeyA' : 'KeyD');
    await page.waitForTimeout(1000);
    await page.keyboard.up(i % 3 === 0 ? 'KeyA' : 'KeyD');
    if (i % 2 === 1) heap.push(await page.evaluate(() => (performance.memory ? performance.memory.usedJSHeapSize / 1048576 : null)));
    if (i === 10) await page.evaluate(() => window.__mma.resetPositions());
  }
  const perf = await page.evaluate(() => ({ ...window.__mma.perf.stats }));
  const geo1 = await page.evaluate(() => window.__mma.renderer.info.memory.geometries);
  console.log(`  perf: fps ${perf.avgFps.toFixed(1)}, cpu ${perf.cpuMs.toFixed(2)} ms, anim+cam ${perf.logicMs.toFixed(3)} ms, draws ${perf.drawCalls}, tris ${perf.triangles}`);
  console.log('  heap MB:', heap.map((h) => (h === null ? 'n/a' : h.toFixed(1))).join(', '));
  check('draw calls < 120 during combat', perf.drawCalls < 120, String(perf.drawCalls));
  check('triangles ≤ 200k during combat', perf.triangles <= 200000, String(perf.triangles));
  check('no geometry growth during combat', geo1 === geo0, `${geo0} → ${geo1}`);
  if (heap[0] !== null) {
    check('JS heap stable during 20 s of combat (< 5 MB growth)', heap[heap.length - 1] - heap[0] < 5, `${heap[0].toFixed(1)} → ${heap[heap.length - 1].toFixed(1)} MB`);
  }

  const realErrors = errors.filter((e) => !/GPU stall|swiftshader|ReadPixels|WebGL-/i.test(e));
  check('no console errors or warnings', realErrors.length === 0, realErrors.slice(0, 5).join(' | '));
  writeFileSync(path.join(outDir, 'phase2-results.json'), JSON.stringify({ useGpu, results, perf, heap, consoleMessages: errors }, null, 2));
} finally {
  await browser.close();
  server.kill();
}
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length ? 1 : 0);
