import * as THREE from 'three';
import { AnimationController, STANCE_STYLES } from '../animation/AnimationController';
import { type FighterDefinition, MAX_HEALTH, movementSpeedModifier } from './FighterAttributes';
import { buildFighterModel, type FighterModel } from './FighterModel';
import { FighterMovement, type MoveIntent, type MoveModifiers, DEFAULT_MOVE_MODIFIERS, wrapAngle } from './FighterMovement';

export type Corner = 'red' | 'blue';

/**
 * A fighter: simulation state (fixed step) + visual model (render step).
 * Systems added in later phases (stamina, damage, strikes, grappling) attach here.
 */
export class Fighter {
  readonly movement = new FighterMovement();
  readonly model: FighterModel;
  readonly anim: AnimationController;
  readonly health = { head: MAX_HEALTH, body: MAX_HEALTH, legL: MAX_HEALTH, legR: MAX_HEALTH };
  stamina = 100;

  /** Per-step movement intent written by the controller (player input or AI). */
  readonly intent: MoveIntent = { x: 0, z: 0, fast: false };
  readonly modifiers: MoveModifiers = { ...DEFAULT_MOVE_MODIFIERS };

  constructor(
    readonly def: FighterDefinition,
    readonly corner: Corner,
    material: THREE.Material,
  ) {
    this.model = buildFighterModel(def.appearance, material);
    this.anim = new AnimationController(this.model.bones, this.model.restPositions, STANCE_STYLES[def.id]);
    this.movement.attributeSpeedMul = movementSpeedModifier(def.attributes.movement);
  }

  get object(): THREE.Object3D {
    return this.model.root;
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
    this.anim.update(frameDt, { forward: m.localForwardSpeed, right: m.localRightSpeed });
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
