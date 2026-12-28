import { describe, expect, it } from 'vitest';
import { CombatSystem } from '../src/combat/CombatSystem';
import { createCombatAnimState, type Combatant, type StrikeId } from '../src/combat/CombatTypes';
import { FighterCombatState } from '../src/combat/FighterCombatState';
import { STRIKES } from '../src/combat/StrikeData';
import { strikeSpeedFactor } from '../src/combat/StrikeSystem';
import {
  fatigueDamageFactor,
  fatigueTimeFactor,
  STAMINA,
  strikeStaminaCost,
} from '../src/combat/StaminaSystem';
import { defenceFactor, isInFront } from '../src/combat/DefenseSystem';
import {
  closestSegmentSegment,
  createClosestPair,
  HurtVolumes,
  localToWorld,
  PART_HEAD,
  PART_LEG_L,
  PART_NONE,
  testStrike,
} from '../src/combat/HitDetection';
import { ARCHETYPES, attributeModifier, type ArchetypeId } from '../src/fighter/FighterAttributes';
import { DEFAULT_MOVE_MODIFIERS, FighterMovement } from '../src/fighter/FighterMovement';

const DT = 1 / 60;
type C = Combatant<FighterCombatState>;

function makeFighter(id: ArchetypeId = 'striker'): C {
  const attributes = ARCHETYPES[id].attributes;
  return {
    movement: new FighterMovement(),
    attributes,
    health: { head: 100, body: 100, legL: 100, legR: 100 },
    modifiers: { ...DEFAULT_MOVE_MODIFIERS },
    commands: { strike: null, bodyLevel: false, block: false },
    heightScale: 1,
    combat: new FighterCombatState(attributes),
  };
}

/** a at (0,0) facing +Z, b at (0,d) facing a (yaw π) unless `bYaw` is given. */
function setup(d: number, bYaw = Math.PI, aId: ArchetypeId = 'striker', bId: ArchetypeId = 'striker') {
  const a = makeFighter(aId);
  const b = makeFighter(bId);
  a.movement.reset(0, 0, 0);
  b.movement.reset(0, d, bYaw);
  const sys = new CombatSystem();
  return { a, b, sys };
}

/** One fixed step without movement (positions stay put; knockback velocity is ignored). */
function step(sys: CombatSystem, a: C, b: C) {
  sys.preStep(DT, a, b);
  sys.postStep(DT, a, b);
  return sys.events;
}

/** Run steps, collecting copies of all events. */
function run(sys: CombatSystem, a: C, b: C, steps: number) {
  const all: { type: string; attacker: number; strike: StrikeId; zone: string; damage: number; staminaDamage: number; counter: boolean; x: number; y: number; z: number }[] = [];
  for (let i = 0; i < steps; i++) for (const e of step(sys, a, b)) all.push({ ...e });
  return all;
}

