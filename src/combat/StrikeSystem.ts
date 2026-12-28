/**
 * Strike definitions and the per-fighter strike state machine (spec part 5).
 *
 * Pure data and logic: no Three.js, no rendering. All times are simulation seconds.
 * A strike has three separate phases: startup → active (hit window) → recovery.
 * Animation reads the same phase timing, so the limb extends exactly during the active window.
 */
export type StrikeId =
  | 'jab' | 'cross' | 'leadHook' | 'rearHook' | 'leadUppercut' | 'rearUppercut'
  | 'frontKick' | 'lowKick' | 'bodyKick' | 'headKick' | 'knee' | 'elbow';

export type TargetRegion = 'head' | 'body' | 'leg';
export type Limb = 'leadHand' | 'rearHand' | 'leadLeg' | 'rearLeg';

export interface StrikeDef {
  id: StrikeId;
  name: string;
  cls: 'punch' | 'kick';
  limb: Limb;
  /** Base damage before modifiers (spec 5.2). */
  damage: number;
  stamina: number;
  startupMs: number;
  activeMs: number;
  recoveryMs: number;
  /** Default target and the contact heights (m) of the limb tip per target it can reach. */
  target: TargetRegion;
  heights: Partial<Record<TargetRegion, number>>;
  /** Forward distance (m) of the striking tip from the attacker's centre at full extension. */
  reach: number;
  /** Forward step (m) the attacker takes during startup. */
  lunge: number;
  /** Lateral tip position (local +X = attacker's left). For sweeping strikes: start → end over the active window. */
  sideFrom: number;
  sideTo: number;
  /** Tip rises by this much (m) over the active window (uppercuts, knees). */
  rise: number;
  tipRadius: number;
  /** Centre distance (m) below which the strike is jammed ("slightly too close"). */
  optMin: number;
  /** Heavy strikes: whiffs add recovery and cannot be combo-cancelled. */
  heavy: boolean;
}

const P = 'punch';
const K = 'kick';

/** Spec 5.2 tuning table. Geometry values are tuned to the procedural rig. */
export const STRIKES: Record<StrikeId, StrikeDef> = {
  jab: {
    id: 'jab', name: 'Jab', cls: P, limb: 'leadHand', damage: 5, stamina: 4, startupMs: 140, activeMs: 90, recoveryMs: 260,
    target: 'head', heights: { head: 1.6, body: 1.2 }, reach: 0.92, lunge: 0.22, sideFrom: 0.08, sideTo: 0.04, rise: 0, tipRadius: 0.065, optMin: 0.7, heavy: false,
  },
  cross: {
    id: 'cross', name: 'Cross', cls: P, limb: 'rearHand', damage: 9, stamina: 7, startupMs: 190, activeMs: 100, recoveryMs: 380,
    target: 'head', heights: { head: 1.6, body: 1.2 }, reach: 0.98, lunge: 0.16, sideFrom: -0.04, sideTo: 0.0, rise: 0, tipRadius: 0.065, optMin: 0.7, heavy: false,
  },
  leadHook: {
    id: 'leadHook', name: 'Lead hook', cls: P, limb: 'leadHand', damage: 8, stamina: 7, startupMs: 210, activeMs: 110, recoveryMs: 400,
    target: 'head', heights: { head: 1.6, body: 1.2 }, reach: 0.62, lunge: 0.1, sideFrom: 0.5, sideTo: -0.15, rise: 0, tipRadius: 0.07, optMin: 0.4, heavy: false,
  },
  rearHook: {
    id: 'rearHook', name: 'Rear hook', cls: P, limb: 'rearHand', damage: 11, stamina: 9, startupMs: 210, activeMs: 110, recoveryMs: 480,
    target: 'head', heights: { head: 1.6, body: 1.2 }, reach: 0.62, lunge: 0.12, sideFrom: -0.5, sideTo: 0.15, rise: 0, tipRadius: 0.07, optMin: 0.4, heavy: true,
  },
  leadUppercut: {
    id: 'leadUppercut', name: 'Lead uppercut', cls: P, limb: 'leadHand', damage: 8, stamina: 7, startupMs: 190, activeMs: 100, recoveryMs: 380,
    target: 'head', heights: { head: 1.58, body: 1.18 }, reach: 0.5, lunge: 0.12, sideFrom: 0.06, sideTo: 0.04, rise: 0.3, tipRadius: 0.07, optMin: 0.3, heavy: false,
  },
  rearUppercut: {
    id: 'rearUppercut', name: 'Rear uppercut', cls: P, limb: 'rearHand', damage: 11, stamina: 9, startupMs: 190, activeMs: 100, recoveryMs: 460,
    target: 'head', heights: { head: 1.58, body: 1.18 }, reach: 0.52, lunge: 0.12, sideFrom: -0.06, sideTo: -0.02, rise: 0.3, tipRadius: 0.07, optMin: 0.3, heavy: true,
  },
  frontKick: {
    id: 'frontKick', name: 'Front kick', cls: K, limb: 'leadLeg', damage: 7, stamina: 7, startupMs: 220, activeMs: 110, recoveryMs: 420,
    target: 'body', heights: { body: 1.1 }, reach: 1.12, lunge: 0.1, sideFrom: 0.08, sideTo: 0.06, rise: 0, tipRadius: 0.09, optMin: 0.85, heavy: false,
  },
  lowKick: {
    id: 'lowKick', name: 'Low kick', cls: K, limb: 'rearLeg', damage: 8, stamina: 7, startupMs: 220, activeMs: 120, recoveryMs: 430,
    target: 'leg', heights: { leg: 0.45 }, reach: 0.85, lunge: 0.05, sideFrom: -0.6, sideTo: 0.2, rise: 0, tipRadius: 0.09, optMin: 0.6, heavy: false,
  },
  bodyKick: {
    id: 'bodyKick', name: 'Body kick', cls: K, limb: 'rearLeg', damage: 12, stamina: 12, startupMs: 280, activeMs: 120, recoveryMs: 620,
    target: 'body', heights: { body: 1.15 }, reach: 0.9, lunge: 0.08, sideFrom: -0.7, sideTo: 0.15, rise: 0, tipRadius: 0.1, optMin: 0.7, heavy: true,
  },
  headKick: {
    id: 'headKick', name: 'Head kick', cls: K, limb: 'rearLeg', damage: 17, stamina: 17, startupMs: 340, activeMs: 130, recoveryMs: 850,
    target: 'head', heights: { head: 1.6 }, reach: 0.9, lunge: 0.08, sideFrom: -0.75, sideTo: 0.1, rise: 0, tipRadius: 0.1, optMin: 0.75, heavy: true,
  },
  knee: {
    id: 'knee', name: 'Knee', cls: K, limb: 'rearLeg', damage: 12, stamina: 11, startupMs: 200, activeMs: 100, recoveryMs: 520,
    target: 'body', heights: { body: 1.05 }, reach: 0.5, lunge: 0.15, sideFrom: -0.05, sideTo: -0.02, rise: 0.25, tipRadius: 0.09, optMin: 0.25, heavy: false,
  },
  elbow: {
    id: 'elbow', name: 'Elbow', cls: P, limb: 'rearHand', damage: 10, stamina: 9, startupMs: 180, activeMs: 90, recoveryMs: 460,
    target: 'head', heights: { head: 1.58 }, reach: 0.58, lunge: 0.1, sideFrom: -0.35, sideTo: 0.1, rise: 0, tipRadius: 0.07, optMin: 0.25, heavy: false,
  },
};

