import type * as THREE from 'three';
import type { DodgeDir, GuardType } from '../combat/DefenseSystem';
import type { StrikeId } from '../combat/StrikeSystem';
import { BONE_INDEX, BONE_NAMES, type BoneName } from '../fighter/FighterModel';
import { CHAMBER_POINT, DODGE_POSES, GUARD_POSES, type PoseEntry, REACTION_POSES, STRIKE_POSES } from './CombatPoses';

/**
 * Procedural pose animation for the fighter rig.
 *
 * Runs at RENDER frequency (smooth at any refresh rate) and is fed by interpolated
 * simulation state. The pose is built in layers:
 *   1. Base stance (archetype-specific style), exponentially blended so state
 *      changes never snap.
 *   2. Locomotion cycle (stride phase driven by actual ground speed, so feet do not
 *      slide noticeably and steps speed up with velocity).
 *   3. Idle life: breathing, bounce, guard sway.
 * Later phases add strike/defence/hurt layers on top through the same channel buffer.
 *
 * Bone rotations use Euler order YXZ (yaw outermost). For down-pointing limbs, negative
 * X swings the limb forward (+Z); for the spine positive X leans forward.
 */
const NB = BONE_NAMES.length;
const CH = NB * 3 + 3; // 3 rotation channels per bone + hips position offset (x, y, z)
const HIPS_POS = NB * 3;

export interface StanceStyle {
  /** Extra hip drop (m). */
  crouch: number;
  /** Extra forward torso lean (rad). */
  lean: number;
  /** Idle bounce amplitude (m) and frequency (Hz). */
  bounce: number;
  bounceHz: number;
  /** Raises (+) or lowers (−) the guard (rad on forearm bend). */
  guardHeight: number;
  /** Stance width multiplier. */
  width: number;
}

export const STANCE_STYLES: Record<'striker' | 'wrestler' | 'bjj', StanceStyle> = {
  // Light, bouncy, upright, high tight guard.
  striker: { crouch: 0.0, lean: 0.0, bounce: 0.022, bounceHz: 2.1, guardHeight: 0.1, width: 1.0 },
  // Low level-change-ready crouch, hands low and forward to hand-fight.
  wrestler: { crouch: 0.07, lean: 0.2, bounce: 0.006, bounceHz: 1.2, guardHeight: -0.35, width: 1.25 },
  // Square-ish, medium crouch, open hands for grips.
  bjj: { crouch: 0.035, lean: 0.1, bounce: 0.01, bounceHz: 1.5, guardHeight: -0.15, width: 1.1 },
};

/**
 * Combat state for the pose layers, sampled from the fixed-step simulation and
 * interpolated to the render time, so limbs move exactly with the hit windows.
 */
export interface CombatPoseInput {
  strike: StrikeId | null;
  /** Seconds since the strike started. */
  strikeElapsed: number;
  startup: number;
  active: number;
  recovery: number;
  guardShape: GuardType;
  guardLevel: number;
  dodgeDir: DodgeDir;
  /** 0..1 dodge displacement. */
  dodgeAmount: number;
  reaction: 'none' | 'head' | 'body' | 'legL' | 'legR' | 'block';
  reactionT: number;
  reactionDuration: number;
  reactionStrength: number;
}

export function makeCombatPoseInput(): CombatPoseInput {
  return {
    strike: null, strikeElapsed: 0, startup: 0, active: 0, recovery: 0,
    guardShape: 'none', guardLevel: 0, dodgeDir: 'back', dodgeAmount: 0,
    reaction: 'none', reactionT: 0, reactionDuration: 0, reactionStrength: 0,
  };
}

/** A compiled pose: channel indices with value and mode, ready for blending. */
interface CompiledPose {
  ch: Int16Array;
  val: Float32Array;
  abs: Uint8Array;
}

interface CompiledStrike {
  /** Union of channels in chamber and extend. */
  ch: Int16Array;
  abs: Uint8Array;
  chamber: Float32Array;
  hasChamber: Uint8Array;
  extend: Float32Array;
  hasExtend: Uint8Array;
  usesChamber: boolean;
}

function channelOf(bone: BoneName | 'hipsPos', axis: 'x' | 'y' | 'z'): number {
  const a = axis === 'x' ? 0 : axis === 'y' ? 1 : 2;
  return bone === 'hipsPos' ? NB * 3 + a : BONE_INDEX[bone] * 3 + a;
}