describe('strike timing', () => {
  it('maps attribute speed: 90 → 0.95, 65 → 1.07', () => {
    expect(strikeSpeedFactor(90)).toBeCloseTo(0.95, 3);
    expect(strikeSpeedFactor(65)).toBeCloseTo(1.07, 3);
  });

  it('runs startup → active → recovery → idle with scaled phase lengths', () => {
    const { a, b, sys } = setup(3);
    const jab = STRIKES.jab;
    const ts = strikeSpeedFactor(ARCHETYPES.striker.attributes.punchSpeed);
    a.commands.strike = 'jab';
    step(sys, a, b);
    expect(a.commands.strike).toBeNull();
    expect(a.combat.strike).toBe('jab');
    expect(a.combat.timeScale).toBeCloseTo(ts, 6);
    expect(a.combat.phase).toBe('startup');
    const phases: string[] = [a.combat.phase];
    let steps = 1;
    while (a.combat.strike !== null && steps < 200) {
      step(sys, a, b);
      phases.push(a.combat.strike ? a.combat.phase : 'idle');
      steps++;
    }
    const total = (jab.startup + jab.active + jab.recovery) * ts;
    expect(steps).toBe(Math.ceil(total / DT - 1e-6));
    const firstActive = phases.indexOf('active');
    const firstRecovery = phases.indexOf('recovery');
    expect(firstActive).toBe(Math.ceil(jab.startup * ts / DT - 1e-6) - 1);
    expect(firstRecovery).toBe(Math.ceil((jab.startup + jab.active) * ts / DT - 1e-6) - 1);
  });

  it('wrestler (punchSpeed 68) is slower than the striker (90)', () => {
    const s = setup(3, Math.PI, 'striker', 'wrestler');
    s.a.commands.strike = 'cross';
    s.b.commands.strike = 'cross';
    step(s.sys, s.a, s.b);
    expect(s.b.combat.timeScale).toBeGreaterThan(s.a.combat.timeScale);
  });

  it('fatigue slows strikes by up to 25 %', () => {
    expect(fatigueTimeFactor(100)).toBe(1);
    expect(fatigueTimeFactor(25)).toBe(1);
    expect(fatigueTimeFactor(0)).toBeCloseTo(1.25, 6);
    const { a, b, sys } = setup(3);
    a.combat.stamina = 0;
    a.commands.strike = 'jab';
    step(sys, a, b);
    expect(a.combat.timeScale).toBeCloseTo(0.95 * 1.25, 3);
  });

  it('buffers a strike pressed during recovery and starts it inside the cancel window', () => {
    const { a, b, sys } = setup(3);
    const jab = STRIKES.jab;
    a.commands.strike = 'jab';
    step(sys, a, b);
    while (a.combat.phase !== 'recovery') step(sys, a, b);
    a.commands.strike = 'cross';
    step(sys, a, b);
    expect(a.combat.strike).toBe('jab');
    expect(a.combat.queued).toBe('cross');
    let prevElapsed = a.combat.elapsed;
    while (a.combat.strike === 'jab') {
      prevElapsed = a.combat.elapsed;
      step(sys, a, b);
    }
    expect(a.combat.strike).toBe('cross');
    const ts = 0.95;
    const total = (jab.startup + jab.active + jab.recovery) * ts;
    // Cancelled early: the jab never reached its natural end.
    expect(prevElapsed + DT).toBeLessThan(total);
    expect(total - (prevElapsed + DT)).toBeLessThanOrEqual(jab.cancelWindow * ts + 1e-9);
  });

  it('buffer expires after 0.3 s and cannot start during hitstun', () => {
    const { a, b, sys } = setup(3);
    a.combat.hitstun = 0.5;
    a.commands.strike = 'jab';
    for (let i = 0; i < 25; i++) step(sys, a, b);
    expect(a.combat.strike).toBeNull();
    expect(a.combat.queued).toBeNull();
  });

  it('a strike queued during hitstun starts when the stun ends', () => {
    const { a, b, sys } = setup(3);
    a.combat.hitstun = 0.1;
    a.commands.strike = 'jab';
    step(sys, a, b);
    expect(a.combat.strike).toBeNull();
    for (let i = 0; i < 6; i++) step(sys, a, b);
    expect(a.combat.strike).toBe('jab');
  });
});

