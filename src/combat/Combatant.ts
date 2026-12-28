/**
 * Combat-side state of one fighter. Pure (no Three.js), so the whole combat loop
 * can be unit-tested headlessly. `Fighter` owns one and connects it to its model.
 */
import type { FighterAttributes } from '../fighter/FighterAttributes';
import { DEFAULT_MOVE_MODIFIERS, FighterMovement, type MoveIntent, type MoveModifiers } from '../fighter/FighterMovement';
import { Health, type HealthRegion } from './DamageSystem';
import { DefenseState, type DodgeDir, type GuardType } from './DefenseSystem';
import { StaminaState } from './StaminaSystem';
import { StrikeState, type StrikeId } from './StrikeSystem';

/** What a controller (player input, dummy, later AI) asks for this step. */
export interface CombatCommands {
  /** Strike pressed this step (edge), or null. */
  strike: StrikeId | null;
  /** Body-target modifier held. */
  body: boolean;
  /** Guard held. */
  guard: GuardType;
  /** Guard pressed this step (edge): feints a strike in early startup. */
  guardPressed: boolean;
  /** Dodge pressed this step (edge) and its direction. */
  dodge: boolean;
  dodgeDir: DodgeDir;
}

export function makeCommands(): CombatCommands {
  return { strike: null, body: false, guard: 'none', guardPressed: false, dodge: false, dodgeDir: 'back' };
}

export function clearEdgeCommands(c: CombatCommands): void {
  c.strike = null;
  c.guardPressed = false;
  c.dodge = false;
}

export type ReactionKind = 'none' | 'hit' | 'block';

export class ReactionState {
  kind: ReactionKind = 'none';
  t = 0;
  duration = 0;
  region: HealthRegion = 'head';
  /** 0..1 strength for animation. */
  strength = 0;

  get active(): boolean {
    return this.kind !== 'none';
  }

  start(kind: ReactionKind, duration: number, region: HealthRegion, strength: number): void {
    // Never stack: extend to the longer of the remaining and new duration (no stun-lock growth).
    if (this.kind !== 'none' && this.duration - this.t > duration) return;
    this.kind = kind;
    this.t = 0;
    this.duration = duration;
    this.region = region;
    this.strength = strength;
  }

  step(dt: number): void {
    if (this.kind === 'none') return;
    this.t += dt;
    if (this.t >= this.duration) {
      this.kind = 'none';
      this.t = 0;
    }
  }

  reset(): void {
    this.kind = 'none';
    this.t = 0;
  }
}

export interface CombatStats {
  thrown: number;
  landed: number;
  blocked: number;
  missed: number;
  evaded: number;
  counters: number;
  damageDealt: number;
  /** Clean (unblocked) landed strikes with damage ≥ 6. */
  significant: number;
}

export function makeStats(): CombatStats {
  return { thrown: 0, landed: 0, blocked: 0, missed: 0, evaded: 0, counters: 0, damageDealt: 0, significant: 0 };
}

export class Combatant {
  readonly strike = new StrikeState();
  readonly defense = new DefenseState();
  readonly stamina: StaminaState;
  readonly health = new Health();
  readonly reaction = new ReactionState();
  readonly commands = makeCommands();
  readonly stats = makeStats();
  readonly intent: MoveIntent = { x: 0, z: 0, fast: false };
  readonly modifiers: MoveModifiers = { ...DEFAULT_MOVE_MODIFIERS };
  /** Damage multiplier for spam, fixed when the current strike started. */
  repeatMul = 1;

  constructor(
    readonly name: string,
    readonly attributes: FighterAttributes,
    readonly movement: FighterMovement = new FighterMovement(),
  ) {
    this.stamina = new StaminaState(attributes.stamina, attributes.recovery);
  }

  reset(): void {
    this.strike.reset();
    this.defense.reset();
    this.stamina.reset();
    this.health.reset();
    this.reaction.reset();
    clearEdgeCommands(this.commands);
    this.commands.guard = 'none';
    Object.assign(this.stats, makeStats());
  }
}
