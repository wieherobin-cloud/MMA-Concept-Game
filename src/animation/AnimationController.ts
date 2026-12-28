import type * as THREE from 'three';
import type { CombatAnimState, StrikeId } from '../combat/CombatTypes';
import { STRIKES } from '../combat/StrikeData';
import { CH, HIPS_POS, NB, rc } from './PoseSolver';
import { buildStancePose, getPoseLibrary, type PoseLibrary, type StanceStyle } from './StrikePoses';

export type { StanceStyle } from './StrikePoses';

/**
 * Procedural pose animation for the fighter rig.
 *
 * Runs at RENDER frequency (smooth at any refresh rate) and is fed by interpolated
 * simulation state. The pose is built in layers:
 *   1. Base stance (archetype-specific style), exponentially blended so state
 *      changes never snap.
 *   2. Locomotion cycle (stride phase driven by actual ground speed, so feet do not
 *      slide noticeably and steps speed up with velocity). Damped while striking.
 *   3. Idle life: breathing, bounce, guard sway. Damped while striking / blocking.
 *   4. Strike layer: time-based curves between solved key poses (wind-up → extension →
 *      optional re-chamber → guard). Key poses are solved once per rig with IK so the
 *      striking fist/foot lands on the simulation's hit point (StrikeData `to`).
 *      Strike changes cross-fade over STRIKE_XFADE seconds; otherwise no lag.
 *   5. Block layer: high guard pose weighted by CombatAnimState.block.
 *   6. Hit reaction: short additive snap (head / torso / knee) with a fast attack and a
 *      smooth decay; blocked hits jolt the guard.
 *
 * Bone rotations use Euler order YXZ (yaw outermost). For down-pointing limbs, negative
 * X swings the limb forward (+Z); for the spine positive X leans forward.
 */

export const STANCE_STYLES: Record<'striker' | 'wrestler' | 'bjj', StanceStyle> = {
  // Light, bouncy, upright, high tight guard.
  striker: { crouch: 0.0, lean: 0.0, bounce: 0.022, bounceHz: 2.1, guardHeight: 0.1, width: 1.0 },
  // Low level-change-ready crouch, hands low and forward to hand-fight.
  wrestler: { crouch: 0.07, lean: 0.2, bounce: 0.006, bounceHz: 1.2, guardHeight: -0.35, width: 1.25 },
  // Square-ish, medium crouch, open hands for grips.
  bjj: { crouch: 0.035, lean: 0.1, bounce: 0.01, bounceHz: 1.5, guardHeight: -0.15, width: 1.1 },
};

export interface LocomotionInput {
  /** Fighter-local velocity components (m/s). */
  forward: number;
  right: number;
}

/** Cross-fade time when a strike starts, changes or is cancelled (s). */
export const STRIKE_XFADE = 0.08;
/** Hit reaction envelope: attack and total duration (s). */
const HIT_ATTACK = 0.05;
const HIT_END = 0.5;

const IDX = {
  hipsX: rc('hips'), hipsY: rc('hips', 1), spine: rc('spine'), spineZ: rc('spine', 2), chest: rc('chest'),
  chestY: rc('chest', 1), neck: rc('neck'), neckY: rc('neck', 1), neckZ: rc('neck', 2), head: rc('head'),
  headY: rc('head', 1), headZ: rc('head', 2), upperArmL: rc('upperArmL'), upperArmLY: rc('upperArmL', 1),
  foreArmL: rc('foreArmL'), upperArmR: rc('upperArmR'), foreArmR: rc('foreArmR'), thighL: rc('thighL'),
  thighLZ: rc('thighL', 2), shinL: rc('shinL'), footL: rc('footL'), thighR: rc('thighR'), thighRZ: rc('thighR', 2),
  shinR: rc('shinR'), footR: rc('footR'),
};

function smoothstep(x: number): number {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  return x * x * (3 - 2 * x);
}

