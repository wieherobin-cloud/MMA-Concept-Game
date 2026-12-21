import type { Limb, StrikeId, StrikeLevel, Zone } from './CombatTypes';

/** Fighter-local point: [x (+ = fighter's left), y (height, m, for a 1.0 height scale), z (+ = forward)]. */
export type LocalPoint = readonly [number, number, number];

export interface StrikeDef {
  id: StrikeId;
  name: string;
  kind: 'punch' | 'kick';
  /** Striking limb; the animation extends this limb along the path below. */
  limb: Limb;
  /** Path shape, used by the animation to choose a pose family. */
  path: 'straight' | 'hook' | 'uppercut' | 'kick';
  /** Phase durations in seconds at full stamina (scaled by attribute speed and fatigue). */
  startup: number;
  active: number;
  recovery: number;
  /**
   * Hit-sphere centre travels linearly from `from` to `to` during the active phase
   * (fighter-local, head-level). Body-level punches add `bodyDrop` to y.
   */
  from: LocalPoint;
  to: LocalPoint;
  hitRadius: number;
  /** Zone the strike targets at head level; body-level punches target 'body'. */
  zone: Zone;
  /** Whether the body-level modifier applies (punches except the uppercut). */
  canTargetBody: boolean;
  /** Added to y for body-level punches (negative). */
  bodyDrop: number;
  /** Base health damage before attribute / defence / fatigue / block modifiers. */
  damage: number;
  /** Stamina cost to throw (before attribute modifier). */
  staminaCost: number;
  /** Defender hitstun / blockstun in seconds. */
  hitstun: number;
  blockstun: number;
  /** Movement speed multiplier while throwing. */
  moveSpeedMul: number;
  /**
   * Last part of recovery (s) during which a buffered next strike may start early
   * (combo cancel). 0 = no cancel.
   */
  cancelWindow: number;
}

/**
 * Initial tuning. Reach (`to` z) is measured from the fighter's centre; two fighters at
 * the 0.68 m minimum separation are well inside punch range, the striker's preferred
 * range (1.8 m) is just outside a jab and inside a kick when stepping in.
 * Head height ≈ 1.68 m, torso ≈ 1.0–1.45 m, legs 0.05–0.85 m.
 */
