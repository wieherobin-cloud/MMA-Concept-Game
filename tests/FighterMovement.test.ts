import { describe, expect, it } from 'vitest';
import {
  FighterMovement,
  MOVE_TUNING,
  OctagonBounds,
  separateFighters,
  separateFightersInBounds,
} from '../src/fighter/FighterMovement';
import { ARCHETYPES, attributeTotal } from '../src/fighter/FighterAttributes';

const DT = 1 / 60;
const fwd = (m: FighterMovement) => ({ x: Math.sin(m.yaw), z: Math.cos(m.yaw), fast: false });

function run(m: FighterMovement, steps: number, intent: { x: number; z: number; fast: boolean }, tx = 0, tz = 100) {
  for (let i = 0; i < steps; i++) m.step(DT, intent, tx, tz);
}

describe('FighterMovement', () => {
  it('accelerates at 8 m/s² to 2.0 m/s forward (≈0.25 s), not instantly', () => {
    const m = new FighterMovement();
    m.reset(0, 0, 0);
    run(m, 1, fwd(m));
    expect(m.speed).toBeCloseTo(8 * DT, 5);
    run(m, 30, fwd(m));
    expect(m.speed).toBeCloseTo(MOVE_TUNING.forwardSpeed, 5);
  });

  it('uses direction-dependent top speeds', () => {
    const back = new FighterMovement();
    back.reset(0, 0, 0);
    run(back, 60, { x: 0, z: -1, fast: false });
    expect(back.speed).toBeCloseTo(1.7, 5);
    expect(back.localForwardSpeed).toBeCloseTo(-1.7, 5);

    const lat = new FighterMovement();
    lat.reset(0, 0, 0);
    run(lat, 60, { x: 1, z: 0, fast: false });
    expect(lat.speed).toBeCloseTo(1.8, 3);

    const fast = new FighterMovement();
    fast.reset(0, 0, 0);
    run(fast, 60, { x: 0, z: 1, fast: true });
    expect(fast.speed).toBeCloseTo(3.2, 5);
  });

  it('decelerates at 10 m/s² when input is released', () => {
    const m = new FighterMovement();
    m.reset(0, 0, 0);
    run(m, 60, fwd(m));
    run(m, 1, { x: 0, z: 0, fast: false });
    expect(m.speed).toBeCloseTo(2 - 10 * DT, 5);
    run(m, 20, { x: 0, z: 0, fast: false });
    expect(m.speed).toBe(0);
  });

  it('turns towards the opponent at no more than 360°/s', () => {
    const m = new FighterMovement();
    m.reset(0, 0, 0); // facing +Z, target behind at -Z
    m.step(DT, { x: 0, z: 0, fast: false }, 0, -5);
    expect(Math.abs(m.yaw)).toBeCloseTo(MOVE_TUNING.maxTurnRate * DT, 6);
    for (let i = 0; i < 40; i++) m.step(DT, { x: 0, z: 0, fast: false }, 0, -5);
    expect(Math.abs(Math.abs(m.yaw) - Math.PI)).toBeLessThan(1e-6);
  });

  it('applies speed modifiers (leg damage / stamina hooks)', () => {
    const m = new FighterMovement();
    m.reset(0, 0, 0);
    for (let i = 0; i < 60; i++) m.step(DT, fwd(m), 0, 100, { speedMul: 0.8, accelMul: 1, canRotate: true });
    expect(m.speed).toBeCloseTo(1.6, 5);
  });

  it('keeps fighters inside the octagon and apart from each other', () => {
    const bounds = new OctagonBounds(4.6);
    const a = new FighterMovement();
    const b = new FighterMovement();
    a.reset(0, 0, 0);
    b.reset(0.1, 0, 0);
    separateFighters(a, b);
    expect(Math.hypot(b.x - a.x, b.z - a.z)).toBeCloseTo(MOVE_TUNING.bodyRadius * 2, 6);
    for (let i = 0; i < 600; i++) {
      a.step(DT, { x: 1, z: 0.3, fast: true }, b.x, b.z);
      bounds.constrain(a);
    }
    expect(bounds.distanceToFence(a.x, a.z)).toBeGreaterThanOrEqual(MOVE_TUNING.bodyRadius - 1e-9);
  });

  it('keeps the minimum separation when both fighters are pinned against the fence', () => {
    const bounds = new OctagonBounds(4.6);
    const minDist = MOVE_TUNING.bodyRadius * 2;
    const limit = bounds.inradius - MOVE_TUNING.bodyRadius;
    // Coincident on the flat +X edge: the separation axis (+X) points straight out of the cage.
    const a = new FighterMovement();
    const b = new FighterMovement();
    a.reset(limit, 0, 0);
    b.reset(limit, 0, 0);
    separateFightersInBounds(a, b, bounds);
    expect(Math.hypot(b.x - a.x, b.z - a.z)).toBeGreaterThanOrEqual(minDist - 1e-9);
    expect(bounds.distanceToFence(a.x, a.z)).toBeGreaterThanOrEqual(MOVE_TUNING.bodyRadius - 1e-9);
    expect(bounds.distanceToFence(b.x, b.z)).toBeGreaterThanOrEqual(MOVE_TUNING.bodyRadius - 1e-9);
    // Overlapping with one of them nearer the fence, axis pointing outward.
    a.reset(limit - 0.2, 0.05, 0);
    b.reset(limit - 0.05, 0.05, 0);
    separateFightersInBounds(a, b, bounds);
    expect(Math.hypot(b.x - a.x, b.z - a.z)).toBeGreaterThanOrEqual(minDist - 1e-9);
    expect(bounds.distanceToFence(b.x, b.z)).toBeGreaterThanOrEqual(MOVE_TUNING.bodyRadius - 1e-9);
  });
});

describe('Fighter attributes', () => {
  it('defines three archetypes with distinct preferred ranges', () => {
    expect(ARCHETYPES.striker.preferredRange).toBe(1.8);
    expect(ARCHETYPES.wrestler.preferredRange).toBe(1.2);
    expect(ARCHETYPES.bjj.preferredRange).toBe(1.5);
  });

  it('keeps attribute budgets within ~12% of each other', () => {
    const totals = Object.values(ARCHETYPES).map((d) => attributeTotal(d.attributes));
    expect(Math.max(...totals) / Math.min(...totals)).toBeLessThan(1.12);
  });
});
