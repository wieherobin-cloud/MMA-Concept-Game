import { describe, expect, it } from 'vitest';
import { Combatant } from '../src/combat/Combatant';
import { CombatSystem, type CombatEvent } from '../src/combat/CombatSystem';
import { computeStrikeDamage, rangeModifier } from '../src/combat/DamageSystem';
import { DEFENSE_TUNING } from '../src/combat/DefenseSystem';
import { capsuleContact, makeCapsule, makeHitboxes, writeHitboxes, writeStrikeCapsule } from '../src/combat/HitDetection';
import { StaminaState } from '../src/combat/StaminaSystem';
import { resolveTiming, STRIKES, type StrikeId, StrikeState } from '../src/combat/StrikeSystem';
import { ARCHETYPES } from '../src/fighter/FighterAttributes';
import { OctagonBounds, separateFightersInBounds } from '../src/fighter/FighterMovement';

const DT = 1 / 60;

function setup(distance: number, attacker = ARCHETYPES.striker, defender = ARCHETYPES.wrestler) {
  const a = new Combatant('A', attacker.attributes);
  const b = new Combatant('B', defender.attributes);
  a.movement.reset(-distance / 2, 0, Math.PI / 2);
  b.movement.reset(distance / 2, 0, -Math.PI / 2);
  const sys = new CombatSystem();
  const events: CombatEvent[] = [];
  sys.on((e) => events.push({ ...e, breakdown: { ...e.breakdown } }));
  const bounds = new OctagonBounds(4.6);
  let now = 0;
  const step = (n = 1) => {
    for (let i = 0; i < n; i++) {
      now += DT;
      sys.preStep(now, a, b);
      a.movement.step(DT, a.intent, b.movement.x, b.movement.z, a.modifiers);
      b.movement.step(DT, b.intent, a.movement.x, a.movement.z, b.modifiers);
      sys.displace(DT, a, b);
      separateFightersInBounds(a.movement, b.movement, bounds);
      sys.postStep(DT, now, a, b);
    }
  };
  const throwStrike = (who: Combatant, id: StrikeId, body = false) => {
    who.commands.strike = id;
    who.commands.body = body;
  };
  return { a, b, sys, events, step, throwStrike, now: () => now };
}

const hits = (ev: CombatEvent[]) => ev.filter((e) => e.type === 'hit');

describe('strike timing', () => {
  it('uses separate startup / active / recovery phases from the spec table', () => {
    const t = resolveTiming(STRIKES.jab, 75, 1, false, { startup: 0, active: 0, recovery: 0 });
    expect(t.startup).toBeCloseTo(0.14, 6);
    expect(t.recovery).toBeCloseTo(0.26, 6);
    const hk = resolveTiming(STRIKES.headKick, 75, 1, false, { startup: 0, active: 0, recovery: 0 });
    expect(hk.startup).toBeCloseTo(0.34, 6);
    expect(hk.recovery).toBeCloseTo(0.85, 6);
  });

  it('faster fighters and fresh stamina strike faster; low stamina slows strikes', () => {
    const fast = resolveTiming(STRIKES.cross, 90, 1, false, { startup: 0, active: 0, recovery: 0 });
    const slow = resolveTiming(STRIKES.cross, 65, 1, false, { startup: 0, active: 0, recovery: 0 });
    const tired = resolveTiming(STRIKES.cross, 90, 1.25, false, { startup: 0, active: 0, recovery: 0 });
    expect(fast.startup).toBeLessThan(slow.startup);
    expect(tired.startup).toBeGreaterThan(fast.startup);
  });

  it('limits combos to 4 strikes and only cancels recovery late in recovery', () => {
    const s = new StrikeState();
    const t = { startup: 0.1, active: 0.1, recovery: 0.3 };
    let now = 0;
    s.start(STRIKES.jab, 'head', t, now, false);
    expect(s.canStartNew()).toBe(false); // startup
    for (let combo = 2; combo <= 4; combo++) {
      while (!s.canStartNew()) {
        now += DT;
        s.step(DT, now);
      }
      s.start(STRIKES.jab, 'head', t, now, false);
      expect(s.comboCount).toBe(combo);
    }
    // 4th strike: cannot be cancelled into a 5th.
    for (let i = 0; i < 60 && s.busy; i++) {
      now += DT;
      s.step(DT, now);
      if (s.busy) expect(s.canStartNew()).toBe(false);
    }
  });

  it('penalises spamming the same strike', () => {
    const s = new StrikeState();
    const t = { startup: 0.1, active: 0.1, recovery: 0.1 };
    s.start(STRIKES.leadHook, 'head', t, 0, false);
    expect(s.repetitionMultiplier()).toBe(1);
    s.start(STRIKES.leadHook, 'head', t, 0.5, false);
    s.start(STRIKES.leadHook, 'head', t, 1.0, false);
    expect(s.repetitionMultiplier()).toBeCloseTo(0.8, 6);
    s.start(STRIKES.cross, 'head', t, 1.5, false);
    expect(s.repetitionMultiplier()).toBe(1);
  });
});

