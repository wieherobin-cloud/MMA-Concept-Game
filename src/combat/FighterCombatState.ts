/**
 * Per-fighter combat state, owned and advanced by CombatSystem (StrikeSystem, StaminaSystem,
 * DefenseSystem). Holds the current strike, the buffered next strike, stun timers, guard
 * weight, stamina and last-hit info for the animation. Previous-step copies of the
 * time-like values are kept so getAnimState() can interpolate between steps.
 */
import type { FighterAttributes } from '../fighter/FighterAttributes';
import type { CombatAnimState, StrikeId, StrikeLevel, StrikePhase, Zone } from './CombatTypes';
import type { StrikeDef } from './StrikeData';
import { STAMINA } from './StaminaSystem';

/** How long (s) a received hit stays visible to the animation (hitZone non-null). */
export const HIT_MEMORY = 1.0;

export class FighterCombatState {
  stamina: number = STAMINA.max;
  readonly maxStamina: number = STAMINA.max;

  // --- Current strike -------------------------------------------------------
  strike: StrikeId | null = null;
  def: StrikeDef | null = null;
  phase: StrikePhase = 'startup';
  level: StrikeLevel = 'head';
  /** Seconds since the current strike started (end of this step). */
  elapsed = 0;
  /** `elapsed` at the end of the previous step (0 if the strike started this step). */
  prevElapsed = 0;
  /** Phase duration multiplier fixed at strike start (attribute speed × fatigue). */
  timeScale = 1;
  /** The current strike already connected (hit or blocked); each strike hits at most once. */
  hasHit = false;
  /**
   * A head strike touched the torso but not (yet) the head. Resolved as a reduced 'body'
   * hit at the end of the active phase unless the head is hit first.
   */
  fallbackPending = false;
  fallbackX = 0;
  fallbackY = 0;
  fallbackZ = 0;

  // --- Buffered next strike -------------------------------------------------
  queued: StrikeId | null = null;
  queuedBodyLevel = false;
  queuedAge = 0;

  // --- Stun / defence / stamina timers --------------------------------------
  hitstun = 0;
  blockstun = 0;
  /** Seconds until stamina regen may start. */
  regenDelay = 0;
  guard = 0;
  prevGuard = 0;

  // --- Last hit received (animation) ----------------------------------------
  lastHitZone: Zone | null = null;
  lastHitAge = 0;
  prevLastHitAge = 0;
  lastHitStrength = 0;
  lastHitSide = 0;
  lastHitBlocked = false;

  constructor(readonly attributes: FighterAttributes) {}

  reset(): void {
    this.stamina = this.maxStamina;
    this.strike = null;
    this.def = null;
    this.phase = 'startup';
    this.level = 'head';
    this.elapsed = this.prevElapsed = 0;
    this.timeScale = 1;
    this.hasHit = false;
    this.fallbackPending = false;
    this.queued = null;
    this.queuedBodyLevel = false;
    this.queuedAge = 0;
    this.hitstun = this.blockstun = 0;
    this.regenDelay = 0;
    this.guard = this.prevGuard = 0;
    this.lastHitZone = null;
    this.lastHitAge = this.prevLastHitAge = 0;
    this.lastHitStrength = 0;
    this.lastHitSide = 0;
    this.lastHitBlocked = false;
  }

  /** Guard weight 0..1. */
  get blockWeight(): number {
    return this.guard;
  }

  /** Performing a strike or in hit/blockstun. */
  get busy(): boolean {
    return this.strike !== null || this.hitstun > 0 || this.blockstun > 0;
  }

  get inHitstun(): boolean {
    return this.hitstun > 0;
  }

  /** Fill the animation view, interpolating between the last two steps with `alpha`. No allocation. */
  getAnimState(out: CombatAnimState, alpha: number): void {
    out.strike = this.strike;
    out.level = this.level;
    out.strikeTime = this.strike !== null ? this.prevElapsed + (this.elapsed - this.prevElapsed) * alpha : 0;
    out.strikeTimeScale = this.timeScale;
    out.block = this.prevGuard + (this.guard - this.prevGuard) * alpha;
    const age = this.prevLastHitAge + (this.lastHitAge - this.prevLastHitAge) * alpha;
    if (this.lastHitZone !== null && age < HIT_MEMORY) {
      out.hitZone = this.lastHitZone;
      out.hitAge = age;
      out.hitStrength = this.lastHitStrength;
      out.hitSide = this.lastHitSide;
      out.hitBlocked = this.lastHitBlocked;
    } else {
      out.hitZone = null;
      out.hitAge = age;
      out.hitStrength = 0;
      out.hitSide = 0;
      out.hitBlocked = false;
    }
  }
}
