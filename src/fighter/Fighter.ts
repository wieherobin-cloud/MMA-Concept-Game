import * as THREE from 'three';
import { AnimationController, STANCE_STYLES } from '../animation/AnimationController';
import {
  type CombatAnimState,
  type CombatCommands,
  type Combatant,
  type HudFighterView,
  createCombatAnimState,
} from '../combat/CombatTypes';
import { FighterCombatState } from '../combat/FighterCombatState';
import { type FighterAttributes, type FighterDefinition, MAX_HEALTH, movementSpeedModifier } from './FighterAttributes';
import { buildFighterModel, type FighterModel } from './FighterModel';
import { FighterMovement, type MoveIntent, type MoveModifiers, DEFAULT_MOVE_MODIFIERS, wrapAngle } from './FighterMovement';

export type Corner = 'red' | 'blue';

/**
 * A fighter: simulation state (fixed step) + visual model (render step).
 * Phase 2 adds combat state (strikes, guard, stamina) driven by CombatSystem.
 */
export class Fighter implements Combatant<FighterCombatState>, HudFighterView {
  readonly movement = new FighterMovement();
  readonly model: FighterModel;
  readonly anim: AnimationController;
  readonly health = { head: MAX_HEALTH, body: MAX_HEALTH, legL: MAX_HEALTH, legR: MAX_HEALTH };
  readonly combat: FighterCombatState;

  /** Per-step movement intent written by the controller (player input or AI). */
  readonly intent: MoveIntent = { x: 0, z: 0, fast: false };
  /** Per-step combat commands written by the controller. */
  readonly commands: CombatCommands = { strike: null, bodyLevel: false, block: false };
  readonly modifiers: MoveModifiers = { ...DEFAULT_MOVE_MODIFIERS };
  readonly heightScale: number;

  private readonly animState: CombatAnimState = createCombatAnimState();

  constructor(
    readonly def: FighterDefinition,
    readonly corner: Corner,
    material: THREE.Material,
  ) {
    this.model = buildFighterModel(def.appearance, material);
    this.anim = new AnimationController(this.model.bones, this.model.restPositions, STANCE_STYLES[def.id]);
    this.movement.attributeSpeedMul = movementSpeedModifier(def.attributes.movement);
    this.heightScale = def.appearance.height;
    this.combat = new FighterCombatState(def.attributes);
  }

  get attributes(): FighterAttributes {
    return this.def.attributes;
  }

  get object(): THREE.Object3D {
    return this.model.root;
  }

  // HudFighterView
  get stamina(): number {
    return this.combat.stamina;
  }
  get maxStamina(): number {
    return this.combat.maxStamina;
  }
  get block(): number {
    return this.combat.blockWeight;
  }

  /** Full health and stamina, no strike in progress. */
  resetCombat(): void {
    this.health.head = this.health.body = this.health.legL = this.health.legR = MAX_HEALTH;
    this.commands.strike = null;
    this.combat.reset();
    Object.assign(this.modifiers, DEFAULT_MOVE_MODIFIERS);
  }

  fixedUpdate(dt: number, opponent: Fighter): void {
    this.movement.step(dt, this.intent, opponent.movement.x, opponent.movement.z, this.modifiers);
  }

  /** Interpolate between the last two simulation states and advance animation. */
  render(alpha: number, frameDt: number): void {
    const m = this.movement;
    const x = m.prevX + (m.x - m.prevX) * alpha;
    const z = m.prevZ + (m.z - m.prevZ) * alpha;
    const yaw = m.prevYaw + wrapAngle(m.yaw - m.prevYaw) * alpha;
    this.model.root.position.set(x, 0, z);
    this.model.root.rotation.y = yaw;
    this.combat.getAnimState(this.animState, alpha);
    this.anim.update(frameDt, { forward: m.localForwardSpeed, right: m.localRightSpeed }, this.animState);
  }

  /** Interpolated world position for camera use (no allocation). */
  getRenderPosition(out: THREE.Vector3): THREE.Vector3 {
    return out.copy(this.model.root.position);
  }

  dispose(): void {
    this.model.root.removeFromParent();
    this.model.dispose();
  }
}