describe('hit detection', () => {
  it('a jab at range connects with the head; out of range it cannot', () => {
    const boxes = makeHitboxes();
    const limb = makeCapsule();
    writeStrikeCapsule(limb, STRIKES.jab, 'head', 0.5, 0, 0, 0);
    writeHitboxes(boxes, { x: 0, z: 1.0, yaw: Math.PI, crouch: 0, headX: 0, headZ: 0 });
    expect(capsuleContact(limb, boxes.head)).toBeGreaterThan(0);
    writeHitboxes(boxes, { x: 0, z: 1.6, yaw: Math.PI, crouch: 0, headX: 0, headZ: 0 });
    expect(capsuleContact(limb, boxes.head)).toBeLessThan(0);
  });

  it('a lateral slip makes a straight punch miss the head', () => {
    const boxes = makeHitboxes();
    const limb = makeCapsule();
    writeStrikeCapsule(limb, STRIKES.cross, 'head', 0.5, 0, 0, 0);
    writeHitboxes(boxes, { x: 0, z: 1.0, yaw: Math.PI, crouch: 0, headX: DEFENSE_TUNING.slipHeadOffset, headZ: 0 });
    expect(capsuleContact(limb, boxes.head)).toBeLessThan(0);
  });
});

describe('damage formula', () => {
  it('matches base × modifiers and clamps', () => {
    const out = { damage: 0, attributeMul: 0, rangeMul: 0, defenseMul: 0, staminaMul: 0, contactMul: 0 };
    computeStrikeDamage({ def: STRIKES.cross, region: 'head', powerAttr: 100, defenseAttr: 50, rangeMul: 1, blockReduction: 0, staminaMul: 1, contactMul: 1 }, out);
    expect(out.attributeMul).toBeCloseTo(1.25, 6);
    expect(out.damage).toBeCloseTo(9 * 1.25 * (1.15 - 0.15), 6);
    computeStrikeDamage({ def: STRIKES.cross, region: 'head', powerAttr: 100, defenseAttr: 0, rangeMul: 1, blockReduction: 0, staminaMul: 1, contactMul: 99 }, out);
    expect(out.damage).toBeLessThanOrEqual(9 * 1.6);
  });

  it('range modifier: optimal 1.0, too close 0.75, overextended 0.65, no contact 0', () => {
    expect(rangeModifier(STRIKES.jab, 1.0, 0.1)).toBe(1);
    expect(rangeModifier(STRIKES.jab, 0.5, 0.1)).toBe(0.75);
    expect(rangeModifier(STRIKES.jab, 1.1, 0.02)).toBe(0.65);
    expect(rangeModifier(STRIKES.jab, 1.1, 0)).toBe(0);
  });
});

