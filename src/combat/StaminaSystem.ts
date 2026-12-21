/**
 * Stamina: strike costs, regeneration, fast-movement drain and fatigue penalties.
 *
 * Pure functions and constants, no allocations. Fatigue starts below
 * `fatigueThreshold` stamina and grows linearly to its maximum at 0 stamina:
 *   - strikes get up to 25 % slower      (fatigueTimeFactor   1.0 → 1.25)
 *   - strikes do up to 25 % less damage  (fatigueDamageFactor 1.0 → 0.75)
 *   - movement gets up to 20 % slower    (fatigueMoveFactor   1.0 → 0.80)
 */
import { attributeModifier } from '../fighter/FighterAttributes';
import type { StrikeDef } from './StrikeData';

export const STAMINA = {
  max: 100,
  /** Below this, fatigue penalties start. */
  fatigueThreshold: 25,
  /** Max strike slow-down at 0 stamina (+25 % phase durations). */
  fatigueMaxSlow: 0.25,
  /** Max damage loss at 0 stamina (−25 %). */
  fatigueMaxDamageLoss: 0.25,
  /** Max movement speed loss at 0 stamina (−20 %). */
  fatigueMaxMoveLoss: 0.2,
  /** Regen per second before the recovery attribute modifier. */
  regenPerSecond: 8,
  /** Seconds without regen after throwing a strike or blocking a hit. */
  regenDelay: 0.6,
  /** Regen multiplier at full guard weight (lerped by guard weight). */
  guardRegenMul: 0.4,
  /** Drain per second while moving fast; no regen while draining. */
  fastMoveDrain: 3,
  /** Horizontal speed (m/s) above which the fighter counts as moving fast (normal top speed is 2.0). */
  fastMoveSpeed: 2.1,
  /** Defender stamina loss on a clean body hit, × health damage. */
  bodyHitDrain: 0.8,
} as const;

/** Stamina cost of starting a strike: staminaCost × (1.15 − staminaAttr/100 × 0.3). */
export function strikeStaminaCost(def: StrikeDef, staminaAttr: number): number {
  return def.staminaCost * (1.15 - (staminaAttr / 100) * 0.3);
}

/** 0 at/above the fatigue threshold, 1 at 0 stamina. */
export function fatigueLevel(stamina: number): number {
  const f = (STAMINA.fatigueThreshold - stamina) / STAMINA.fatigueThreshold;
  return f <= 0 ? 0 : f >= 1 ? 1 : f;
}

/** Strike duration multiplier from fatigue (≥ 1). */
export function fatigueTimeFactor(stamina: number): number {
  return 1 + STAMINA.fatigueMaxSlow * fatigueLevel(stamina);
}

/** Strike damage multiplier from the attacker's fatigue (≤ 1). */
export function fatigueDamageFactor(stamina: number): number {
  return 1 - STAMINA.fatigueMaxDamageLoss * fatigueLevel(stamina);
}

/** Movement speed multiplier from fatigue (≤ 1). */
export function fatigueMoveFactor(stamina: number): number {
  return 1 - STAMINA.fatigueMaxMoveLoss * fatigueLevel(stamina);
}

/** Regen per second given the recovery attribute, guard weight (0..1) and whether a strike is in progress. */
export function staminaRegenRate(recoveryAttr: number, guardWeight: number, striking: boolean): number {
  if (striking) return 0;
  const guardMul = 1 - (1 - STAMINA.guardRegenMul) * guardWeight;
  return STAMINA.regenPerSecond * attributeModifier(recoveryAttr) * guardMul;
}

/** Minimal state the stamina step needs (FighterCombatState satisfies it). */
export interface StaminaState {
  stamina: number;
  readonly maxStamina: number;
  /** Seconds until regen may start. */
  regenDelay: number;
}

/** Advance stamina by one step: delay countdown, regen or fast-movement drain, clamp to [0, max]. */
export function stepStamina(
  s: StaminaState,
  dt: number,
  recoveryAttr: number,
  guardWeight: number,
  striking: boolean,
  movingFast: boolean,
): void {
  let st = s.stamina;
  if (movingFast) {
    st -= STAMINA.fastMoveDrain * dt;
  } else if (s.regenDelay <= 0) {
    st += staminaRegenRate(recoveryAttr, guardWeight, striking) * dt;
  }
  if (s.regenDelay > 0) s.regenDelay = Math.max(0, s.regenDelay - dt);
  s.stamina = st < 0 ? 0 : st > s.maxStamina ? s.maxStamina : st;
}
