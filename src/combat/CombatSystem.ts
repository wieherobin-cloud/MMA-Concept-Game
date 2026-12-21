/**
 * Combat orchestration for a pair of fighters. Call order per fixed step:
 *   combat.preStep(dt, a, b)   — commands, strike machines, stun timers, guard, stamina,
 *                                writes a.modifiers / b.modifiers
 *   movement + separation + cage constraint
 *   combat.postStep(dt, a, b)  — hit detection, damage, stun, knockback, events
 *
 * Damage on a clean hit:
 *   base × levelFactor (0.9 for body-level punches) × fallback (0.6 when a head strike
 *   misses the head but catches the torso) × attributeModifier(punchPower|kickPower)
 *   × defenceFactor(zone) × fatigueDamageFactor(attacker) × counter (1.25 if the defender
 *   was in a strike's startup; that strike is interrupted).
 * Clean body hits drain defender stamina (damage × 0.8). Blocked hits: see DefenseSystem.
 * Only clean hits during startup interrupt the defender's strike; hits during active /
 * recovery let it finish (the defender is in hitstun afterwards).
 * Hitstun: no new strikes (commands are buffered), no guard, movement × 0.35.
 * Blockstun: no new strikes, guard held, movement × 0.5.
 * Knockback: defender velocity += attacker forward × knockback × strength.
 *
 * Allocation-free in steady state: events come from a pool, scratch vectors are reused.
 */
import { attributeModifier, MAX_HEALTH } from '../fighter/FighterAttributes';
import type { CombatEvent, Combatant, Zone } from './CombatTypes';
import { defenceFactor, DEFENSE, isBlocked, stepGuard } from './DefenseSystem';
import type { FighterCombatState } from './FighterCombatState';
import {
  HurtVolumes,
  localToWorld,
  PART_HEAD,
  PART_LEG_L,
  PART_NONE,
  PART_TORSO,
  testStrike,
  type StrikeTarget,
  type Vec3,
} from './HitDetection';
import { fatigueDamageFactor, fatigueMoveFactor, STAMINA, stepStamina } from './StaminaSystem';
import { interruptStrike, stepStrikeMachine, strikeSpherePosition } from './StrikeSystem';

export const COMBAT_TUNING = {
  counterMul: 1.25,
  bodyPunchMul: 0.9,
  /** Head strike that misses the head but touches the torso. */
  headFallbackMul: 0.6,
  hitstunMoveMul: 0.35,
  blockstunMoveMul: 0.5,
  /** Knockback speed (m/s) at strength 1; blocked hits use `blockedKnockbackMul` of it. */
  knockback: 1.0,
  blockedKnockbackMul: 0.4,
  /** Damage giving hit strength 1 for the animation. */
  strengthRef: 20,
  /** Lateral distance (m) of the strike origin giving hitSide ±1. */
  sideRef: 0.5,
} as const;

type C = Combatant<FighterCombatState>;

function createEvent(): CombatEvent {
  return {
    type: 'hit', attacker: 0, strike: 'jab', zone: 'head', damage: 0, staminaDamage: 0,
    counter: false, x: 0, y: 0, z: 0,
  };
}

export class CombatSystem {
  readonly events: CombatEvent[] = [];
  private readonly pool: CombatEvent[] = [createEvent(), createEvent(), createEvent(), createEvent()];
  private readonly vol = new HurtVolumes();
  private readonly p0: Vec3 = { x: 0, y: 0, z: 0 };
  private readonly p1: Vec3 = { x: 0, y: 0, z: 0 };
  private readonly impact: Vec3 = { x: 0, y: 0, z: 0 };
  private readonly origin: Vec3 = { x: 0, y: 0, z: 0 };

  preStep(dt: number, a: C, b: C): void {
    this.events.length = 0;
    this.preFighter(dt, a);
    this.preFighter(dt, b);
  }

  postStep(_dt: number, a: C, b: C): void {
    this.resolve(0, a, b);
    this.resolve(1, b, a);
  }

  reset(a: C, b: C): void {
    this.events.length = 0;
    for (const c of [a, b]) {
      c.combat.reset();
      const h = c.health;
      h.head = h.body = h.legL = h.legR = MAX_HEALTH;
      c.modifiers.speedMul = 1;
      c.modifiers.accelMul = 1;
      c.modifiers.canRotate = true;
      c.commands.strike = null;
    }
  }

  // ---------------------------------------------------------------------------
  private preFighter(dt: number, c: C): void {
    const s = c.combat;
    stepStrikeMachine(s, dt, c.commands);

    const striking = s.strike !== null;
    s.prevGuard = s.guard;
    const guardHeld = (c.commands.block && !striking && s.hitstun <= 0) || s.blockstun > 0;
    s.guard = stepGuard(s.guard, guardHeld, dt);

    // Regen delay counts from the END of a strike.
    if (striking) s.regenDelay = STAMINA.regenDelay;
    stepStamina(s, dt, s.attributes.recovery, s.guard, striking, c.movement.speed > STAMINA.fastMoveSpeed);

    // Movement modifiers.
    let speed = 1;
    let rotate = true;
    const def = s.def;
    if (def !== null) {
      speed = def.moveSpeedMul;
      if (s.elapsed >= def.startup * s.timeScale) rotate = false;
    }
    if (s.hitstun > 0) speed = Math.min(speed, COMBAT_TUNING.hitstunMoveMul);
    else if (s.blockstun > 0) speed = Math.min(speed, COMBAT_TUNING.blockstunMoveMul);
    speed *= 1 - (1 - DEFENSE.guardMoveMul) * s.guard;
    speed *= fatigueMoveFactor(s.stamina);
    const m = c.modifiers;
    m.speedMul = speed;
    m.accelMul = 1;
    m.canRotate = rotate;
  }