describe('combat loop', () => {
  it('a jab thrown in range lands on the head and damages the head pool only', () => {
    const t = setup(1.2);
    t.throwStrike(t.a, 'jab');
    t.step(40);
    const h = hits(t.events);
    expect(h.length).toBe(1);
    expect(h[0].region).toBe('head');
    expect(t.b.health.head).toBeLessThan(100);
    expect(t.b.health.body).toBe(100);
    expect(t.b.health.legL + t.b.health.legR).toBe(200);
  });

  it('a jab from 2.5 m misses but still costs stamina', () => {
    const t = setup(2.5);
    t.throwStrike(t.a, 'jab');
    t.step(2);
    expect(t.a.stamina.value).toBeLessThan(100);
    t.step(40);
    expect(hits(t.events).length).toBe(0);
    expect(t.events.some((e) => e.type === 'miss')).toBe(true);
    expect(t.b.health.head).toBe(100);
  });

  it('high guard reduces head damage by 65% but does not protect the legs', () => {
    const open = setup(1.2);
    open.throwStrike(open.a, 'cross');
    open.step(40);
    const guarded = setup(1.2);
    guarded.b.commands.guard = 'high';
    guarded.step(10); // raise guard
    guarded.b.commands.guard = 'high';
    guarded.throwStrike(guarded.a, 'cross');
    for (let i = 0; i < 40; i++) {
      guarded.b.commands.guard = 'high';
      guarded.step();
    }
    const dOpen = 100 - open.b.health.head;
    const dGuard = 100 - guarded.b.health.head;
    expect(dOpen).toBeGreaterThan(0);
    expect(dGuard / dOpen).toBeCloseTo(0.35, 2);
    expect(guarded.a.stats.blocked).toBe(1);

    const legs = setup(1.1);
    for (let i = 0; i < 10; i++) {
      legs.b.commands.guard = 'high';
      legs.step();
    }
    legs.throwStrike(legs.a, 'lowKick');
    for (let i = 0; i < 60; i++) {
      legs.b.commands.guard = 'high';
      legs.step();
    }
    const h = hits(legs.events);
    expect(h.length).toBe(1);
    expect(h[0].blocked).toBe(false);
    expect(h[0].region === 'legL' || h[0].region === 'legR').toBe(true);
  });

  it('body guard reduces body damage by 60%', () => {
    const open = setup(1.3);
    open.throwStrike(open.a, 'frontKick');
    open.step(60);
    const g = setup(1.3);
    for (let i = 0; i < 70; i++) {
      g.b.commands.guard = 'body';
      if (i === 10) g.throwStrike(g.a, 'frontKick');
      g.step();
    }
    const ratio = (100 - g.b.health.body) / (100 - open.b.health.body);
    expect(ratio).toBeCloseTo(0.4, 2);
  });

  it('a timed slip makes a cross miss, costs 5 stamina and opens a counter window', () => {
    const t = setup(1.2);
    t.throwStrike(t.a, 'cross');
    t.step(4);
    t.b.commands.dodge = true;
    t.b.commands.dodgeDir = 'left';
    t.step(1);
    expect(t.b.stamina.value).toBeCloseTo(100 - 5, 0);
    t.step(40);
    expect(hits(t.events).length).toBe(0);
    expect(t.events.some((e) => e.type === 'evaded')).toBe(true);
    expect(t.b.defense.counterUntil).toBeGreaterThan(0);
  });

  it('a dodge taken far too early does not avoid the strike', () => {
    const t = setup(1.2);
    t.b.commands.dodge = true;
    t.b.commands.dodgeDir = 'left';
    t.step(25); // dodge finished
    t.throwStrike(t.a, 'cross');
    t.step(40);
    expect(hits(t.events).length).toBe(1);
  });

  it('dodge has a cooldown', () => {
    const t = setup(3);
    t.b.commands.dodge = true;
    t.step(1);
    const total = t.b.defense.dodgeTotal;
    t.step(Math.ceil(total / DT) + 1);
    t.b.commands.dodge = true;
    t.step(1);
    expect(t.b.defense.dodging).toBe(false); // still cooling down
  });

  it('a hit during the opponent startup interrupts their strike and counts as a counter', () => {
    const t = setup(1.1);
    t.throwStrike(t.b, 'headKick'); // slow startup (340 ms)
    t.step(2);
    t.throwStrike(t.a, 'jab');
    t.step(30);
    const h = hits(t.events).filter((e) => e.attacker === t.a);
    expect(h.length).toBe(1);
    expect(h[0].counter).toBe(true);
    expect(t.events.some((e) => e.type === 'interrupted')).toBe(true);
    expect(hits(t.events).filter((e) => e.attacker === t.b).length).toBe(0);
  });

  it('a whiffed head kick leaves a long opening (extended recovery, no cancel)', () => {
    const t = setup(3);
    t.throwStrike(t.a, 'headKick');
    t.step(2);
    const s = t.a.strike;
    const expected = s.timing.startup + s.timing.active + s.timing.recovery * 1.35;
    let frames = 2;
    while (t.a.strike.busy && frames < 200) {
      t.throwStrike(t.a, 'jab'); // mashing must not cancel the whiff
      t.step();
      frames++;
    }
    expect(frames * DT).toBeGreaterThan(expected - 0.03);
  });

  it('input buffer: a strike pressed 100 ms before recovery can cancel is still executed', () => {
    const t = setup(3);
    t.throwStrike(t.a, 'jab');
    t.step(1);
    // Jab ends active at ~0.14+0.09 s; press during active, < 150 ms before the cancel point.
    t.step(12);
    t.throwStrike(t.a, 'cross');
    t.step(30);
    expect(t.events.filter((e) => e.type === 'strikeStart').map((e) => e.strike!.id)).toEqual(['jab', 'cross']);
  });

  it('attacks freeze facing (no homing) while committed', () => {
    const t = setup(1.2);
    t.throwStrike(t.a, 'jab');
    t.step(1);
    const yaw = t.a.movement.yaw;
    t.b.intent.x = 0;
    t.b.intent.z = 1; // defender walks sideways
    t.step(10);
    expect(t.a.movement.yaw).toBeCloseTo(yaw, 6);
  });
});

