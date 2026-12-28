/**
 * Combat orchestration for two combatants, run inside the fixed 1/60 s step.
 *
 *   preStep  : read commands → defense, feints, dodges, strike starts; movement modifiers.
 *   (fighter movement step)
 *   displace : lunge and dodge displacement (after the movement step, so the render
 *              interpolation between steps includes it).
 *   (fighter separation and cage bounds)
 *   postStep : hit detection during active windows, damage, reactions, timers, stamina.
 *
 * No Three.js, no allocation per step (events reuse one object).
 */
import { wrapAngle } from '../fighter/FighterMovement';
import type { Combatant } from './Combatant';
import { clearEdgeCommands } from './Combatant';
import { computeStrikeDamage, DAMAGE_TUNING, type DamageResult, type HealthRegion, rangeModifier } from './DamageSystem';
import { DEFENSE_TUNING } from './DefenseSystem';
import { capsuleContact, type HitPart, makeCapsule, makeHitboxes, testStrike, writeHitboxes, writeStrikeCapsule } from './HitDetection';
import { STAMINA_TUNING } from './StaminaSystem';
import { resolveTarget, resolveTiming, STRIKES, type StrikeDef, type StrikeTiming, type TargetRegion } from './StrikeSystem';

export const COMBAT_TUNING = {
  strikeMoveSpeedMul: 0.5,
  recoveryMoveSpeedMul: 0.35,
  dodgeMoveSpeedMul: 0.6,
  hitMoveSpeedMul: 0.5,
  blockstunS: 0.1,
  hitstunMinS: 0.1,
  hitstunMaxS: 0.35,
  hitstunPerDamage: 0.02,
  /** Clean hits of at least this much interrupt a strike in startup. */
  interruptDamage: 3,
  significantDamage: 6,
  /** A guard counts as a "block" result above this reduction. */
  blockedThreshold: 0.3,
  bodyGuardCrouch: 0.04,
};

export type CombatEventType = 'strikeStart' | 'hit' | 'miss' | 'evaded' | 'feint' | 'interrupted';

export interface CombatEvent {
  type: CombatEventType;
  attacker: Combatant;
  defender: Combatant;
  strike: StrikeDef | null;
  region: HealthRegion | null;
  damage: number;
  blocked: boolean;
  counter: boolean;
  /** Contact point (world). */
  x: number;
  y: number;
  z: number;
  breakdown: DamageResult;
}

export type CombatListener = (e: Readonly<CombatEvent>) => void;

const PART_TO_REGION: Record<HitPart, HealthRegion> = { head: 'head', torso: 'body', legL: 'legL', legR: 'legR' };
const REGION_TARGET: Record<HealthRegion, TargetRegion> = { head: 'head', body: 'body', legL: 'leg', legR: 'leg' };

export class CombatSystem {
  private readonly listeners: CombatListener[] = [];
  private readonly boxes = makeHitboxes();
  private readonly limb = makeCapsule();
  private readonly timing: StrikeTiming = { startup: 0, active: 0, recovery: 0 };
  private readonly pose = { x: 0, z: 0, yaw: 0, crouch: 0, headX: 0, headZ: 0 };
  private readonly breakdown: DamageResult = { damage: 0, attributeMul: 1, rangeMul: 1, defenseMul: 1, staminaMul: 1, contactMul: 1 };
  private readonly damageInput = {
    def: STRIKES.jab, region: 'head' as TargetRegion, powerAttr: 75, defenseAttr: 75,
    rangeMul: 1, blockReduction: 0, staminaMul: 1, contactMul: 1,
  };
  private readonly event: CombatEvent = {
    type: 'hit', attacker: null!, defender: null!, strike: null, region: null, damage: 0, blocked: false,
    counter: false, x: 0, y: 0, z: 0, breakdown: this.breakdown,
  };

  on(listener: CombatListener): () => void {
    this.listeners.push(listener);
    return () => {
      const i = this.listeners.indexOf(listener);
      if (i >= 0) this.listeners.splice(i, 1);
    };
  }

  // ---------------------------------------------------------------------------
  preStep(now: number, a: Combatant, b: Combatant): void {
    this.processCommands(now, a, b);
    this.processCommands(now, b, a);
    this.computeModifiers(a);
    this.computeModifiers(b);
  }

  displace(dt: number, a: Combatant, b: Combatant): void {
    this.applyDisplacement(dt, a);
    this.applyDisplacement(dt, b);
  }

  postStep(dt: number, now: number, a: Combatant, b: Combatant): void {
    // Hit tests use the state at the start of this step's timers (both fighters symmetric).
    this.testHits(now, a, b);
    this.testHits(now, b, a);
    this.advance(dt, now, a, b);
    this.advance(dt, now, b, a);
    clearEdgeCommands(a.commands);
    clearEdgeCommands(b.commands);
  }