export class AnimationController {
  private readonly current = new Float32Array(CH);
  private readonly target = new Float32Array(CH);
  private readonly cycle = new Float32Array(CH);
  /** Strike layer output (delta) and cross-fade snapshot. */
  private readonly strikeOut = new Float32Array(CH);
  private readonly strikeFrom = new Float32Array(CH);
  private readonly lib: PoseLibrary;
  private phase = 0;
  private time = Math.random() * 10;
  private moveWeight = 0;
  private dirF = 1;
  private dirR = 0;
  private leanF = 0;
  private leanR = 0;
  private initialised = false;
  // Strike tracking.
  private lastStrike: StrikeId | null = null;
  private lastBody = false;
  private lastStrikeTime = 0;
  private xfade = STRIKE_XFADE;
  /** Smoothed 0..1 "busy striking" weight, damps idle sway and stride. */
  private strikeEnv = 0;

  constructor(
    private readonly bones: THREE.Bone[],
    private readonly restPositions: THREE.Vector3[],
    private readonly style: StanceStyle,
  ) {
    this.lib = getPoseLibrary(bones, restPositions, style);
  }

  update(dt: number, loco: LocomotionInput, combat?: CombatAnimState): void {
    this.time += dt;
    const speed = Math.hypot(loco.forward, loco.right);

    // Smoothed locomotion parameters.
    const kMove = 1 - Math.exp(-10 * dt);
    const targetWeight = Math.min(1, speed / 1.1);
    this.moveWeight += (targetWeight - this.moveWeight) * kMove;
    if (speed > 0.05) {
      this.dirF += (loco.forward / speed - this.dirF) * kMove;
      this.dirR += (loco.right / speed - this.dirR) * kMove;
    }
    this.leanF += (Math.max(-1, Math.min(1, loco.forward / 3)) - this.leanF) * kMove;
    this.leanR += (Math.max(-1, Math.min(1, loco.right / 3)) - this.leanR) * kMove;

    // Stride: one full cycle = two steps. Step length grows slightly with speed.
    const stepLen = 0.42 + 0.08 * speed;
    this.phase += (speed / stepLen) * Math.PI * dt;
    if (this.phase > 1e4) this.phase -= Math.PI * 2 * 1000;

    const striking = combat !== undefined && combat.strike !== null;
    this.strikeEnv += ((striking ? 1 : 0) - this.strikeEnv) * (1 - Math.exp(-20 * dt));
    const block = combat ? Math.max(0, Math.min(1, combat.block)) : 0;

    buildStancePose(this.style, this.target);
    this.applyLean(this.target);

    // Blend base pose (prevents snapping when later layers switch target poses).
    const k = this.initialised ? 1 - Math.exp(-14 * dt) : 1;
    this.initialised = true;
    const cur = this.current;
    const tgt = this.target;
    for (let i = 0; i < CH; i++) cur[i] += (tgt[i] - cur[i]) * k;

    // Additive layers.
    const c = this.cycle;
    c.fill(0);
    const busy = Math.max(this.strikeEnv, block);
    this.buildLocomotion(c, 1 - 0.8 * this.strikeEnv);
    this.buildIdle(c, 1 - 0.8 * busy);
    this.buildStrike(dt, combat);
    const so = this.strikeOut;
    for (let i = 0; i < CH; i++) c[i] += so[i];
    const bw = block * (1 - this.strikeEnv);
    if (bw > 0.001) {
      const b = this.lib.block;
      for (let i = 0; i < CH; i++) c[i] += b[i] * bw;
    }
    if (combat) this.buildHit(c, combat);

    this.apply();
  }

  private applyLean(t: Float32Array): void {
    // Lean into movement direction a little.
    t[IDX.spine] += this.leanF * 0.09;
    t[IDX.spineZ] += -this.leanR * 0.07;
    t[HIPS_POS + 1] -= Math.abs(this.leanF) * 0.015;
  }

  private buildLocomotion(c: Float32Array, damp: number): void {
    const w = this.moveWeight * damp;
    if (w < 0.001) return;
    const sw = Math.sin(this.phase);
    const liftA = Math.max(0, sw);
    const liftB = Math.max(0, -sw);
    const f = this.dirF;
    const rr = this.dirR;
    // Sagittal swing (forward/back), lateral shuffle and knee lift.
    c[IDX.thighL] += (-sw * 0.34 * f - liftA * 0.22) * w;
    c[IDX.thighR] += (sw * 0.34 * f - liftB * 0.22) * w;
    c[IDX.shinL] += liftA * 0.45 * w;
    c[IDX.shinR] += liftB * 0.45 * w;
    c[IDX.thighLZ] += sw * 0.16 * rr * w;
    c[IDX.thighRZ] += sw * 0.16 * rr * w;
    c[IDX.footL] += liftA * 0.2 * w;
    c[IDX.footR] += liftB * 0.2 * w;
    // Pelvis bob and counter-rotation.
    c[HIPS_POS + 1] += (Math.abs(Math.cos(this.phase)) - 1) * 0.022 * w;
    c[IDX.hipsY] += sw * 0.05 * w;
    c[IDX.chestY] -= sw * 0.04 * w;
    // Guard stays up but rides with the step.
    c[IDX.upperArmL] += sw * 0.04 * w;
    c[IDX.upperArmR] -= sw * 0.04 * w;
  }