describe('stamina', () => {
  it('recovers at 8/s standing, pauses 500 ms after expensive actions', () => {
    const s = new StaminaState(75, 75);
    s.value = 50;
    s.spend(9, 0);
    s.step(0.4, 0.4, 'standing');
    expect(s.value).toBe(41);
    s.step(1, 1.4, 'standing');
    expect(s.value).toBeCloseTo(49, 6);
  });

  it('has low-stamina effects but never disables control', () => {
    const s = new StaminaState();
    s.value = 5;
    s.step(0, 0, 'attacking');
    expect(s.effects.accelMul).toBeGreaterThan(0.5);
    expect(s.effects.strikeTimingMul).toBeLessThan(1.5);
    expect(s.effects.damageMul).toBe(0.7);
  });

  it('jab spam drains the attacker faster than the blocking defender', () => {
    const t = setup(1.1);
    for (let i = 0; i < 600; i++) {
      t.b.commands.guard = 'high';
      if (i % 20 === 0) t.throwStrike(t.a, 'jab');
      t.step();
    }
    expect(t.a.stamina.value).toBeLessThan(t.b.stamina.value);
    expect(t.b.stamina.value).toBeGreaterThan(40);
  });
});

describe('every strike', () => {
  const RANGES: Record<StrikeId, [number, string[]]> = {
    jab: [1.15, ['head']], cross: [1.15, ['head']], leadHook: [0.85, ['head']], rearHook: [0.85, ['head']],
    leadUppercut: [0.75, ['head']], rearUppercut: [0.75, ['head']], frontKick: [1.35, ['body']],
    lowKick: [1.1, ['legL', 'legR']], bodyKick: [1.1, ['body']], headKick: [1.1, ['head']],
    knee: [0.75, ['body']], elbow: [0.75, ['head']],
  };
  for (const [id, [dist, regions]] of Object.entries(RANGES) as [StrikeId, [number, string[]]][]) {
    it(`${id} lands on ${regions.join('/')} at ${dist} m and misses at 2.6 m`, () => {
      const t = setup(dist);
      t.throwStrike(t.a, id);
      t.step(90);
      const h = hits(t.events);
      expect(h.length).toBe(1);
      expect(regions).toContain(h[0].region);
      expect(h[0].damage).toBeGreaterThan(STRIKES[id].damage * 0.5);
      const far = setup(2.6);
      far.throwStrike(far.a, id);
      far.step(90);
      expect(hits(far.events).length).toBe(0);
    });
  }

  it('body-modifier punches hit the body', () => {
    const t = setup(1.15);
    t.throwStrike(t.a, 'cross', true);
    t.step(60);
    expect(hits(t.events)[0].region).toBe('body');
  });
});
