import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import type * as THREE from 'three';
import { PerformanceMonitor } from '../src/ui/PerformanceMonitor';

// Minimal DOM stand-in: the tests run in the node environment.
function fakeElement(): Record<string, unknown> {
  return { className: '', textContent: '', style: {}, append: () => undefined, remove: () => undefined };
}

const renderer = {
  info: { render: { calls: 0, triangles: 0 }, memory: { geometries: 0, textures: 0 } },
} as unknown as THREE.WebGLRenderer;

let saved: unknown;
beforeEach(() => {
  saved = (globalThis as Record<string, unknown>).document;
  (globalThis as Record<string, unknown>).document = { createElement: fakeElement };
});
afterEach(() => {
  (globalThis as Record<string, unknown>).document = saved;
});

function monitor(): PerformanceMonitor {
  return new PerformanceMonitor(fakeElement() as unknown as HTMLElement, false);
}

/** Feed frames of `ms` for `seconds` starting at `now`; returns the time after the last frame. */
function feed(m: PerformanceMonitor, now: number, ms: number, seconds: number, cpuMs = 1, logicMs = 0.5): number {
  const n = Math.round((seconds * 1000) / ms);
  for (let i = 0; i < n; i++) {
    m.frame(now, cpuMs, logicMs, renderer);
    now += ms;
  }
  return now;
}

describe('PerformanceMonitor', () => {
  it('averages CPU timings over the frames recorded so far', () => {
    const m = monitor();
    // 17 frames of 16 ms: the panel updates once (at 256 ms), well before the 60-slot ring fills.
    feed(m, 0, 16, 0.272, 12, 3);
    expect(m.stats.cpuMs).toBeCloseTo(12, 5);
    expect(m.stats.logicMs).toBeCloseTo(3, 5);
  });

  it('does not count the pause before resetWindow() as a frame', () => {
    const m = monitor();
    let now = feed(m, 0, 16, 2);
    m.resetWindow();
    now += 60000; // long pause (loading screen)
    feed(m, now, 16, 2);
    expect(m.stats.avgFps).toBeCloseTo(62.5, 1);
    expect(m.stats.p99FrameMs).toBeCloseTo(16, 3);
    expect(m.stats.minFps).toBeGreaterThan(55);
  });

  it('takes Avg FPS over the last 10 s at any frame rate', () => {
    const m = monitor();
    // 20 s at 30 FPS, then 5 s at 120 FPS: the last 10 s hold 600 frames at 120 FPS and
    // 150 frames at 30 FPS, so the 10 s average is 750 / 10 = 75 FPS. (The last 600 frames
    // alone would read 120 FPS.)
    let now = feed(m, 0, 1000 / 30, 20);
    now = feed(m, now, 1000 / 120, 5.0);
    m.frame(now, 1, 0.5, renderer);
    expect(m.stats.avgFps).toBeGreaterThan(70);
    expect(m.stats.avgFps).toBeLessThan(80);
  });
});
