/**
 * Per-fighter strike state machine: idle → startup → active → recovery → idle.
 *
 * - Phase lengths = StrikeDef times × timeScale, timeScale = strikeSpeedFactor(attribute)
 *   × fatigueTimeFactor(stamina), fixed when the strike starts. punchSpeed drives punches,
 *   kickSpeed kicks; 90 → 0.95, 65 → 1.07 (faster fighters have shorter phases).
 * - A strike command is always put into a one-slot buffer (latest wins, expires after
 *   `bufferTime`). The buffered strike starts as soon as the fighter is free (no strike,
 *   no stun) or early inside the last `cancelWindow × timeScale` seconds of recovery
 *   (combo cancel). So an idle fighter starts it in the same step.
 * - Body level is taken from commands.bodyLevel at the time the key was pressed.
 * - A strike that starts in a step has already advanced by that step's dt
 *   (prevElapsed = 0, elapsed = dt), so a phase lasting N steps really lasts N steps.
 * - Starting a strike costs stamina (StaminaSystem.strikeStaminaCost).
 *
 * Pure math, no allocations.
 */
import type { CombatCommands, StrikeId, StrikePhase } from './CombatTypes';
import { STRIKES, strikeLevel, type StrikeDef } from './StrikeData';
import type { FighterCombatState } from './FighterCombatState';
import { fatigueTimeFactor, STAMINA, strikeStaminaCost } from './StaminaSystem';
import { localToWorld, type Vec3 } from './HitDetection';
import type { FighterMovement } from '../fighter/FighterMovement';

export const STRIKE_TUNING = {
  /** Buffered strike expires after this many seconds. */
  bufferTime: 0.3,
  /** strikeSpeedFactor = refFactor − (attr − refAttr) × slope: 65 → 1.07, 90 → 0.95. */
  refAttr: 65,
  refFactor: 1.07,
  slope: 0.0048,
  minFactor: 0.85,
  maxFactor: 1.25,
} as const;

/** Attribute speed → phase duration multiplier. */
export function strikeSpeedFactor(speedAttr: number): number {
  const T = STRIKE_TUNING;
  const f = T.refFactor - (speedAttr - T.refAttr) * T.slope;
  return f < T.minFactor ? T.minFactor : f > T.maxFactor ? T.maxFactor : f;
}

/** Full time scale for a strike started now. */
export function strikeTimeScale(def: StrikeDef, s: FighterCombatState): number {
  const attr = def.kind === 'punch' ? s.attributes.punchSpeed : s.attributes.kickSpeed;
  return strikeSpeedFactor(attr) * fatigueTimeFactor(s.stamina);
}

export function phaseAt(def: StrikeDef, timeScale: number, t: number): StrikePhase {
  if (t < def.startup * timeScale) return 'startup';
  if (t < (def.startup + def.active) * timeScale) return 'active';
  return 'recovery';
}

/** 0..1 progress through the active phase at strike time t. */
export function activeProgress(def: StrikeDef, timeScale: number, t: number): number {
  const p = (t - def.startup * timeScale) / (def.active * timeScale);
  return p < 0 ? 0 : p > 1 ? 1 : p;
}

/** World-space hit-sphere centre of a strike at active progress p. */
export function strikeSpherePosition(
  out: Vec3,
  def: StrikeDef,
  bodyLevel: boolean,
  p: number,
  m: FighterMovement,
  heightScale: number,
): Vec3 {
  const lx = def.from[0] + (def.to[0] - def.from[0]) * p;
  let ly = def.from[1] + (def.to[1] - def.from[1]) * p;
  const lz = def.from[2] + (def.to[2] - def.from[2]) * p;
  if (bodyLevel) ly += def.bodyDrop;
  return localToWorld(out, m.x, m.z, m.yaw, lx, ly, lz, heightScale);
}

/** Start a strike now (no checks). Costs stamina and resets the regen delay. */
export function startStrike(s: FighterCombatState, id: StrikeId, bodyLevel: boolean): void {
  const def = STRIKES[id];
  s.timeScale = strikeTimeScale(def, s);
  s.strike = id;
  s.def = def;
  s.level = strikeLevel(def, bodyLevel);
  s.phase = 'startup';
  s.elapsed = 0;
  s.prevElapsed = 0;
  s.hasHit = false;
  s.fallbackPending = false;
  const st = s.stamina - strikeStaminaCost(def, s.attributes.stamina);
  s.stamina = st < 0 ? 0 : st;
  s.regenDelay = STAMINA.regenDelay;
}

/** Abort the current strike (e.g. hit cleanly during startup). */
export function interruptStrike(s: FighterCombatState): void {
  s.strike = null;
  s.def = null;
  s.phase = 'startup';
  s.elapsed = 0;
  s.prevElapsed = 0;
  s.hasHit = false;
  s.fallbackPending = false;
}

/** Whether the buffered strike may start now. */
export function canStartQueued(s: FighterCombatState): boolean {
  if (s.hitstun > 0 || s.blockstun > 0) return false;
  const def = s.def;
  if (def === null) return true;
  if (def.cancelWindow <= 0 || s.phase !== 'recovery') return false;
  const total = (def.startup + def.active + def.recovery) * s.timeScale;
  return total - s.elapsed <= def.cancelWindow * s.timeScale + 1e-9;
}

/**
 * Advance one fixed step: save previous values, stun timers, current strike, consume the
 * strike command into the buffer and start the buffered strike when allowed.
 */
export function stepStrikeMachine(s: FighterCombatState, dt: number, cmd: CombatCommands): void {
  s.prevElapsed = s.elapsed;
  s.prevLastHitAge = s.lastHitAge;
  s.lastHitAge += dt;
  if (s.hitstun > 0) s.hitstun = Math.max(0, s.hitstun - dt);
  if (s.blockstun > 0) s.blockstun = Math.max(0, s.blockstun - dt);

  const def = s.def;
  if (def !== null) {
    s.elapsed += dt;
    const total = (def.startup + def.active + def.recovery) * s.timeScale;
    if (s.elapsed >= total - 1e-9) interruptStrike(s);
    else s.phase = phaseAt(def, s.timeScale, s.elapsed);
  }

  if (s.queued !== null) {
    s.queuedAge += dt;
    if (s.queuedAge > STRIKE_TUNING.bufferTime) s.queued = null;
  }
  if (cmd.strike !== null) {
    s.queued = cmd.strike;
    s.queuedBodyLevel = cmd.bodyLevel;
    s.queuedAge = 0;
    cmd.strike = null;
  }

  if (s.queued !== null && canStartQueued(s)) {
    startStrike(s, s.queued, s.queuedBodyLevel);
    s.queued = null;
    s.elapsed = dt;
    s.phase = phaseAt(s.def!, s.timeScale, s.elapsed);
  }
}
