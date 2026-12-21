import type * as THREE from 'three';
import { BONE_INDEX, BONE_NAMES, type BoneName } from '../fighter/FighterModel';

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

  update(dt: number, loco: LocomotionInput): void {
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

    this.apply();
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
