import { describe, expect, it } from 'vitest';
import { FIXED_STEP, GameLoop } from '../src/core/GameLoop';

function drive(frameMs: number, frames: number) {
  let updates = 0;
  const alphas: number[] = [];
  const loop = new GameLoop(() => updates++, (a) => alphas.push(a));
  let t = 1000;
  loop.tick(t);
  for (let i = 0; i < frames; i++) {
    t += frameMs;
    loop.tick(t);
  }
  return { updates, alphas, loop };
}

describe('GameLoop fixed timestep', () => {
  it('runs 60 simulation steps per second at 144 Hz rendering', () => {
    const { updates, alphas } = drive(1000 / 144, 144);
    expect(updates).toBeGreaterThanOrEqual(59);
    expect(updates).toBeLessThanOrEqual(60);
    expect(alphas.slice(1).every((a) => a >= 0 && a < 1)).toBe(true);
  });

  it('runs 60 simulation steps per second at 30 Hz rendering', () => {
    const { updates } = drive(1000 / 30, 30);
    expect(updates).toBeGreaterThanOrEqual(59);
    expect(updates).toBeLessThanOrEqual(60);
  });

  it('clamps huge frame gaps (tab switch) instead of spiralling', () => {
    let updates = 0;
    const loop = new GameLoop(() => updates++, () => {});
    loop.tick(0);
    loop.tick(10_000);
    expect(updates).toBeLessThanOrEqual(6);
    expect(loop.droppedSteps).toBeGreaterThan(0);
  });

  it('uses a 1/60 s step', () => {
    expect(FIXED_STEP).toBeCloseTo(1 / 60, 10);
  });
});