  private resolve(attackerIndex: 0 | 1, att: C, dfd: C): void {
    const s = att.combat;
    const def = s.def;
    if (def === null || s.hasHit) return;
    const ts = s.timeScale;
    const t0 = def.startup * ts;
    const t1 = (def.startup + def.active) * ts;
    // Did this step's time interval [prevElapsed, elapsed] overlap the active window?
    if (s.elapsed < t0 || s.prevElapsed > t1) return;
    const pa = (Math.max(s.prevElapsed, t0) - t0) / (t1 - t0);
    const pb = (Math.min(s.elapsed, t1) - t0) / (t1 - t0);
    const body = s.level === 'body';
    const am = att.movement;
    strikeSpherePosition(this.p0, def, body, pa, am, att.heightScale);
    strikeSpherePosition(this.p1, def, body, pb, am, att.heightScale);

    const target: StrikeTarget = def.zone === 'legs' ? 'legs' : body || def.zone === 'body' ? 'body' : 'head';
    const dm = dfd.movement;
    this.vol.update(dm.x, dm.z, dm.yaw, dfd.heightScale);
    let part = testStrike(this.vol, target, this.p0, this.p1, def.hitRadius, this.impact);
    if (target === 'head' && part !== PART_HEAD) {
      // Torso touched by a head strike: remember it, but give the head the rest of the
      // active phase (straight punches rise towards the head and graze the chest first).
      if (part === PART_TORSO && !s.fallbackPending) {
        s.fallbackPending = true;
        s.fallbackX = this.impact.x;
        s.fallbackY = this.impact.y;
        s.fallbackZ = this.impact.z;
      }
      if (!s.fallbackPending || s.elapsed < t1) return;
      part = PART_TORSO;
      this.impact.x = s.fallbackX;
      this.impact.y = s.fallbackY;
      this.impact.z = s.fallbackZ;
    }
    if (part === PART_NONE) return;
    s.hasHit = true;

    const ds = dfd.combat;
    const zone: Zone = part === PART_HEAD ? 'head' : part === PART_TORSO ? 'body' : 'legs';
    const blocked = isBlocked(ds.guard, ds.strike !== null, zone, dm.x, dm.z, dm.yaw, am.x, am.z);
    const counter = !blocked && ds.strike !== null && ds.phase === 'startup';

    const T = COMBAT_TUNING;
    const levelMul = def.kind === 'punch' && body ? T.bodyPunchMul : 1;
    const fallbackMul = target === 'head' && part === PART_TORSO ? T.headFallbackMul : 1;
    const power = def.kind === 'punch' ? att.attributes.punchPower : att.attributes.kickPower;
    let damage =
      def.damage * levelMul * fallbackMul * attributeModifier(power) * defenceFactor(dfd.attributes, zone) *
      fatigueDamageFactor(s.stamina);
    const fullDamage = damage;
    let staminaDamage = 0;
    if (blocked) {
      damage *= DEFENSE.chipMul;
      staminaDamage = def.damage * DEFENSE.blockStaminaMul;
      ds.blockstun = Math.max(ds.blockstun, def.blockstun);
      ds.regenDelay = STAMINA.regenDelay;
    } else {
      if (counter) {
        damage *= T.counterMul;
        interruptStrike(ds);
      }
      if (zone === 'body') staminaDamage = damage * STAMINA.bodyHitDrain;
      ds.hitstun = Math.max(ds.hitstun, def.hitstun);
    }

    // Health / stamina.
    const h = dfd.health;
    if (zone === 'head') h.head = Math.max(0, h.head - damage);
    else if (zone === 'body') h.body = Math.max(0, h.body - damage);
    else if (part === PART_LEG_L) h.legL = Math.max(0, h.legL - damage);
    else h.legR = Math.max(0, h.legR - damage);
    ds.stamina = Math.max(0, ds.stamina - staminaDamage);

    // Animation info: side from the strike origin in the defender's frame (+ = defender's left).
    localToWorld(this.origin, am.x, am.z, am.yaw, def.from[0], 0, def.from[2], 1);
    const lateral = (this.origin.x - dm.x) * Math.cos(dm.yaw) - (this.origin.z - dm.z) * Math.sin(dm.yaw);
    const side = lateral / T.sideRef;
    const strength = Math.min(1, (blocked ? fullDamage * 0.5 : damage) / T.strengthRef);
    ds.lastHitZone = zone;
    ds.lastHitAge = 0;
    ds.prevLastHitAge = 0;
    ds.lastHitStrength = strength;
    ds.lastHitSide = side < -1 ? -1 : side > 1 ? 1 : side;
    ds.lastHitBlocked = blocked;

    // Knockback along the attacker's facing.
    const kb = T.knockback * (blocked ? T.blockedKnockbackMul : 1) * Math.max(0.3, strength);
    dm.vx += Math.sin(am.yaw) * kb;
    dm.vz += Math.cos(am.yaw) * kb;

    // Event.
    const idx = this.events.length;
    if (idx >= this.pool.length) this.pool.push(createEvent());
    const e = this.pool[idx];
    e.type = blocked ? 'blocked' : 'hit';
    e.attacker = attackerIndex;
    e.strike = def.id;
    e.zone = zone;
    e.damage = damage;
    e.staminaDamage = staminaDamage;
    e.counter = counter;
    e.x = this.impact.x;
    e.y = this.impact.y;
    e.z = this.impact.z;
    this.events.push(e);
  }
}
