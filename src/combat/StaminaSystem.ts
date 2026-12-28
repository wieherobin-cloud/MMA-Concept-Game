/**
 * Stamina (spec part 7). Range 0–100. Pure logic.
 *
 * Low stamina never removes control: it only scales explosive performance.
 */
export const STAMINA_TUNING = {
  max: 100,
  regenStanding: 8,
  regenMoving: 5,
  regenAttacking: 1,
  regenGrappling: 2,
  /** Explosive (fast) movement drains this per second instead of regenerating. */
  fastMovementDrain: 3,
  /** Actions costing at least this much pause regeneration. */
  expensiveCost: 7,
  regenPauseS: 0.5,
  dodgeCost: 5,
  blockCostPerHit: 3,
  /** Block cost when the defender is already below 25 (prevents exhaustion lock). */
  blockCostLow: 1.5,
  movingSpeedThreshold: 0.3,
};

export type StaminaActivity = 'standing' | 'moving' | 'fastMoving' | 'attacking' | 'grappling';

export interface StaminaEffects {
  /** Multiplies strike startup/recovery (>1 = slower). */
  strikeTimingMul: number;
  /** Multiplies movement acceleration. */
  accelMul: number;
  /** Multiplies fast-movement speed. */
  fastSpeedMul: number;
  /** Damage modifier from spec 5.3. */
  damageMul: number;
}

export class StaminaState {
  value = STAMINA_TUNING.max;
  /** Simulation time until which regeneration is paused. */
  pauseUntil = -Infinity;
  /** Multiplier on regeneration from body damage (phase 3). */
  regenMul = 1;
  /** Attribute-derived regeneration multiplier (stamina/recovery attributes). */
  attributeRegenMul = 1;
  readonly effects: StaminaEffects = { strikeTimingMul: 1, accelMul: 1, fastSpeedMul: 1, damageMul: 1 };

  constructor(staminaAttr = 75, recoveryAttr = 75) {
    // ±~8% around the spec rates; keeps archetypes comparable.
    this.attributeRegenMul = 0.85 + ((staminaAttr + recoveryAttr) / 200) * 0.2;
    this.updateEffects();
  }

  /** Spend stamina. Returns false if there was not enough (the action still happens, weaker). */
  spend(cost: number, now: number): boolean {
    const enough = this.value >= cost;
    this.value = Math.max(0, this.value - cost);
    if (cost >= STAMINA_TUNING.expensiveCost) this.pauseUntil = Math.max(this.pauseUntil, now + STAMINA_TUNING.regenPauseS);
    this.updateEffects();
    return enough;
  }

  step(dt: number, now: number, activity: StaminaActivity): void {
    const T = STAMINA_TUNING;
    if (activity === 'fastMoving') {
      this.value = Math.max(0, this.value - T.fastMovementDrain * dt);
    } else if (now >= this.pauseUntil) {
      let rate: number;
      switch (activity) {
        case 'attacking': rate = T.regenAttacking; break;
        case 'grappling': rate = T.regenGrappling; break;
        case 'moving': rate = T.regenMoving; break;
        default: rate = T.regenStanding;
      }
      this.value = Math.min(T.max, this.value + rate * this.regenMul * this.attributeRegenMul * dt);
    }
    this.updateEffects();
  }

  recover(amount: number): void {
    this.value = Math.min(STAMINA_TUNING.max, this.value + amount);
    this.updateEffects();
  }

  reset(): void {
    this.value = STAMINA_TUNING.max;
    this.pauseUntil = -Infinity;
    this.regenMul = 1;
    this.updateEffects();
  }

  private updateEffects(): void {
    const v = this.value;
    const e = this.effects;
    e.damageMul = v > 50 ? 1 : v >= 25 ? 0.85 : 0.7;
    if (v >= 50) {
      e.strikeTimingMul = 1;
      e.accelMul = 1;
      e.fastSpeedMul = 1;
    } else if (v >= 25) {
      e.strikeTimingMul = 1.04;
      e.accelMul = 0.95;
      e.fastSpeedMul = 0.95;
    } else if (v >= 10) {
      e.strikeTimingMul = 1.12;
      e.accelMul = 0.8;
      e.fastSpeedMul = 0.88;
    } else {
      e.strikeTimingMul = 1.25;
      e.accelMul = 0.65;
      e.fastSpeedMul = 0.75;
    }
  }
}