  // ---------------------------------------------------------------------------
  private processCommands(now: number, self: Combatant, opp: Combatant): void {
    const c = self.commands;
    const s = self.strike;
    const d = self.defense;

    // Feint: pressing guard early in startup cancels the strike (half stamina refunded).
    if (c.guardPressed && s.busy && s.canCancel()) {
      self.stamina.recover(s.def!.stamina * 0.5);
      this.emit('feint', self, opp, s.def, null, 0, false, false);
      s.cancel(now);
    }

    // Dodge (may cancel an early strike).
    if (c.dodge && !(self.reaction.kind === 'hit')) {
      if (s.busy && s.canCancel()) s.cancel(now);
      if (!s.busy && d.canDodge(now)) {
        self.stamina.spend(STAMINA_TUNING.dodgeCost, now);
        d.startDodge(c.dodgeDir);
      }
    }

    // Strike request → buffer (150 ms).
    if (c.strike) s.request(c.strike, c.body, now);
    if (s.bufferedId && !s.hasValidBuffer(now)) s.clearBuffer();

    if (s.bufferedId && s.canStartNew() && !d.dodging && !self.reaction.active) {
      const def = STRIKES[s.bufferedId];
      const counterBoost = now < d.counterUntil;
      resolveTiming(def, def.cls === 'punch' ? self.attributes.punchSpeed : self.attributes.kickSpeed,
        self.stamina.effects.strikeTimingMul, counterBoost, this.timing);
      s.start(def, resolveTarget(def, s.bufferedBody), this.timing, now, counterBoost);
      self.repeatMul = s.repetitionMultiplier();
      if (counterBoost) d.counterUntil = -Infinity;
      self.stamina.spend(def.stamina, now);
      self.stats.thrown++;
      this.emit('strikeStart', self, opp, def, null, 0, false, counterBoost);
    }

    d.guard = c.guard;
  }

  private computeModifiers(self: Combatant): void {
    const m = self.modifiers;
    const s = self.strike;
    let speed = 1;
    const phase = s.phase;
    if (phase === 'startup' || phase === 'active') speed *= COMBAT_TUNING.strikeMoveSpeedMul;
    else if (phase === 'recovery') speed *= COMBAT_TUNING.recoveryMoveSpeedMul;
    if (self.defense.guardLevel > 0) speed *= 1 - (1 - DEFENSE_TUNING.guardMoveSpeedMul) * self.defense.guardLevel;
    if (self.defense.dodging) speed *= COMBAT_TUNING.dodgeMoveSpeedMul;
    if (self.reaction.kind === 'hit') speed *= COMBAT_TUNING.hitMoveSpeedMul;
    if (self.intent.fast) speed *= self.stamina.effects.fastSpeedMul;
    m.speedMul = speed;
    m.accelMul = self.stamina.effects.accelMul;
    // Committed attacks do not track the opponent (no homing strikes).
    m.canRotate = !s.busy;
  }

  private applyDisplacement(dt: number, self: Combatant): void {
    const mv = self.movement;
    const fx = Math.sin(mv.yaw);
    const fz = Math.cos(mv.yaw);
    const s = self.strike;
    if (s.def && s.phase === 'startup' && s.timing.startup > 0) {
      const step = (s.def.lunge / s.timing.startup) * dt;
      mv.x += fx * step;
      mv.z += fz * step;
    }
    const d = self.defense;
    const rate = d.dodgeStepRate();
    if (rate > 0) {
      const dist = (d.dodgeDir === 'back' ? DEFENSE_TUNING.pullStep : DEFENSE_TUNING.slipStep) * rate * dt;
      if (d.dodgeDir === 'back') {
        mv.x -= fx * dist;
        mv.z -= fz * dist;
      } else {
        // Local +X (left) = (cos yaw, −sin yaw).
        const sign = d.dodgeDir === 'left' ? 1 : -1;
        mv.x += Math.cos(mv.yaw) * dist * sign;
        mv.z -= Math.sin(mv.yaw) * dist * sign;
      }
    }
  }

  private writeDefenderBoxes(def: Combatant): void {
    const p = this.pose;
    p.x = def.movement.x;
    p.z = def.movement.z;
    p.yaw = def.movement.yaw;
    p.crouch = def.defense.guardShape === 'body' ? COMBAT_TUNING.bodyGuardCrouch * def.defense.guardLevel : 0;
    p.headX = def.defense.headOffsetX();
    p.headZ = def.defense.headOffsetZ();
    writeHitboxes(this.boxes, p);
  }

  private testHits(now: number, att: Combatant, def: Combatant): void {
    const s = att.strike;
    if (!s.def || s.phase !== 'active' || s.hasHit) return;
    if (def.defense.dodging) def.defense.dodgeOverlappedActive = true;
    this.writeDefenderBoxes(def);
    const am = att.movement;
    writeStrikeCapsule(this.limb, s.def, s.target, s.phaseProgress, am.x, am.z, am.yaw);
    const part = testStrike(this.limb, s.target, this.boxes);
    if (!part) return;
    s.hasHit = true;
    this.resolveHit(now, att, def, part);
  }