describe('stamina', () => {
  it('strike cost scales with the stamina attribute', () => {
    expect(strikeStaminaCost(STRIKES.cross, 85)).toBeCloseTo(4.5 * 0.895, 6);
    const { a, b, sys } = setup(3);
    a.commands.strike = 'headKick';
    step(sys, a, b);
    expect(a.combat.stamina).toBeCloseTo(100 - strikeStaminaCost(STRIKES.headKick, 85), 6);
  });

  it('regen waits 0.6 s after the strike ends, then runs at 8 × recovery modifier', () => {
    const { a, b, sys } = setup(3);
    a.combat.stamina = 50;
    a.commands.strike = 'jab';
    step(sys, a, b);
    const afterCost = a.combat.stamina;
    while (a.combat.strike !== null) step(sys, a, b);
    expect(a.combat.stamina).toBeCloseTo(afterCost, 6); // no regen during the strike
    for (let i = 0; i < 33; i++) step(sys, a, b); // ≈0.57 s after the strike: still in the delay
    expect(a.combat.stamina).toBeCloseTo(afterCost, 6);
    for (let i = 0; i < 4; i++) step(sys, a, b);
    expect(a.combat.stamina).toBeGreaterThan(afterCost);
    const s0 = a.combat.stamina;
    for (let i = 0; i < 60; i++) step(sys, a, b);
    const rate = 8 * attributeModifier(ARCHETYPES.striker.attributes.recovery);
    expect(a.combat.stamina - s0).toBeCloseTo(rate * 1, 6);
  });

  it('guard reduces regen to 0.4×, fast movement drains, stamina clamps to [0, 100]', () => {
    const { a, b, sys } = setup(3);
    a.combat.stamina = 50;
    a.commands.block = true;
    for (let i = 0; i < 10; i++) step(sys, a, b);
    const s0 = a.combat.stamina;
    for (let i = 0; i < 60; i++) step(sys, a, b);
    const rate = 8 * attributeModifier(ARCHETYPES.striker.attributes.recovery);
    expect(a.combat.stamina - s0).toBeCloseTo(rate * 0.4, 2);

    a.commands.block = false;
    a.movement.vz = 3;
    const s1 = a.combat.stamina;
    for (let i = 0; i < 60; i++) step(sys, a, b);
    expect(a.combat.stamina).toBeCloseTo(s1 - STAMINA.fastMoveDrain, 3);
    a.movement.vz = 0;

    a.combat.stamina = 99.9;
    for (let i = 0; i < 120; i++) step(sys, a, b);
    expect(a.combat.stamina).toBe(100);

    a.combat.stamina = 1;
    a.commands.strike = 'headKick';
    step(sys, a, b);
    expect(a.combat.stamina).toBe(0);
    expect(a.combat.strike).toBe('headKick'); // allowed even when exhausted
  });
});

describe('hit detection geometry', () => {
  it('localToWorld: +X is the fighter’s left, +Z forward', () => {
    const m = new FighterMovement();
    m.reset(1, 2, Math.PI / 2); // facing +X
    const right = { x: -Math.cos(m.yaw), z: Math.sin(m.yaw) };
    const out = localToWorld({ x: 0, y: 0, z: 0 }, 1, 2, m.yaw, 1, 1.5, 0, 1);
    // local +X (left) is opposite of FighterMovement's right vector.
    expect(out.x - 1).toBeCloseTo(-right.x, 6);
    expect(out.z - 2).toBeCloseTo(-right.z, 6);
    expect(out.y).toBe(1.5);
    const fwd = localToWorld({ x: 0, y: 0, z: 0 }, 1, 2, m.yaw, 0, 0, 1, 1);
    expect(fwd.x).toBeCloseTo(2, 6);
    expect(fwd.z).toBeCloseTo(2, 6);
  });

  it('segment-segment closest distance', () => {
    const pair = createClosestPair();
    const d2 = closestSegmentSegment(pair, { x: -1, y: 0, z: 0 }, { x: 1, y: 0, z: 0 }, { x: 0, y: 1, z: -1 }, { x: 0, y: 1, z: 1 });
    expect(Math.sqrt(d2)).toBeCloseTo(1, 6);
    expect(pair.a.x).toBeCloseTo(0, 6);
    expect(pair.b.y).toBeCloseTo(1, 6);
  });

  it('swept test catches a sphere passing through the head between steps (no tunnelling)', () => {
    const vol = new HurtVolumes();
    vol.update(0, 1, Math.PI, 1);
    const out = { x: 0, y: 0, z: 0 };
    // Endpoints both outside the head, segment passes through it.
    const hit = testStrike(vol, 'head', { x: 0, y: 1.68, z: 0.5 }, { x: 0, y: 1.68, z: 1.5 }, 0.05, out);
    expect(hit).toBe(PART_HEAD);
    const miss = testStrike(vol, 'head', { x: 0, y: 2.2, z: 0.5 }, { x: 0, y: 2.2, z: 1.5 }, 0.05, out);
    expect(miss).toBe(PART_NONE);
  });

  it('leg test picks the closer leg', () => {
    const vol = new HurtVolumes();
    vol.update(0, 1, Math.PI, 1); // lead (left) leg at world x −0.11, z 0.88
    const out = { x: 0, y: 0, z: 0 };
    const part = testStrike(vol, 'legs', { x: -0.11, y: 0.45, z: 0.6 }, { x: -0.11, y: 0.45, z: 0.8 }, 0.1, out);
    expect(part).toBe(PART_LEG_L);
  });
});