export const STRIKES: Record<StrikeId, StrikeDef> = {
  jab: {
    id: 'jab', name: 'Jab', kind: 'punch', limb: 'handL', path: 'straight',
    startup: 0.1, active: 0.06, recovery: 0.18,
    from: [0.14, 1.5, 0.45], to: [0.08, 1.6, 1.05], hitRadius: 0.09,
    zone: 'head', canTargetBody: true, bodyDrop: -0.38,
    damage: 4, staminaCost: 2.5, hitstun: 0.18, blockstun: 0.12, moveSpeedMul: 0.7, cancelWindow: 0.1,
  },
  cross: {
    id: 'cross', name: 'Cross', kind: 'punch', limb: 'handR', path: 'straight',
    startup: 0.14, active: 0.06, recovery: 0.24,
    from: [-0.14, 1.5, 0.4], to: [0.0, 1.6, 1.1], hitRadius: 0.09,
    zone: 'head', canTargetBody: true, bodyDrop: -0.38,
    damage: 8, staminaCost: 4.5, hitstun: 0.25, blockstun: 0.16, moveSpeedMul: 0.55, cancelWindow: 0.12,
  },
  leadHook: {
    id: 'leadHook', name: 'Lead hook', kind: 'punch', limb: 'handL', path: 'hook',
    startup: 0.16, active: 0.07, recovery: 0.28,
    from: [0.5, 1.58, 0.55], to: [-0.05, 1.6, 0.85], hitRadius: 0.1,
    zone: 'head', canTargetBody: true, bodyDrop: -0.4,
    damage: 10, staminaCost: 5.5, hitstun: 0.3, blockstun: 0.18, moveSpeedMul: 0.45, cancelWindow: 0.12,
  },
  rearHook: {
    id: 'rearHook', name: 'Rear hook', kind: 'punch', limb: 'handR', path: 'hook',
    startup: 0.19, active: 0.07, recovery: 0.32,
    from: [-0.5, 1.58, 0.5], to: [0.05, 1.6, 0.85], hitRadius: 0.1,
    zone: 'head', canTargetBody: true, bodyDrop: -0.4,
    damage: 12, staminaCost: 6.5, hitstun: 0.32, blockstun: 0.2, moveSpeedMul: 0.4, cancelWindow: 0.1,
  },
  uppercut: {
    id: 'uppercut', name: 'Uppercut', kind: 'punch', limb: 'handR', path: 'uppercut',
    startup: 0.17, active: 0.07, recovery: 0.3,
    from: [-0.06, 1.15, 0.55], to: [0.0, 1.62, 0.78], hitRadius: 0.1,
    zone: 'head', canTargetBody: false, bodyDrop: 0,
    damage: 11, staminaCost: 6, hitstun: 0.32, blockstun: 0.2, moveSpeedMul: 0.4, cancelWindow: 0.1,
  },
  legKick: {
    id: 'legKick', name: 'Leg kick', kind: 'kick', limb: 'footR', path: 'kick',
    startup: 0.24, active: 0.08, recovery: 0.34,
    from: [-0.55, 0.42, 0.55], to: [0.15, 0.45, 1.05], hitRadius: 0.11,
    zone: 'legs', canTargetBody: false, bodyDrop: 0,
    damage: 7, staminaCost: 8, hitstun: 0.28, blockstun: 0.18, moveSpeedMul: 0.25, cancelWindow: 0,
  },
  bodyKick: {
    id: 'bodyKick', name: 'Body kick', kind: 'kick', limb: 'footR', path: 'kick',
    startup: 0.3, active: 0.08, recovery: 0.4,
    from: [-0.6, 1.05, 0.6], to: [0.1, 1.15, 1.15], hitRadius: 0.12,
    zone: 'body', canTargetBody: false, bodyDrop: 0,
    damage: 13, staminaCost: 11, hitstun: 0.36, blockstun: 0.24, moveSpeedMul: 0.2, cancelWindow: 0,
  },
  headKick: {
    id: 'headKick', name: 'Head kick', kind: 'kick', limb: 'footR', path: 'kick',
    startup: 0.38, active: 0.08, recovery: 0.48,
    from: [-0.6, 1.45, 0.6], to: [0.1, 1.65, 1.2], hitRadius: 0.12,
    zone: 'head', canTargetBody: false, bodyDrop: 0,
    damage: 20, staminaCost: 14, hitstun: 0.45, blockstun: 0.3, moveSpeedMul: 0.15, cancelWindow: 0,
  },
};

/** Total strike duration at a given time scale. */
export function strikeDuration(def: StrikeDef, timeScale = 1): number {
  return (def.startup + def.active + def.recovery) * timeScale;
}

/** Effective level of a strike given the body-level modifier. */
export function strikeLevel(def: StrikeDef, bodyLevel: boolean): StrikeLevel {
  return bodyLevel && def.canTargetBody ? 'body' : 'head';
}

/** Default key bindings (KeyboardEvent.code). Player = red corner. */
export const PLAYER_STRIKE_KEYS: Readonly<Record<string, StrikeId>> = {
  KeyJ: 'jab',
  KeyK: 'cross',
  KeyU: 'leadHook',
  KeyI: 'rearHook',
  KeyO: 'uppercut',
  KeyN: 'legKick',
  KeyM: 'bodyKick',
  KeyL: 'headKick',
};
export const PLAYER_BLOCK_KEY = 'Space';
export const PLAYER_BODY_LEVEL_KEY = 'KeyQ';

/** Debug opponent (blue) bindings on the numpad, until the AI arrives in Phase 4. */
export const DEBUG_STRIKE_KEYS: Readonly<Record<string, StrikeId>> = {
  Numpad1: 'jab',
  Numpad2: 'cross',
  Numpad4: 'leadHook',
  Numpad5: 'rearHook',
  Numpad6: 'uppercut',
  Numpad7: 'legKick',
  Numpad8: 'bodyKick',
  Numpad9: 'headKick',
};
export const DEBUG_BLOCK_KEY = 'Numpad0';
export const DEBUG_BODY_LEVEL_KEY = 'NumpadDecimal';
