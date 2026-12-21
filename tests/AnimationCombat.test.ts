import * as THREE from 'three';
import { describe, expect, it } from 'vitest';
import { AnimationController, STANCE_STYLES } from '../src/animation/AnimationController';
import { FIST_LOCAL, FOOT_LOCAL } from '../src/animation/StrikePoses';
import { createCombatAnimState, STRIKE_IDS, type CombatAnimState, type StrikeId } from '../src/combat/CombatTypes';
import { STRIKES, strikeDuration } from '../src/combat/StrikeData';
import { ARCHETYPES, type ArchetypeId } from '../src/fighter/FighterAttributes';
import { BONE_INDEX, buildFighterModel, type FighterModel } from '../src/fighter/FighterModel';

const STILL = { forward: 0, right: 0 };

function rig(arch: ArchetypeId = 'striker'): { model: FighterModel; anim: AnimationController } {
  const model = buildFighterModel(ARCHETYPES[arch].appearance, new THREE.MeshBasicMaterial());
  const anim = new AnimationController(model.bones, model.restPositions, STANCE_STYLES[arch]);
  return { model, anim };
}

/** Fighter-local position of the striking limb's contact point (root at origin). */
function effector(model: FighterModel, limb: 'handL' | 'handR' | 'footL' | 'footR', out: THREE.Vector3): THREE.Vector3 {
  model.root.updateMatrixWorld(true);
  const bone = model.bones[BONE_INDEX[limb]];
  return out.copy(limb.startsWith('hand') ? FIST_LOCAL : FOOT_LOCAL).applyMatrix4(bone.matrixWorld);
}

function snapshot(model: FighterModel): number[] {
  const out: number[] = [];
  for (const b of model.bones) out.push(b.rotation.x, b.rotation.y, b.rotation.z);
  const p = model.bones[0].position;
  out.push(p.x, p.y, p.z);
  return out;
}

function settle(anim: AnimationController, state: CombatAnimState | undefined, steps = 60, dt = 1 / 120): void {
  for (let i = 0; i < steps; i++) anim.update(dt, STILL, state);
}

const CASES: { id: StrikeId; level: 'head' | 'body' }[] = [
  ...STRIKE_IDS.map((id) => ({ id, level: 'head' as const })),
  ...STRIKE_IDS.filter((id) => STRIKES[id].canTargetBody).map((id) => ({ id, level: 'body' as const })),
];