function compilePose(entries: PoseEntry[]): CompiledPose {
  const ch = new Int16Array(entries.length);
  const val = new Float32Array(entries.length);
  const abs = new Uint8Array(entries.length);
  entries.forEach(([b, a, v, m], i) => {
    ch[i] = channelOf(b, a);
    val[i] = v;
    abs[i] = m === 'abs' ? 1 : 0;
  });
  return { ch, val, abs };
}

function compileStrike(chamber: PoseEntry[] | undefined, extend: PoseEntry[]): CompiledStrike {
  const keys = new Map<number, { abs: boolean; c?: number; e?: number }>();
  for (const [b, a, v, m] of chamber ?? []) {
    const k = channelOf(b, a);
    const o = keys.get(k) ?? { abs: m === 'abs' };
    o.c = v;
    keys.set(k, o);
  }
  for (const [b, a, v, m] of extend) {
    const k = channelOf(b, a);
    const o = keys.get(k) ?? { abs: m === 'abs' };
    o.abs = m === 'abs';
    o.e = v;
    keys.set(k, o);
  }
  const n = keys.size;
  const out: CompiledStrike = {
    ch: new Int16Array(n), abs: new Uint8Array(n), chamber: new Float32Array(n), hasChamber: new Uint8Array(n),
    extend: new Float32Array(n), hasExtend: new Uint8Array(n), usesChamber: !!chamber,
  };
  let i = 0;
  for (const [k, o] of keys) {
    out.ch[i] = k;
    out.abs[i] = o.abs ? 1 : 0;
    if (o.c !== undefined) { out.chamber[i] = o.c; out.hasChamber[i] = 1; }
    if (o.e !== undefined) { out.extend[i] = o.e; out.hasExtend[i] = 1; }
    i++;
  }
  return out;
}

const COMPILED_STRIKES = Object.fromEntries(
  Object.entries(STRIKE_POSES).map(([id, p]) => [id, compileStrike(p.chamber, p.extend)]),
) as Record<StrikeId, CompiledStrike>;
const COMPILED_GUARDS = { high: compilePose(GUARD_POSES.high), body: compilePose(GUARD_POSES.body) };
const COMPILED_DODGES = { left: compilePose(DODGE_POSES.left), right: compilePose(DODGE_POSES.right), back: compilePose(DODGE_POSES.back) };
const COMPILED_REACTIONS = {
  head: compilePose(REACTION_POSES.head), body: compilePose(REACTION_POSES.body), legL: compilePose(REACTION_POSES.legL),
  legR: compilePose(REACTION_POSES.legR), block: compilePose(REACTION_POSES.block),
};

function smooth01(t: number): number {
  t = t < 0 ? 0 : t > 1 ? 1 : t;
  return t * t * (3 - 2 * t);
}

export interface LocomotionInput {
  /** Fighter-local velocity components (m/s). */
  forward: number;
  right: number;
}

function r(name: BoneName): number {
  return BONE_INDEX[name] * 3;
}

export class AnimationController {
  private readonly current = new Float32Array(CH);
  private readonly target = new Float32Array(CH);
  private readonly cycle = new Float32Array(CH);
  private readonly final = new Float32Array(CH);
  private phase = 0;
  private time = Math.random() * 10;
  private moveWeight = 0;
  private dirF = 1;
  private dirR = 0;
  private leanF = 0;
  private leanR = 0;
  private initialised = false;

  constructor(
    private readonly bones: THREE.Bone[],
    private readonly restPositions: THREE.Vector3[],
    private readonly style: StanceStyle,
  ) {}

  update(dt: number, loco: LocomotionInput, combat?: Readonly<CombatPoseInput>): void {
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

    this.buildStance(this.target);
    this.applyLean(this.target);

    // Blend base pose (prevents snapping when later layers switch target poses).
    const k = this.initialised ? 1 - Math.exp(-14 * dt) : 1;
    this.initialised = true;
    const cur = this.current;
    const tgt = this.target;
    for (let i = 0; i < CH; i++) cur[i] += (tgt[i] - cur[i]) * k;

    // Unsmoothed cyclic layers.
    this.cycle.fill(0);
    this.buildLocomotion(this.cycle);
    this.buildIdle(this.cycle);

    const f = this.final;
    for (let i = 0; i < CH; i++) f[i] = cur[i] + this.cycle[i];
    if (combat) this.applyCombat(f, combat);
    this.apply();
  }