export const STRIKE_TUNING = {
  inputBufferS: 0.15,
  maxCombo: 4,
  comboWindowS: 0.35,
  /** A combo follow-up may cancel recovery once this fraction of it has elapsed. */
  comboCancelFraction: 0.4,
  /** Feint/cancel allowed during this fraction of startup (refunds half the stamina). */
  cancelableStartupFraction: 0.5,
  /** Whiffed heavy strikes: recovery × this. */
  heavyWhiffRecoveryMul: 1.35,
  /** Same strike repeated within this time counts as spam. */
  repeatWindowS: 2.0,
  repeatPenaltyPerRepeat: 0.1,
  repeatPenaltyFloor: 0.7,
  /** Counter window after a successful dodge: startup × and damage ×. */
  counterStartupMul: 0.85,
};

export type StrikePhase = 'idle' | 'startup' | 'active' | 'recovery';

export interface StrikeTiming {
  startup: number;
  active: number;
  recovery: number;
}

/**
 * Speed attribute → timing multiplier. 75 is neutral; 90 is 6% faster, 65 is 4% slower.
 * Low stamina and the counter window multiply in on top.
 */
export function speedTimingMultiplier(speedAttr: number): number {
  return 1 + ((75 - speedAttr) / 100) * 0.4;
}

export function resolveTiming(def: StrikeDef, speedAttr: number, staminaTimingMul: number, counterBoost: boolean, out: StrikeTiming): StrikeTiming {
  const m = speedTimingMultiplier(speedAttr) * staminaTimingMul;
  out.startup = (def.startupMs / 1000) * m * (counterBoost ? STRIKE_TUNING.counterStartupMul : 1);
  // The active window is a contact property; keep it nearly constant.
  out.active = def.activeMs / 1000;
  out.recovery = (def.recoveryMs / 1000) * m;
  return out;
}

/** Strike state of one fighter. */
export class StrikeState {
  def: StrikeDef | null = null;
  target: TargetRegion = 'head';
  elapsed = 0;
  readonly timing: StrikeTiming = { startup: 0, active: 0, recovery: 0 };
  /** Recovery used for this strike (may be extended by a heavy whiff). */
  recoveryTotal = 0;
  hasHit = false;
  /** True once the active window ended without contact. */
  whiffed = false;
  counterBoost = false;
  /** Strikes thrown in the current combo, including the current one. */
  comboCount = 0;
  /** Simulation time when the last active window ended. */
  lastActiveEnd = -Infinity;
  /** Repetition tracking (spam penalty). */
  lastId: StrikeId | null = null;
  lastStartTime = -Infinity;
  repeatCount = 0;
  /** Buffered strike request. */
  bufferedId: StrikeId | null = null;
  bufferedBody = false;
  bufferedAt = -Infinity;