describe('hits and damage', () => {
  it('jab hits the head at close range, emits an event with world impact point', () => {
    const { a, b, sys } = setup(1.0);
    a.commands.strike = 'jab';
    const ev = run(sys, a, b, 30);
    expect(ev.length).toBe(1);
    const e = ev[0];
    expect(e.type).toBe('hit');
    expect(e.attacker).toBe(0);
    expect(e.strike).toBe('jab');
    expect(e.zone).toBe('head');
    const expected =
      4 * attributeModifier(88) * defenceFactor(ARCHETYPES.striker.attributes, 'head');
    expect(e.damage).toBeCloseTo(expected, 6);
    expect(b.health.head).toBeCloseTo(100 - expected, 6);
    // Impact on b's head sphere (centre (0, 1.68, 0.98), r 0.12).
    const dist = Math.hypot(e.x - 0, e.y - 1.68, e.z - 0.98);
    expect(dist).toBeCloseTo(0.12, 3);
    expect(e.z).toBeLessThan(0.98); // on the side facing the attacker
    expect(b.combat.lastHitZone).toBe('head');
    expect(b.combat.lastHitBlocked).toBe(false);
  });

  it('jab misses at 2.0 m', () => {
    const { a, b, sys } = setup(2.0);
    a.commands.strike = 'jab';
    expect(run(sys, a, b, 30).length).toBe(0);
    expect(b.health.head).toBe(100);
  });

  it('attacker index 1 when b strikes; event pool reused across steps', () => {
    const { a, b, sys } = setup(1.0);
    b.commands.strike = 'cross';
    const ev = run(sys, a, b, 40);
    expect(ev.length).toBe(1);
    expect(ev[0].attacker).toBe(1);
    expect(ev[0].zone).toBe('head');
    expect(a.health.head).toBeLessThan(100);
  });

  it('head strike that misses the head but touches the torso lands on the body at 0.6×', () => {
    const a = makeFighter();
    const b = { ...makeFighter(), heightScale: 1.25 }; // head out of reach, chest at punch height
    a.movement.reset(0, 0, 0);
    b.movement.reset(0, 1.0, Math.PI);
    const sys = new CombatSystem();
    a.commands.strike = 'cross';
    const ev = run(sys, a, b, 40);
    expect(ev.length).toBe(1);
    expect(ev[0].zone).toBe('body');
    const expected = 8 * 0.6 * attributeModifier(88) * defenceFactor(ARCHETYPES.striker.attributes, 'body');
    expect(ev[0].damage).toBeCloseTo(expected, 6);
  });

  it('each strike hits at most once', () => {
    const { a, b, sys } = setup(0.8);
    a.commands.strike = 'leadHook';
    const ev = run(sys, a, b, 60);
    expect(ev.length).toBe(1);
  });

  it('body-level jab hits the body for 0.9× and drains stamina', () => {
    const { a, b, sys } = setup(1.0);
    a.commands.strike = 'jab';
    a.commands.bodyLevel = true;
    const ev = run(sys, a, b, 30);
    expect(ev.length).toBe(1);
    expect(ev[0].zone).toBe('body');
    const expected = 4 * 0.9 * attributeModifier(88) * defenceFactor(ARCHETYPES.striker.attributes, 'body');
    expect(ev[0].damage).toBeCloseTo(expected, 6);
    expect(ev[0].staminaDamage).toBeCloseTo(expected * 0.8, 6);
    expect(b.health.body).toBeCloseTo(100 - expected, 6);
  });

  it('block reduces damage to chip and drains defender stamina', () => {
    const { a, b, sys } = setup(1.0);
    b.commands.block = true;
    for (let i = 0; i < 10; i++) step(sys, a, b);
    expect(b.combat.blockWeight).toBe(1);
    const st = b.combat.stamina;
    a.commands.strike = 'cross';
    const ev = run(sys, a, b, 40);
    expect(ev.length).toBe(1);
    expect(ev[0].type).toBe('blocked');
    const full = 8 * attributeModifier(88) * defenceFactor(ARCHETYPES.striker.attributes, 'head');
    expect(ev[0].damage).toBeCloseTo(full * 0.15, 6);
    expect(ev[0].staminaDamage).toBeCloseTo(8 * 0.6, 6);
    expect(ev[0].counter).toBe(false);
    expect(b.combat.stamina).toBeLessThan(st - 4.7);
    expect(b.combat.lastHitBlocked).toBe(true);
    expect(b.combat.hitstun).toBe(0);
  });

  it('head strike vs a defender facing away cannot be blocked', () => {
    expect(isInFront(0, 1, 0, 0, 0)).toBe(false);
    const { a, b, sys } = setup(1.0, 0); // b faces away (+Z)
    b.commands.block = true;
    for (let i = 0; i < 10; i++) step(sys, a, b);
    a.commands.strike = 'jab';
    const ev = run(sys, a, b, 30);
    expect(ev.length).toBe(1);
    expect(ev[0].type).toBe('hit');
  });

  it('leg kicks ignore the guard and damage the lead leg', () => {
    const { a, b, sys } = setup(1.0);
    b.commands.block = true;
    for (let i = 0; i < 10; i++) step(sys, a, b);
    a.commands.strike = 'legKick';
    const ev = run(sys, a, b, 60);
    expect(ev.length).toBe(1);
    expect(ev[0].type).toBe('hit');
    expect(ev[0].zone).toBe('legs');
    expect(b.health.legL).toBeLessThan(100);
    expect(b.health.legR).toBe(100);
    const expected = 7 * attributeModifier(80) * defenceFactor(ARCHETYPES.striker.attributes, 'legs');
    expect(ev[0].damage).toBeCloseTo(expected, 6);
    expect(b.combat.lastHitSide).toBeGreaterThan(0); // rear-leg kick lands from the defender's left
  });

  it('a leg kick to a fighter in southpaw-like (turned) orientation can hit the rear leg', () => {
    // b turned so its rear (right) leg faces the attacker's kick path.
    const { a, b, sys } = setup(1.0, Math.PI + 1.4);
    a.commands.strike = 'legKick';
    const ev = run(sys, a, b, 60);
    expect(ev.length).toBe(1);
    expect(b.health.legR + b.health.legL).toBeLessThan(200);
  });

  it('counter: hitting a defender in strike startup does 1.25× and interrupts it', () => {
    const { a, b, sys } = setup(1.0);
    // a jab; b throws a head kick so it is still in startup when the jab lands.
    a.commands.strike = 'jab';
    b.commands.strike = 'headKick';
    const ev = run(sys, a, b, 12);
    expect(ev.length).toBe(1);
    expect(ev[0].counter).toBe(true);
    const base = 4 * attributeModifier(88) * defenceFactor(ARCHETYPES.striker.attributes, 'head');
    expect(ev[0].damage).toBeCloseTo(base * 1.25, 6);
    expect(b.combat.strike).toBeNull();
  });

  it('fatigue lowers damage', () => {
    expect(fatigueDamageFactor(0)).toBeCloseTo(0.75, 6);
    const fresh = setup(1.0);
    fresh.a.commands.strike = 'jab';
    const e1 = run(fresh.sys, fresh.a, fresh.b, 30)[0];
    const tired = setup(1.0);
    tired.a.combat.stamina = 0;
    tired.a.commands.strike = 'jab';
    const e2 = run(tired.sys, tired.a, tired.b, 30)[0];
    expect(e2.damage).toBeCloseTo(e1.damage * 0.75, 6);
  });

  it('health clamps at 0', () => {
    const { a, b, sys } = setup(1.0);
    b.health.head = 1;
    a.commands.strike = 'headKick';
    run(sys, a, b, 80);
    expect(b.health.head).toBe(0);
  });
});