  /** Time-driven combat layers (not smoothed: they follow the simulation's phase timing exactly). */
  private applyCombat(f: Float32Array, c: Readonly<CombatPoseInput>): void {
    if (c.guardShape !== 'none' && c.guardLevel > 0) blendPose(f, COMPILED_GUARDS[c.guardShape], smooth01(c.guardLevel));
    if (c.strike) this.applyStrike(f, COMPILED_STRIKES[c.strike], c);
    if (c.dodgeAmount > 0) blendPose(f, COMPILED_DODGES[c.dodgeDir], c.dodgeAmount);
    if (c.reaction !== 'none' && c.reactionDuration > 0) {
      const t = c.reactionT;
      const attack = 0.05;
      const w = t < attack ? t / attack : 1 - smooth01((t - attack) / Math.max(0.01, c.reactionDuration - attack));
      blendPose(f, COMPILED_REACTIONS[c.reaction], w * c.reactionStrength);
    }
  }

  private applyStrike(f: Float32Array, p: CompiledStrike, c: Readonly<CombatPoseInput>): void {
    const e = c.strikeElapsed;
    const S = c.startup;
    const A = c.active;
    // Phase → (from, to, weight) between base (0), chamber (1) and extend (2).
    let from = 0;
    let to = 2;
    let w: number;
    if (e < S) {
      if (p.usesChamber) {
        const cp = S * CHAMBER_POINT;
        if (e < cp) { from = 0; to = 1; w = smooth01(e / cp); }
        else { from = 1; to = 2; w = smooth01((e - cp) / (S - cp)); }
      } else {
        // Accelerating extension (slow start, fast arrival).
        const t = e / S;
        w = t * t * (3 - 2 * t);
      }
    } else if (e < S + A) {
      w = 1;
    } else {
      from = 2;
      to = 0;
      w = smooth01((e - S - A) / Math.max(0.01, c.recovery));
    }
    for (let i = 0; i < p.ch.length; i++) {
      const k = p.ch[i];
      const base = f[k];
      const isAbs = p.abs[i] === 1;
      const ext = p.hasExtend[i] ? (isAbs ? p.extend[i] : base + p.extend[i]) : base;
      const cham = p.hasChamber[i] ? (isAbs ? p.chamber[i] : base + p.chamber[i]) : (base + ext) * 0.5;
      const a = from === 0 ? base : from === 1 ? cham : ext;
      const b = to === 0 ? base : to === 1 ? cham : ext;
      f[k] = a + (b - a) * w;
    }
  }

  private buildStance(t: Float32Array): void {
    const s = this.style;
    t.fill(0);
    // Orthodox stance: left side leads.
    t[r('hips') + 1] = -0.5;
    t[HIPS_POS + 1] = -0.045 - s.crouch;
    t[r('spine')] = 0.07 + s.lean * 0.6;
    t[r('spine') + 1] = -0.06;
    t[r('chest')] = 0.05 + s.lean * 0.4;
    t[r('chest') + 1] = -0.06;
    t[r('neck')] = -0.04 - s.lean * 0.5;
    t[r('neck') + 1] = 0.32;
    t[r('head')] = -0.04 - s.lean * 0.4;
    t[r('head') + 1] = 0.28;

    // Lead (left) arm: extended guard. Rear (right) arm: hand at the chin.
    const g = s.guardHeight;
    t[r('upperArmL')] = -0.95 + g * 0.3;
    t[r('upperArmL') + 1] = 0.45;
    t[r('upperArmL') + 2] = -0.12;
    t[r('foreArmL')] = -1.85 - g;
    t[r('handL')] = 0.15;
    t[r('upperArmR')] = -0.7 + g * 0.3;
    t[r('upperArmR') + 1] = 0.6;
    t[r('upperArmR') + 2] = 0.25;
    t[r('foreArmR')] = -2.3 - g;
    t[r('handR')] = 0.2;

    // Legs: knees bent, lead leg forward, rear heel slightly raised.
    const w = s.width;
    const bend = s.crouch * 2.2;
    t[r('thighL')] = -0.2 - bend;
    t[r('thighL') + 2] = 0.05 * w;
    t[r('thighL') + 1] = 0.25;
    t[r('shinL')] = 0.3 + bend * 1.6;
    t[r('footL')] = -0.1 - bend * 0.6;
    t[r('footL') + 1] = 0.15;
    t[r('thighR')] = 0.1 - bend;
    t[r('thighR') + 2] = -0.08 * w;
    t[r('thighR') + 1] = 0.3;
    t[r('shinR')] = 0.32 + bend * 1.6;
    t[r('footR')] = -0.35 - bend * 0.6;
    t[r('footR') + 1] = 0.2;
  }