  get phase(): StrikePhase {
    if (!this.def) return 'idle';
    const t = this.timing;
    if (this.elapsed < t.startup) return 'startup';
    if (this.elapsed < t.startup + t.active) return 'active';
    return 'recovery';
  }

  /** Normalised progress (0..1) within the current phase. */
  get phaseProgress(): number {
    if (!this.def) return 0;
    const t = this.timing;
    const e = this.elapsed;
    if (e < t.startup) return t.startup > 0 ? e / t.startup : 1;
    if (e < t.startup + t.active) return (e - t.startup) / t.active;
    return this.recoveryTotal > 0 ? Math.min(1, (e - t.startup - t.active) / this.recoveryTotal) : 1;
  }

  get busy(): boolean {
    return this.def !== null;
  }

  request(id: StrikeId, body: boolean, now: number): void {
    this.bufferedId = id;
    this.bufferedBody = body;
    this.bufferedAt = now;
  }

  clearBuffer(): void {
    this.bufferedId = null;
  }

  hasValidBuffer(now: number): boolean {
    return this.bufferedId !== null && now - this.bufferedAt <= STRIKE_TUNING.inputBufferS + 1e-9;
  }

  /**
   * Whether a new strike may start now: from idle, or as a combo follow-up that cancels
   * the tail of recovery (not after a heavy whiff, not past the combo limit).
   */
  canStartNew(): boolean {
    if (!this.def) return true;
    if (this.phase !== 'recovery') return false;
    if (this.whiffed && this.def.heavy) return false;
    if (this.comboCount >= STRIKE_TUNING.maxCombo) return false;
    const recElapsed = this.elapsed - this.timing.startup - this.timing.active;
    return recElapsed >= this.recoveryTotal * STRIKE_TUNING.comboCancelFraction;
  }

  /** Whether the current strike can still be cancelled (feint / defensive cancel). */
  canCancel(): boolean {
    return this.phase === 'startup' && this.elapsed <= this.timing.startup * STRIKE_TUNING.cancelableStartupFraction;
  }

  /** Damage multiplier for spamming the same strike (applied to the strike being started). */
  repetitionMultiplier(): number {
    return Math.max(STRIKE_TUNING.repeatPenaltyFloor, 1 - this.repeatCount * STRIKE_TUNING.repeatPenaltyPerRepeat);
  }

  start(def: StrikeDef, target: TargetRegion, timing: StrikeTiming, now: number, counterBoost: boolean): void {
    const chaining = this.def !== null || now - this.lastActiveEnd <= STRIKE_TUNING.comboWindowS;
    this.comboCount = chaining ? this.comboCount + 1 : 1;
    if (this.lastId === def.id && now - this.lastStartTime <= STRIKE_TUNING.repeatWindowS) this.repeatCount++;
    else this.repeatCount = 0;
    this.lastId = def.id;
    this.lastStartTime = now;
    this.def = def;
    this.target = target;
    this.elapsed = 0;
    this.timing.startup = timing.startup;
    this.timing.active = timing.active;
    this.timing.recovery = timing.recovery;
    this.recoveryTotal = timing.recovery;
    this.hasHit = false;
    this.whiffed = false;
    this.counterBoost = counterBoost;
    this.bufferedId = null;
  }

  /**
   * Advance by dt. Returns 'activeEnded' on the step the active window closes
   * (so the caller can resolve a whiff), 'finished' when recovery completes.
   */
  step(dt: number, now: number): 'none' | 'activeEnded' | 'finished' {
    if (!this.def) return 'none';
    const before = this.elapsed;
    this.elapsed += dt;
    const activeEnd = this.timing.startup + this.timing.active;
    let result: 'none' | 'activeEnded' | 'finished' = 'none';
    if (before < activeEnd && this.elapsed >= activeEnd) {
      this.lastActiveEnd = now;
      if (!this.hasHit) {
        this.whiffed = true;
        if (this.def.heavy) this.recoveryTotal = this.timing.recovery * STRIKE_TUNING.heavyWhiffRecoveryMul;
      }
      result = 'activeEnded';
    }
    if (this.elapsed >= activeEnd + this.recoveryTotal) {
      this.def = null;
      this.elapsed = 0;
      // Combo continues only if the next strike starts within the window.
      return 'finished';
    }
    return result;
  }

  /** Abort the current strike (feint, interrupted by a hit). */
  cancel(now: number): void {
    if (this.def && this.phase !== 'recovery') this.lastActiveEnd = now;
    this.def = null;
    this.elapsed = 0;
  }

  reset(): void {
    this.def = null;
    this.elapsed = 0;
    this.comboCount = 0;
    this.lastActiveEnd = -Infinity;
    this.lastId = null;
    this.lastStartTime = -Infinity;
    this.repeatCount = 0;
    this.bufferedId = null;
  }
}

/** Resolve the target region: X/body modifier retargets strikes that can reach the body. */
export function resolveTarget(def: StrikeDef, bodyModifier: boolean): TargetRegion {
  if (bodyModifier && def.heights.body !== undefined) return 'body';
  return def.target;
}