describe('movement modifiers', () => {
  it('strike slows movement and freezes rotation from the active phase', () => {
    const { a, b, sys } = setup(3);
    step(sys, a, b);
    expect(a.modifiers).toEqual({ speedMul: 1, accelMul: 1, canRotate: true });
    a.commands.strike = 'cross';
    step(sys, a, b);
    expect(a.modifiers.speedMul).toBeCloseTo(STRIKES.cross.moveSpeedMul, 6);
    expect(a.modifiers.canRotate).toBe(true);
    while (a.combat.phase === 'startup') step(sys, a, b);
    expect(a.modifiers.canRotate).toBe(false);
    while (a.combat.strike !== null) step(sys, a, b);
    expect(a.modifiers.canRotate).toBe(true);
    expect(a.modifiers.speedMul).toBe(1);
  });

  it('guard and hitstun slow movement; fatigue too', () => {
    const { a, b, sys } = setup(3);
    a.commands.block = true;
    for (let i = 0; i < 10; i++) step(sys, a, b);
    expect(a.modifiers.speedMul).toBeCloseTo(0.75, 6);
    a.commands.block = false;
    a.combat.hitstun = 0.3;
    step(sys, a, b);
    expect(a.modifiers.speedMul).toBeLessThanOrEqual(0.35);
    a.combat.hitstun = 0;
    for (let i = 0; i < 10; i++) step(sys, a, b);
    a.combat.stamina = 0;
    a.combat.regenDelay = 10;
    step(sys, a, b);
    expect(a.modifiers.speedMul).toBeCloseTo(0.8, 6);
  });

  it('guard cannot be raised while striking or in hitstun', () => {
    const { a, b, sys } = setup(3);
    a.commands.block = true;
    a.commands.strike = 'jab';
    for (let i = 0; i < 5; i++) step(sys, a, b);
    expect(a.combat.blockWeight).toBe(0);
  });
});