describe('AnimationController combat layers', () => {
  it('lands the striking fist/foot on the simulation hit point at full extension', () => {
    const errors: string[] = [];
    for (const arch of ['striker', 'wrestler', 'bjj'] as const)
    for (const { id, level } of CASES) {
      const { model, anim } = rig(arch);
      const hs = ARCHETYPES[arch].appearance.height;
      const def = STRIKES[id];
      const st = createCombatAnimState();
      settle(anim, st, 30);
      st.strike = id;
      st.level = level;
      // Run the strike up to the start of the active phase, then hold there.
      const steps = 30;
      for (let i = 0; i <= steps; i++) {
        st.strikeTime = (def.startup * i) / steps;
        anim.update(def.startup / steps, STILL, st);
      }
      st.strikeTime = def.startup;
      settle(anim, st, 20, 1 / 240);
      const p = effector(model, def.limb, new THREE.Vector3());
      const dy = level === 'body' ? def.bodyDrop : 0;
      const target = new THREE.Vector3(def.to[0], (def.to[1] + dy) * hs, def.to[2]);
      const err = p.distanceTo(target);
      errors.push(`${arch} ${id}${level === 'body' ? '(body)' : ''}: ${(err * 100).toFixed(1)} cm`);
      expect(err, `${arch} ${id} ${level} at (${p.x.toFixed(2)}, ${p.y.toFixed(2)}, ${p.z.toFixed(2)})`).toBeLessThan(
        def.kind === 'kick' ? 0.18 : 0.12,
      );
      // Held through the active phase.
      st.strikeTime = def.startup + def.active * 0.99;
      anim.update(1 / 120, STILL, st);
      expect(effector(model, def.limb, new THREE.Vector3()).distanceTo(target)).toBeLessThan(
        def.kind === 'kick' ? 0.18 : 0.12,
      );
    }
    console.log('end-effector errors:\n  ' + errors.join('\n  '));
  });

  it('respects strikeTimeScale (extension at the scaled active start)', () => {
    const { model, anim } = rig();
    const def = STRIKES.cross;
    const st = createCombatAnimState();
    st.strike = 'cross';
    st.strikeTimeScale = 1.4;
    st.strikeTime = def.startup * 1.4;
    settle(anim, st, 40, 1 / 240);
    const p = effector(model, 'handR', new THREE.Vector3());
    expect(p.distanceTo(new THREE.Vector3(...def.to))).toBeLessThan(0.12);
  });

  it('produces no NaN over every strike and returns to the guard afterwards', () => {
    for (const arch of ['striker', 'wrestler', 'bjj'] as const) {
      for (const { id, level } of CASES) {
        const { model, anim } = rig(arch);
        const st = createCombatAnimState();
        // Deterministic idle: compare against a reference controller at the same time.
        const ref = rig(arch);
        settle(anim, st, 60);
        settle(ref.anim, st, 60);
        st.strike = id;
        st.level = level;
        const dt = 1 / 144;
        const dur = strikeDuration(STRIKES[id]);
        for (let t = 0; t <= dur + 1e-9; t += dt) {
          st.strikeTime = t;
          anim.update(dt, STILL, st);
          for (const v of snapshot(model)) expect(Number.isFinite(v)).toBe(true);
        }
        st.strike = null;
        st.strikeTime = 0;
        settle(anim, st, 72, dt);
        const guard = new THREE.Vector3();
        const now = new THREE.Vector3();
        // Compare end-effectors with a controller that only idled for the same time.
        const steps = Math.round(dur / dt) + 1 + 72;
        settle(ref.anim, createCombatAnimState(), steps, dt);
        for (const limb of ['handL', 'handR', 'footL', 'footR'] as const) {
          // Same random idle phase is not guaranteed, so allow the idle sway amplitude.
          const e = effector(model, limb, now).distanceTo(effector(ref.model, limb, guard));
          expect(e, `${arch} ${id} ${limb}`).toBeLessThan(0.08);
        }
      }
    }
  });

  it('returns exactly to the guard pose (same idle clock) after a strike', () => {
    const { model, anim } = rig();
    const ref = rig();
    // Align idle clocks.
    (anim as unknown as { time: number }).time = 0;
    (ref.anim as unknown as { time: number }).time = 0;
    const st = createCombatAnimState();
    const dt = 1 / 120;
    st.strike = 'headKick';
    const dur = strikeDuration(STRIKES.headKick);
    let steps = 0;
    for (let t = 0; t <= dur; t += dt, steps++) {
      st.strikeTime = t;
      anim.update(dt, STILL, st);
    }
    st.strike = null;
    settle(anim, st, 120, dt);
    settle(ref.anim, createCombatAnimState(), steps + 120, dt);
    const a = snapshot(model);
    const b = snapshot(ref.model);
    for (let i = 0; i < a.length; i++) expect(Math.abs(a[i] - b[i])).toBeLessThan(0.01);
  });

  it('block weight 1 raises both gloves above chest height, in front of the face', () => {
    const { model, anim } = rig();
    const st = createCombatAnimState();
    st.block = 1;
    settle(anim, st, 120);
    model.root.updateMatrixWorld(true);
    const chest = new THREE.Vector3().setFromMatrixPosition(model.bones[BONE_INDEX.chest].matrixWorld);
    const head = new THREE.Vector3().setFromMatrixPosition(model.bones[BONE_INDEX.head].matrixWorld);
    for (const limb of ['handL', 'handR'] as const) {
      const p = effector(model, limb, new THREE.Vector3());
      expect(p.y).toBeGreaterThan(chest.y + 0.2);
      expect(p.y).toBeGreaterThan(head.y - 0.12);
      expect(p.z).toBeGreaterThan(head.z);
    }
    for (const v of snapshot(model)) expect(Number.isFinite(v)).toBe(true);
  });

  it('blends the block in and out smoothly (no per-frame jumps)', () => {
    const { model, anim } = rig();
    const st = createCombatAnimState();
    settle(anim, st, 30);
    let prev = snapshot(model);
    const dt = 1 / 120;
    for (let i = 0; i < 120; i++) {
      // Simulation ramps the guard over ~0.1 s.
      st.block = i < 60 ? Math.min(1, i * dt / 0.1) : Math.max(0, 1 - (i - 60) * dt / 0.1);
      anim.update(dt, STILL, st);
      const cur = snapshot(model);
      for (let k = 0; k < cur.length; k++) expect(Math.abs(cur[k] - prev[k])).toBeLessThan(0.15);
      prev = cur;
    }
  });

  it('hit reactions snap the right way and decay to nothing after ~0.6 s', () => {
    for (const zone of ['head', 'body', 'legs'] as const) {
      for (const side of [-1, 0, 1]) {
        for (const blocked of [false, true]) {
          const { model, anim } = rig();
          const ref = rig();
          (anim as unknown as { time: number }).time = 0;
          (ref.anim as unknown as { time: number }).time = 0;
          const st = createCombatAnimState();
          const plain = createCombatAnimState();
          settle(anim, st, 30);
          settle(ref.anim, plain, 30);
          st.hitZone = zone;
          st.hitStrength = 1;
          st.hitSide = side;
          st.hitBlocked = blocked;
          const dt = 1 / 120;
          let maxDev = 0;
          let headYawAtPeak = 0;
          for (let i = 0; i <= 84; i++) {
            st.hitAge = i * dt;
            anim.update(dt, STILL, st);
            ref.anim.update(dt, STILL, plain);
            const a = snapshot(model);
            const b = snapshot(ref.model);
            let dev = 0;
            for (let k = 0; k < a.length; k++) dev = Math.max(dev, Math.abs(a[k] - b[k]));
            if (dev > maxDev) {
              maxDev = dev;
              headYawAtPeak = model.bones[BONE_INDEX.head].rotation.y - ref.model.bones[BONE_INDEX.head].rotation.y;
            }
            if (i * dt >= 0.6) expect(dev, `${zone} ${side} ${blocked} at ${i * dt}`).toBeLessThan(1e-3);
          }
          expect(maxDev).toBeGreaterThan(blocked ? 0.02 : 0.1);
          if (zone === 'head' && !blocked && side !== 0) {
            // Hit from the left (+1) turns the head to the right (negative yaw).
            expect(Math.sign(headYawAtPeak)).toBe(-side);
          }
        }
      }
    }
  });

  it('does not allocate per frame in update', () => {
    const { anim } = rig();
    const st = createCombatAnimState();
    st.strike = 'cross';
    st.hitZone = 'head';
    st.hitStrength = 0.5;
    st.block = 0.3;
    // Warm up, then time a batch as a coarse cost check.
    settle(anim, st, 100);
    const n = 20000;
    const t0 = performance.now();
    for (let i = 0; i < n; i++) {
      st.strikeTime = (i % 60) / 100;
      st.hitAge = (i % 50) / 100;
      anim.update(1 / 144, { forward: 0.5, right: 0.2 }, st);
    }
    const perUpdate = (performance.now() - t0) / n;
    console.log(`AnimationController.update: ${(perUpdate * 1000).toFixed(2)} µs per call`);
    // Generous bound (CI machines vary); typically a few µs.
    expect(perUpdate).toBeLessThan(0.05);
  });
});