  private buildIdle(c: Float32Array, sway: number): void {
    const s = this.style;
    const t = this.time;
    const idle = (1 - this.moveWeight * 0.6) * sway;
    const bounce = Math.abs(Math.sin(t * Math.PI * s.bounceHz));
    c[HIPS_POS + 1] += (bounce - 0.5) * s.bounce * idle;
    c[IDX.shinL] += bounce * s.bounce * 3 * idle;
    c[IDX.shinR] += bounce * s.bounce * 3 * idle;
    // Breathing and subtle guard motion.
    const breath = Math.sin(t * 2 * Math.PI * 0.45);
    c[IDX.chest] += breath * 0.012;
    c[IDX.upperArmL] += Math.sin(t * 2.3) * 0.035 * sway;
    c[IDX.upperArmLY] += Math.sin(t * 1.7 + 1) * 0.03 * sway;
    c[IDX.upperArmR] += Math.sin(t * 2.1 + 2) * 0.03 * sway;
    c[IDX.foreArmL] += Math.sin(t * 2.6 + 0.5) * 0.05 * sway;
    c[HIPS_POS] += Math.sin(t * 0.9) * 0.012 * sway;
    c[IDX.hipsY] += Math.sin(t * 0.7) * 0.04 * sway;
    c[IDX.headY] += Math.sin(t * 0.8 + 3) * 0.04 * sway;
  }

  /**
   * Strike layer: evaluates the current strike's key-pose curve directly from strike
   * time (no exponential lag), cross-fading from the previous output when the strike
   * starts, changes or ends.
   */
  private buildStrike(dt: number, combat: CombatAnimState | undefined): void {
    const id = combat ? combat.strike : null;
    const body = id !== null && combat!.level === 'body' && STRIKES[id].canTargetBody;
    const time = combat ? combat.strikeTime : 0;
    const out = this.strikeOut;
    const from = this.strikeFrom;
    if (id !== this.lastStrike || body !== this.lastBody || (id !== null && time < this.lastStrikeTime - 1e-4)) {
      from.set(out);
      this.xfade = 0;
      this.lastStrike = id;
      this.lastBody = body;
    }
    this.lastStrikeTime = time;
    this.xfade += dt;
    const xw = smoothstep(this.xfade / STRIKE_XFADE);

    if (id === null) {
      if (xw >= 1) {
        out.fill(0);
      } else {
        const kf = 1 - xw;
        for (let i = 0; i < CH; i++) out[i] = from[i] * kf;
      }
      return;
    }

    const def = STRIKES[id];
    const keys = this.lib.strikes[id];
    const sc = Math.max(0.05, combat!.strikeTimeScale);
    const tS = def.startup * sc;
    const tA = def.active * sc;
    const tR = def.recovery * sc;
    const ext = body && keys.extendBody ? keys.extendBody : keys.extend;
    const windFrac = def.kind === 'kick' ? 0.5 : def.path === 'straight' ? 0.35 : 0.45;

    // Express the pose as a blend of up to two key buffers: A·wa + B·wb.
    let A: Float32Array = keys.windup;
    let B: Float32Array = ext;
    let wa = 0;
    let wb = 0;
    if (time < tS) {
      const u = Math.max(0, time) / tS;
      if (u < windFrac) {
        wa = smoothstep(u / windFrac);
      } else {
        const v = smoothstep((u - windFrac) / (1 - windFrac));
        wa = 1 - v;
        wb = v;
      }
    } else if (time < tS + tA) {
      wb = 1;
    } else {
      const v = Math.min(1, (time - tS - tA) / tR);
      if (keys.retract) {
        A = keys.retract;
        if (v < 0.4) {
          const q = smoothstep(v / 0.4);
          wb = 1 - q;
          wa = q;
        } else {
          wa = 1 - smoothstep((v - 0.4) / 0.6);
        }
      } else {
        wb = 1 - smoothstep(v);
      }
    }
    for (let i = 0; i < CH; i++) {
      const p = A[i] * wa + B[i] * wb;
      out[i] = xw >= 1 ? p : from[i] + (p - from[i]) * xw;
    }
  }