  private resolveHit(now: number, att: Combatant, def: Combatant, part: HitPart): void {
    const s = att.strike;
    const sdef = s.def!;
    const region = PART_TO_REGION[part];
    const target = REGION_TARGET[region];
    const box = part === 'head' ? this.boxes.head : part === 'torso' ? this.boxes.torso : part === 'legL' ? this.boxes.legL : this.boxes.legR;
    const depth = capsuleContact(this.limb, box);
    const am = att.movement;
    const dm = def.movement;
    const dist = Math.hypot(am.x - dm.x, am.z - dm.z);
    const attackAngle = wrapAngle(Math.atan2(am.x - dm.x, am.z - dm.z) - dm.yaw);
    const block = def.defense.blockReduction(target, attackAngle);

    // Contact modifier: counters, whiff punishes, post-dodge counters, spam penalty.
    let contact = att.repeatMul;
    let counter = false;
    const dPhase = def.strike.phase;
    if (dPhase === 'startup' || dPhase === 'active') {
      contact *= DAMAGE_TUNING.counterMul;
      counter = true;
    } else if (dPhase === 'recovery') {
      contact *= DAMAGE_TUNING.punishMul;
    }
    if (s.counterBoost) {
      contact *= DAMAGE_TUNING.dodgeCounterMul;
      counter = true;
    }

    const A = att.attributes;
    const D = def.attributes;
    const di = this.damageInput;
    di.def = sdef;
    di.region = target;
    di.powerAttr = sdef.cls === 'punch' ? A.punchPower : A.kickPower;
    di.defenseAttr = target === 'head' ? D.headDefense : target === 'body' ? D.bodyDefense : D.legDefense;
    di.rangeMul = rangeModifier(sdef, dist, depth);
    di.blockReduction = block;
    di.staminaMul = att.stamina.effects.damageMul;
    di.contactMul = contact;
    const r = computeStrikeDamage(di, this.breakdown);
    const blocked = block >= COMBAT_TUNING.blockedThreshold;

    def.health.apply(region, r.damage);
    att.stats.damageDealt += r.damage;
    if (blocked) {
      att.stats.blocked++;
      const cost = def.stamina.value < 25 ? STAMINA_TUNING.blockCostLow : STAMINA_TUNING.blockCostPerHit;
      def.stamina.spend(cost, now);
      def.reaction.start('block', COMBAT_TUNING.blockstunS, region, Math.min(1, r.damage / 6));
    } else {
      att.stats.landed++;
      if (counter) att.stats.counters++;
      if (r.damage >= COMBAT_TUNING.significantDamage) att.stats.significant++;
      const stun = Math.min(COMBAT_TUNING.hitstunMaxS, Math.max(COMBAT_TUNING.hitstunMinS, COMBAT_TUNING.hitstunPerDamage * r.damage + 0.05));
      def.reaction.start('hit', stun, region, Math.min(1, r.damage / 12));
      if (r.damage >= COMBAT_TUNING.interruptDamage && def.strike.phase === 'startup') {
        def.strike.cancel(now);
        this.emit('interrupted', att, def, sdef, region, r.damage, false, counter);
      }
    }
    const e = this.event;
    e.x = this.limb.bx;
    e.y = this.limb.by;
    e.z = this.limb.bz;
    this.emit('hit', att, def, sdef, region, r.damage, blocked, counter);
  }

  private advance(dt: number, now: number, self: Combatant, opp: Combatant): void {
    const s = self.strike;
    const def = s.def;
    const res = s.step(dt, now);
    if (res === 'activeEnded' && def && !s.hasHit) {
      self.stats.missed++;
      const od = opp.defense;
      if (od.dodging || od.dodgeOverlappedActive) {
        od.counterUntil = now + DEFENSE_TUNING.counterWindowS;
        od.dodgeOverlappedActive = false;
        opp.stats.evaded++;
        this.emit('evaded', self, opp, def, null, 0, false, false);
      } else {
        this.emit('miss', self, opp, def, null, 0, false, false);
      }
    }
    self.defense.step(dt, now, !s.busy);
    self.reaction.step(dt);

    const mv = self.movement;
    const speed = mv.speed;
    const activity = s.busy ? 'attacking' : self.intent.fast && speed > 0.5 ? 'fastMoving' : speed > STAMINA_TUNING.movingSpeedThreshold ? 'moving' : 'standing';
    self.stamina.step(dt, now, activity);
  }

  private emit(type: CombatEventType, attacker: Combatant, defender: Combatant, strike: StrikeDef | null,
    region: HealthRegion | null, damage: number, blocked: boolean, counter: boolean): void {
    if (this.listeners.length === 0) return;
    const e = this.event;
    e.type = type;
    e.attacker = attacker;
    e.defender = defender;
    e.strike = strike;
    e.region = region;
    e.damage = damage;
    e.blocked = blocked;
    e.counter = counter;
    for (let i = 0; i < this.listeners.length; i++) this.listeners[i](e);
  }
}