describe('animation state', () => {
  it('interpolates strike time and guard without allocation', () => {
    const { a, b, sys } = setup(3);
    const out = createCombatAnimState();
    a.commands.strike = 'jab';
    step(sys, a, b);
    step(sys, a, b);
    a.combat.getAnimState(out, 0.5);
    expect(out.strike).toBe('jab');
    expect(out.strikeTime).toBeCloseTo(1.5 * DT, 6);
    expect(out.strikeTimeScale).toBeCloseTo(0.95, 3);
    expect(out.hitZone).toBeNull();
    const ref = out;
    a.combat.getAnimState(out, 1);
    expect(out).toBe(ref);
    expect(a.combat.busy).toBe(true);
  });

  it('reports the last hit for the defender', () => {
    const { a, b, sys } = setup(1.0);
    a.commands.strike = 'leadHook';
    run(sys, a, b, 20);
    const out = createCombatAnimState();
    b.combat.getAnimState(out, 1);
    expect(out.hitZone).toBe('head');
    expect(out.hitStrength).toBeGreaterThan(0);
    expect(out.hitSide).toBeLessThan(0); // lead hook comes from the attacker's left = defender's right
    expect(out.hitBlocked).toBe(false);
  });

  it('reset restores full health and stamina', () => {
    const { a, b, sys } = setup(1.0);
    a.commands.strike = 'cross';
    run(sys, a, b, 30);
    sys.reset(a, b);
    expect(b.health.head).toBe(100);
    expect(a.combat.stamina).toBe(100);
    expect(a.combat.busy).toBe(false);
    expect(sys.events.length).toBe(0);
  });

  it('is deterministic', () => {
    const go = () => {
      const { a, b, sys } = setup(0.9);
      const seq: StrikeId[] = ['jab', 'cross', 'leadHook', 'legKick', 'bodyKick', 'uppercut'];
      let n = 0;
      for (let i = 0; i < 300; i++) {
        if (i % 20 === 0) a.commands.strike = seq[n++ % seq.length];
        if (i % 33 === 0) b.commands.strike = seq[(n + 2) % seq.length];
        b.commands.block = i % 50 < 25;
        step(sys, a, b);
      }
      return [a.health, b.health, a.combat.stamina, b.combat.stamina];
    };
    expect(go()).toEqual(go());
  });
});