  /** Hit reaction: additive snap with fast attack and smooth decay. */
  private buildHit(c: Float32Array, cs: CombatAnimState): void {
    if (cs.hitZone === null || cs.hitAge >= HIT_END || cs.hitAge < 0) return;
    const age = cs.hitAge;
    const env = smoothstep(age / HIT_ATTACK) * (1 - smoothstep((age - HIT_ATTACK) / (HIT_END - HIT_ATTACK)));
    const s = env * Math.max(0, Math.min(1, cs.hitStrength));
    if (s < 1e-4) return;
    const side = Math.max(-1, Math.min(1, cs.hitSide));
    if (cs.hitBlocked) {
      // Guard gets knocked back into the face, small head nod back.
      const j = s * 0.35;
      c[IDX.upperArmL] += 0.35 * j;
      c[IDX.upperArmR] += 0.35 * j;
      c[IDX.foreArmL] -= 0.2 * j;
      c[IDX.foreArmR] -= 0.2 * j;
      c[IDX.neck] -= 0.12 * j;
      c[IDX.spine] -= 0.06 * j;
      c[IDX.chestY] -= side * 0.1 * j;
      c[HIPS_POS + 2] -= 0.025 * j;
      return;
    }
    const straight = 1 - Math.abs(side);
    switch (cs.hitZone) {
      case 'head':
        // Turn and tilt away from the side the blow came from; straight shots snap back.
        c[IDX.headY] -= side * 0.45 * s;
        c[IDX.neckY] -= side * 0.25 * s;
        c[IDX.headZ] += side * 0.3 * s;
        c[IDX.neckZ] += side * 0.15 * s;
        c[IDX.head] -= (0.12 + 0.35 * straight) * s;
        c[IDX.neck] -= (0.06 + 0.25 * straight) * s;
        c[IDX.chest] -= 0.08 * s;
        c[IDX.chestY] -= side * 0.08 * s;
        c[HIPS_POS + 2] -= 0.03 * s;
        break;
      case 'body':
        // Crunch forward around the impact, hips pushed back, chin drops.
        c[IDX.spine] += 0.3 * s;
        c[IDX.chest] += 0.2 * s;
        c[IDX.spineZ] += side * 0.12 * s;
        c[IDX.neck] += 0.1 * s;
        c[HIPS_POS + 2] -= 0.05 * s;
        c[HIPS_POS + 1] -= 0.03 * s;
        c[IDX.upperArmL] += 0.2 * s;
        c[IDX.upperArmR] += 0.2 * s;
        break;
      case 'legs': {
        // Knee buckles: lead leg for kicks from the left / straight, rear leg otherwise.
        const lead = side >= 0;
        const thigh = lead ? IDX.thighL : IDX.thighR;
        const shin = lead ? IDX.shinL : IDX.shinR;
        const foot = lead ? IDX.footL : IDX.footR;
        c[thigh] -= 0.25 * s;
        c[shin] += 0.5 * s;
        c[foot] -= 0.2 * s;
        c[HIPS_POS + 1] -= 0.06 * s;
        c[IDX.hipsX] += 0.05 * s;
        c[IDX.spineZ] += (lead ? 0.1 : -0.1) * s;
        break;
      }
    }
  }

  private apply(): void {
    const cur = this.current;
    const cyc = this.cycle;
    for (let b = 0; b < NB; b++) {
      const i = b * 3;
      this.bones[b].rotation.set(cur[i] + cyc[i], cur[i + 1] + cyc[i + 1], cur[i + 2] + cyc[i + 2]);
    }
    const hips = this.bones[0];
    const rest = this.restPositions[0];
    hips.position.set(
      rest.x + cur[HIPS_POS] + cyc[HIPS_POS],
      rest.y + cur[HIPS_POS + 1] + cyc[HIPS_POS + 1],
      rest.z + cur[HIPS_POS + 2] + cyc[HIPS_POS + 2],
    );
  }
}