  private applyLean(t: Float32Array): void {
    // Lean into movement direction a little.
    t[r('spine')] += this.leanF * 0.09;
    t[r('spine') + 2] += -this.leanR * 0.07;
    t[HIPS_POS + 1] -= Math.abs(this.leanF) * 0.015;
  }

  private buildLocomotion(c: Float32Array): void {
    const w = this.moveWeight;
    if (w < 0.001) return;
    const sw = Math.sin(this.phase);
    const liftA = Math.max(0, sw);
    const liftB = Math.max(0, -sw);
    const f = this.dirF;
    const rr = this.dirR;
    // Sagittal swing (forward/back), lateral shuffle and knee lift.
    c[r('thighL')] += (-sw * 0.34 * f - liftA * 0.22) * w;
    c[r('thighR')] += (sw * 0.34 * f - liftB * 0.22) * w;
    c[r('shinL')] += liftA * 0.45 * w;
    c[r('shinR')] += liftB * 0.45 * w;
    c[r('thighL') + 2] += sw * 0.16 * rr * w;
    c[r('thighR') + 2] += sw * 0.16 * rr * w;
    c[r('footL')] += liftA * 0.2 * w;
    c[r('footR')] += liftB * 0.2 * w;
    // Pelvis bob and counter-rotation.
    c[HIPS_POS + 1] += (Math.abs(Math.cos(this.phase)) - 1) * 0.022 * w;
    c[r('hips') + 1] += sw * 0.05 * w;
    c[r('chest') + 1] -= sw * 0.04 * w;
    // Guard stays up but rides with the step.
    c[r('upperArmL')] += sw * 0.04 * w;
    c[r('upperArmR')] -= sw * 0.04 * w;
  }

  private buildIdle(c: Float32Array): void {
    const s = this.style;
    const t = this.time;
    const idle = 1 - this.moveWeight * 0.6;
    const bounce = Math.abs(Math.sin(t * Math.PI * s.bounceHz));
    c[HIPS_POS + 1] += (bounce - 0.5) * s.bounce * idle;
    c[r('shinL')] += bounce * s.bounce * 3 * idle;
    c[r('shinR')] += bounce * s.bounce * 3 * idle;
    // Breathing and subtle guard motion.
    const breath = Math.sin(t * 2 * Math.PI * 0.45);
    c[r('chest')] += breath * 0.012;
    c[r('upperArmL')] += Math.sin(t * 2.3) * 0.035;
    c[r('upperArmL') + 1] += Math.sin(t * 1.7 + 1) * 0.03;
    c[r('upperArmR')] += Math.sin(t * 2.1 + 2) * 0.03;
    c[r('foreArmL')] += Math.sin(t * 2.6 + 0.5) * 0.05;
    c[HIPS_POS] += Math.sin(t * 0.9) * 0.012;
    c[r('hips') + 1] += Math.sin(t * 0.7) * 0.04;
    c[r('head') + 1] += Math.sin(t * 0.8 + 3) * 0.04;
  }

  private apply(): void {
    const f = this.final;
    for (let b = 0; b < NB; b++) {
      const i = b * 3;
      this.bones[b].rotation.set(f[i], f[i + 1], f[i + 2]);
    }
    const hips = this.bones[0];
    const rest = this.restPositions[0];
    hips.position.set(rest.x + f[HIPS_POS], rest.y + f[HIPS_POS + 1], rest.z + f[HIPS_POS + 2]);
  }
}

/** Blend a compiled pose into the channel buffer with weight w (abs: lerp, add: scaled delta). */
function blendPose(f: Float32Array, p: CompiledPose, w: number): void {
  for (let i = 0; i < p.ch.length; i++) {
    const k = p.ch[i];
    if (p.abs[i]) f[k] += (p.val[i] - f[k]) * w;
    else f[k] += p.val[i] * w;
  }
}
