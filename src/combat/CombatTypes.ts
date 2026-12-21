/**
 * Shared Phase 2 combat contract. Simulation (StrikeSystem, HitDetection, StaminaSystem,
 * DefenseSystem, CombatSystem), animation (AnimationController) and UI (UIManager) all
 * agree on these types; keep them stable.
 *
 * Coordinates: metres. Fighter-local frame = +Z forward (towards the opponent),
 * +X = the fighter's LEFT, +Y = up (same as FighterModel). Fighters fight orthodox:
 * the LEFT side (hand/leg) leads.
 */
import type { FighterAttributes } from '../fighter/FighterAttributes';
import type { FighterMovement, MoveModifiers } from '../fighter/FighterMovement';

export type StrikeId =
  | 'jab'
  | 'cross'
  | 'leadHook'
  | 'rearHook'
  | 'uppercut'
  | 'legKick'
  | 'bodyKick'
  | 'headKick';

export const STRIKE_IDS: readonly StrikeId[] = [
  'jab', 'cross', 'leadHook', 'rearHook', 'uppercut', 'legKick', 'bodyKick', 'headKick',
];

/** Damage zone. Legs are split by which leg was hit when applied to health. */
export type Zone = 'head' | 'body' | 'legs';
export type StrikeLevel = 'head' | 'body';
export type Limb = 'handL' | 'handR' | 'footL' | 'footR';

/** Health per zone, 0..MAX_HEALTH. legL = lead (left) leg, legR = rear (right) leg. */
export interface HealthZones {
  head: number;
  body: number;
  legL: number;
  legR: number;
}

/**
 * Per-step commands from a controller (player input now, AI in Phase 4).
 * The controller writes them before CombatSystem.preStep(); the combat system consumes
 * `strike` (sets it back to null) and buffers it if the fighter is busy.
 */
export interface CombatCommands {
  /** Strike requested since the last step (key press edge), or null. */
  strike: StrikeId | null;
  /** Held: punches that allow it go to the body instead of the head. */
  bodyLevel: boolean;
  /** Held: guard up. */
  block: boolean;
}

/** Strike phase in the state machine. */
export type StrikePhase = 'startup' | 'active' | 'recovery';

/**
 * What the animation layer needs each RENDER frame. Filled by
 * FighterCombatState.getAnimState(out, alpha) without allocation; values are
 * interpolated between the last two simulation steps with `alpha`.
 */
export interface CombatAnimState {
  /** Strike being performed, or null. */
  strike: StrikeId | null;
  level: StrikeLevel;
  /** Seconds since the strike started (interpolated). Phase boundaries come from STRIKES[strike]. */
  strikeTime: number;
  /** Effective duration multiplier applied to the strike's timings (fatigue makes strikes slower, >1). */
  strikeTimeScale: number;
  /** Guard weight 0..1 (ramps up/down in the simulation). */
  block: number;
  /** Last hit received: zone or null if none recent. */
  hitZone: Zone | null;
  /** Seconds since that hit (interpolated). */
  hitAge: number;
  /** 0..1 strength of that hit (damage relative to a heavy strike). */
  hitStrength: number;
  /** Which side the hit came from in the DEFENDER's local frame: +1 from their left, -1 from their right, 0 straight. */
  hitSide: number;
  /** True if that hit was blocked. */
  hitBlocked: boolean;
}

export function createCombatAnimState(): CombatAnimState {
  return {
    strike: null, level: 'head', strikeTime: 0, strikeTimeScale: 1, block: 0,
    hitZone: null, hitAge: 0, hitStrength: 0, hitSide: 0, hitBlocked: false,
  };
}

/** Minimal read-only view for the HUD. */
export interface HudFighterView {
  health: Readonly<HealthZones>;
  stamina: number;
  maxStamina: number;
  /** Guard weight 0..1. */
  block: number;
}

/** Combat event emitted by CombatSystem in the step it happened. */
export interface CombatEvent {
  type: 'hit' | 'blocked';
  /** Index of the attacker in the pair passed to CombatSystem (0 = a, 1 = b). */
  attacker: 0 | 1;
  strike: StrikeId;
  zone: Zone;
  /** Health damage dealt (after all modifiers). */
  damage: number;
  /** Stamina removed from the defender. */
  staminaDamage: number;
  /** Hit the opponent while they were in a strike's startup. */
  counter: boolean;
  /** World-space impact point. */
  x: number;
  y: number;
  z: number;
}

/**
 * What the combat system needs from a fighter. Fighter implements this; tests can use
 * plain objects. `combat` is the per-fighter state owned by the combat system.
 */
export interface Combatant<S = unknown> {
  readonly movement: FighterMovement;
  readonly attributes: FighterAttributes;
  readonly health: HealthZones;
  /** Movement modifiers; the combat system overwrites them in preStep(). */
  readonly modifiers: MoveModifiers;
  readonly commands: CombatCommands;
  /** Fighter height multiplier (FighterAppearance.height); scales hurt volumes and strike heights. */
  readonly heightScale: number;
  readonly combat: S;
}
