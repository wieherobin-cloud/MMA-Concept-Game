import * as THREE from 'three';
import { AnimationController, type CombatPoseInput, type LocomotionInput, makeCombatPoseInput, STANCE_STYLES } from '../animation/AnimationController';
import { Combatant } from '../combat/Combatant';
import { FIXED_STEP } from '../core/GameLoop';
import { type FighterDefinition, movementSpeedModifier } from './FighterAttributes';
import { buildFighterModel, type FighterModel } from './FighterModel';
import { type FighterMovement, type MoveIntent, type MoveModifiers, wrapAngle } from './FighterMovement';

export type Corner = 'red' | 'blue';

/**
 * A fighter: combat/simulation state (fixed step, in `combat`) + visual model (render step).
 */
export class Fighter {
  readonly combat: Combatant;
  readonly model: FighterModel;
  readonly anim: AnimationController;
  private readonly loco: LocomotionInput = { forward: 0, right: 0 };
  private readonly pose: CombatPoseInput = makeCombatPoseInput();

  constructor(
    readonly def: FighterDefinition,
    readonly corner: Corner,
    material: THREE.Material,
  ) {
    this.combat = new Combatant(def.name, def.attributes);
    this.model = buildFighterModel(def.appearance, material);
    this.anim = new AnimationController(this.model.bones, this.model.restPositions, STANCE_STYLES[def.id]);
    this.movement.attributeSpeedMul = movementSpeedModifier(def.attributes.movement);
  }

  get movement(): FighterMovement {
    return this.combat.movement;
  }

  get intent(): MoveIntent {
    return this.combat.intent;
  }

  get modifiers(): MoveModifiers {
    return this.combat.modifiers;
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
    this.loco.forward = m.localForwardSpeed;
    this.loco.right = m.localRightSpeed;
    this.fillPose(alpha);
    this.anim.update(frameDt, this.loco, this.pose);
  }

  /** Sample combat state for animation, advanced by the interpolation fraction. */
  private fillPose(alpha: number): void {
    const c = this.combat;
    const p = this.pose;
    const ahead = alpha * FIXED_STEP;
    const s = c.strike;
    if (s.def) {
      p.strike = s.def.id;
      p.strikeElapsed = s.elapsed + ahead;
      p.startup = s.timing.startup;
      p.active = s.timing.active;
      p.recovery = s.recoveryTotal;
    } else {
      p.strike = null;
    }
    const d = c.defense;
    p.guardShape = d.guardShape;
    p.guardLevel = d.guardLevel;
    p.dodgeDir = d.dodgeDir;
    p.dodgeAmount = d.dodging ? d.dodgeAmount(d.dodgeT + ahead) : 0;
    const r = c.reaction;
    if (r.active) {
      p.reaction = r.kind === 'block' ? 'block' : r.region;
      p.reactionT = r.t + ahead;
      p.reactionDuration = r.duration;
      p.reactionStrength = r.strength;
    } else {
      p.reaction = 'none';
    }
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
