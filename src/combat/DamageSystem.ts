/**
 * Strike damage (spec 5.3) and per-region health pools (spec 5.1). Pure logic.
 *
 * Final = Base × Attribute × Range × Defense × Stamina × Contact, with every factor
 * clamped and the result clamped to [0, base × MAX_DAMAGE_MUL].
 */
import { MAX_HEALTH, attributeModifier } from '../fighter/FighterAttributes';
import type { StrikeDef, TargetRegion } from './StrikeSystem';

export const DAMAGE_TUNING = {
  /** Tip-to-surface overlap shallower than this counts as "slightly too far" (overextended). */
  overextendDepth: 0.06,
  tooClose: 0.75,
  tooFar: 0.65,
  /** Counter: target was in startup/active of their own strike. */
  counterMul: 1.25,
  /** Whiff punish: target was in recovery. */
  punishMul: 1.1,
  /** Strike started inside the post-dodge counter window. */
  dodgeCounterMul: 1.15,
  contactMin: 0.6,
  contactMax: 1.35,
  maxDamageMul: 1.6,
};

export type HealthRegion = 'head' | 'body' | 'legL' | 'legR';

export class Health {
  head = MAX_HEALTH;
  body = MAX_HEALTH;
  legL = MAX_HEALTH;
  legR = MAX_HEALTH;

  apply(region: HealthRegion, amount: number): void {
    this[region] = Math.max(0, this[region] - amount);
  }

  /** Accumulated damage on a region (0..100). */
  damage(region: HealthRegion): number {
    return MAX_HEALTH - this[region];
  }

  reset(): void {
    this.head = this.body = this.legL = this.legR = MAX_HEALTH;
  }
}

/** Range modifier from centre distance at contact and contact depth (0 = out of range). */
export function rangeModifier(def: StrikeDef, centreDistance: number, contactDepth: number): number {
  if (contactDepth <= 0) return 0;
  if (centreDistance < def.optMin) return DAMAGE_TUNING.tooClose;
  if (contactDepth < DAMAGE_TUNING.overextendDepth) return DAMAGE_TUNING.tooFar;
  return 1;
}

/** Defense attribute → small multiplier (higher defense, slightly less damage). 75 → 0.925. */
export function defenseAttributeModifier(defAttr: number): number {
  return 1.15 - (defAttr / 100) * 0.3;
}

export interface DamageInput {
  def: StrikeDef;
  region: TargetRegion;
  powerAttr: number;
  defenseAttr: number;
  rangeMul: number;
  blockReduction: number;
  staminaMul: number;
  contactMul: number;
}

export interface DamageResult {
  damage: number;
  attributeMul: number;
  rangeMul: number;
  defenseMul: number;
  staminaMul: number;
  contactMul: number;
}

const clamp = (v: number, lo: number, hi: number) => (v < lo ? lo : v > hi ? hi : v);

export function computeStrikeDamage(i: DamageInput, out: DamageResult): DamageResult {
  const attributeMul = clamp(attributeModifier(i.powerAttr), 0.75, 1.25);
  const rangeMul = clamp(i.rangeMul, 0, 1);
  const defenseMul = clamp((1 - clamp(i.blockReduction, 0, 0.9)) * defenseAttributeModifier(i.defenseAttr), 0.05, 1.15);
  const staminaMul = clamp(i.staminaMul, 0.5, 1);
  const contactMul = clamp(i.contactMul, DAMAGE_TUNING.contactMin, DAMAGE_TUNING.contactMax);
  const raw = i.def.damage * attributeMul * rangeMul * defenseMul * staminaMul * contactMul;
  out.damage = clamp(raw, 0, i.def.damage * DAMAGE_TUNING.maxDamageMul);
  out.attributeMul = attributeMul;
  out.rangeMul = rangeMul;
  out.defenseMul = defenseMul;
  out.staminaMul = staminaMul;
  out.contactMul = contactMul;
  return out;
}
