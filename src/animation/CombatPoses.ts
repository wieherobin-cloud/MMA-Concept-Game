/**
 * Key poses for strikes, guards, dodges and hit reactions on the procedural rig.
 *
 * Each entry sets one bone rotation channel (or the hips position offset) either to an
 * absolute value ('abs', replacing the stance value) or adds a delta ('add').
 * Values are radians (metres for hips position). See AnimationController for axis conventions.
 */
import type { StrikeId } from '../combat/StrikeSystem';
import type { BoneName } from '../fighter/FighterModel';

export type Axis = 'x' | 'y' | 'z';
export type PoseEntry = [BoneName | 'hipsPos', Axis, number, 'abs' | 'add'];

export interface StrikePose {
  /** Optional chamber pose reached at CHAMBER_POINT of startup (kicks, uppercuts). */
  chamber?: PoseEntry[];
  extend: PoseEntry[];
}

export const CHAMBER_POINT = 0.55;

export const STRIKE_POSES: Record<StrikeId, StrikePose> = {
  jab: {
    extend: [
      ['upperArmL', 'x', -1.72, 'abs'], ['upperArmL', 'y', 0.6, 'abs'], ['upperArmL', 'z', -0.05, 'abs'],
      ['foreArmL', 'x', -0.12, 'abs'], ['handL', 'x', 0, 'abs'],
      ['chest', 'y', -0.12, 'add'], ['spine', 'x', 0.05, 'add'], ['head', 'y', 0.05, 'add'],
    ],
  },
  cross: {
    extend: [
      ['upperArmR', 'x', -1.72, 'abs'], ['upperArmR', 'y', 0.35, 'abs'], ['upperArmR', 'z', 0.05, 'abs'],
      ['foreArmR', 'x', -0.1, 'abs'], ['handR', 'x', 0, 'abs'],
      ['hips', 'y', 0.35, 'add'], ['spine', 'y', 0.2, 'add'], ['chest', 'y', 0.4, 'add'], ['spine', 'x', 0.08, 'add'],
      ['neck', 'y', -0.45, 'add'], ['head', 'y', -0.3, 'add'],
      ['upperArmL', 'x', 0.25, 'add'], ['foreArmL', 'x', -0.4, 'add'],
      ['thighR', 'y', 0.25, 'add'], ['footR', 'x', -0.25, 'add'],
    ],
  },
  leadHook: {
    chamber: [['upperArmL', 'z', 0.6, 'abs'], ['foreArmL', 'x', -2.0, 'abs'], ['hips', 'y', 0.12, 'add'], ['chest', 'y', 0.1, 'add']],
    extend: [
      ['upperArmL', 'x', -0.1, 'abs'], ['upperArmL', 'y', 0.55, 'abs'], ['upperArmL', 'z', 1.45, 'abs'],
      ['foreArmL', 'x', -1.65, 'abs'],
      ['hips', 'y', -0.25, 'add'], ['chest', 'y', -0.25, 'add'], ['neck', 'y', 0.25, 'add'],
      ['hipsPos', 'y', -0.02, 'add'], ['footL', 'y', -0.3, 'add'],
    ],
  },
  rearHook: {
    chamber: [['upperArmR', 'z', -0.6, 'abs'], ['foreArmR', 'x', -2.0, 'abs'], ['hips', 'y', -0.1, 'add']],
    extend: [
      ['upperArmR', 'x', -0.1, 'abs'], ['upperArmR', 'y', 0.2, 'abs'], ['upperArmR', 'z', -1.45, 'abs'],
      ['foreArmR', 'x', -1.65, 'abs'],
      ['hips', 'y', 0.5, 'add'], ['spine', 'y', 0.15, 'add'], ['chest', 'y', 0.35, 'add'],
      ['neck', 'y', -0.5, 'add'], ['head', 'y', -0.2, 'add'],
      ['upperArmL', 'x', 0.2, 'add'], ['thighR', 'y', 0.3, 'add'], ['footR', 'x', -0.3, 'add'],
    ],
  },
  leadUppercut: {
    chamber: [['upperArmL', 'x', -0.25, 'abs'], ['foreArmL', 'x', -2.2, 'abs'], ['hipsPos', 'y', -0.06, 'add'], ['spine', 'z', -0.12, 'add']],
    extend: [
      ['upperArmL', 'x', -1.15, 'abs'], ['upperArmL', 'y', 0.55, 'abs'], ['upperArmL', 'z', -0.1, 'abs'],
      ['foreArmL', 'x', -1.5, 'abs'],
      ['hipsPos', 'y', 0.01, 'add'], ['chest', 'y', -0.15, 'add'], ['spine', 'x', 0.05, 'add'],
    ],
  },
  rearUppercut: {
    chamber: [['upperArmR', 'x', -0.25, 'abs'], ['foreArmR', 'x', -2.2, 'abs'], ['hipsPos', 'y', -0.07, 'add'], ['spine', 'z', 0.12, 'add']],
    extend: [
      ['upperArmR', 'x', -1.15, 'abs'], ['upperArmR', 'y', 0.6, 'abs'], ['upperArmR', 'z', 0.12, 'abs'],
      ['foreArmR', 'x', -1.5, 'abs'],
      ['hips', 'y', 0.4, 'add'], ['chest', 'y', 0.35, 'add'], ['neck', 'y', -0.45, 'add'],
      ['hipsPos', 'y', 0.01, 'add'], ['upperArmL', 'x', 0.2, 'add'],
    ],
  },
  frontKick: {
    chamber: [
      ['thighL', 'x', -1.55, 'abs'], ['thighL', 'y', 0.5, 'abs'], ['shinL', 'x', 1.7, 'abs'], ['footL', 'x', -0.3, 'abs'],
      ['spine', 'x', -0.12, 'add'],
    ],
    extend: [
      ['thighL', 'x', -1.45, 'abs'], ['thighL', 'y', 0.5, 'abs'], ['thighL', 'z', 0.0, 'abs'],
      ['shinL', 'x', 0.12, 'abs'], ['footL', 'x', -0.5, 'abs'],
      ['spine', 'x', -0.28, 'add'], ['chest', 'x', -0.08, 'add'], ['head', 'x', 0.25, 'add'],
      ['upperArmL', 'x', 0.25, 'add'], ['upperArmR', 'x', 0.2, 'add'],
    ],
  },
  lowKick: {
    chamber: [
      ['thighR', 'x', -0.7, 'abs'], ['thighR', 'z', -0.45, 'abs'], ['shinR', 'x', 1.3, 'abs'],
      ['hips', 'y', 0.5, 'add'],
    ],
    extend: [
      ['thighR', 'x', -0.75, 'abs'], ['thighR', 'y', 0.2, 'abs'], ['thighR', 'z', -0.25, 'abs'],
      ['shinR', 'x', 0.25, 'abs'], ['footR', 'x', -0.2, 'abs'],
      ['hips', 'y', 1.0, 'add'], ['spine', 'y', -0.35, 'add'], ['chest', 'y', -0.2, 'add'], ['spine', 'z', -0.15, 'add'],
      ['neck', 'y', -0.3, 'add'], ['upperArmR', 'x', 0.7, 'add'], ['footL', 'y', 0.5, 'add'],
    ],
  },
  bodyKick: {
    chamber: [
      ['thighR', 'x', -0.9, 'abs'], ['thighR', 'z', -0.8, 'abs'], ['shinR', 'x', 1.6, 'abs'],
      ['hips', 'y', 0.6, 'add'], ['spine', 'z', -0.15, 'add'],
    ],
    extend: [
      ['thighR', 'x', -0.45, 'abs'], ['thighR', 'y', 0.15, 'abs'], ['thighR', 'z', -1.72, 'abs'],
      ['shinR', 'x', 0.2, 'abs'], ['footR', 'x', -0.3, 'abs'],
      ['hips', 'y', 1.25, 'add'], ['spine', 'y', -0.4, 'add'], ['chest', 'y', -0.25, 'add'], ['spine', 'z', -0.4, 'add'],
      ['neck', 'y', -0.4, 'add'], ['neck', 'z', 0.3, 'add'], ['upperArmR', 'x', 0.9, 'add'], ['footL', 'y', 0.7, 'add'],
    ],
  },
  headKick: {
    chamber: [
      ['thighR', 'x', -1.0, 'abs'], ['thighR', 'z', -1.1, 'abs'], ['shinR', 'x', 1.8, 'abs'],
      ['hips', 'y', 0.7, 'add'], ['spine', 'z', -0.25, 'add'],
    ],
    extend: [
      ['thighR', 'x', -0.55, 'abs'], ['thighR', 'y', 0.15, 'abs'], ['thighR', 'z', -2.4, 'abs'],
      ['shinR', 'x', 0.15, 'abs'], ['footR', 'x', -0.3, 'abs'],
      ['hips', 'y', 1.35, 'add'], ['spine', 'y', -0.45, 'add'], ['chest', 'y', -0.25, 'add'], ['spine', 'z', -0.6, 'add'],
      ['neck', 'y', -0.4, 'add'], ['neck', 'z', 0.5, 'add'], ['upperArmR', 'x', 1.0, 'add'], ['footL', 'y', 0.8, 'add'],
      ['hipsPos', 'y', 0.02, 'add'],
    ],
  },
  knee: {
    chamber: [['thighR', 'x', -0.6, 'abs'], ['shinR', 'x', 1.8, 'abs'], ['upperArmL', 'x', -1.2, 'abs'], ['upperArmR', 'x', -1.2, 'abs']],
    extend: [
      ['thighR', 'x', -1.65, 'abs'], ['thighR', 'y', 0.35, 'abs'], ['thighR', 'z', 0, 'abs'], ['shinR', 'x', 2.0, 'abs'],
      ['footR', 'x', -0.5, 'abs'],
      ['hips', 'y', 0.35, 'add'], ['spine', 'x', 0.2, 'add'], ['hipsPos', 'z', 0.08, 'add'], ['hipsPos', 'y', 0.03, 'add'],
      ['upperArmL', 'x', -1.35, 'abs'], ['upperArmL', 'y', 0.5, 'abs'], ['foreArmL', 'x', -1.4, 'abs'],
      ['upperArmR', 'x', -1.35, 'abs'], ['upperArmR', 'y', 0.6, 'abs'], ['foreArmR', 'x', -1.4, 'abs'],
    ],
  },
  elbow: {
    chamber: [['upperArmR', 'z', -0.8, 'abs'], ['foreArmR', 'x', -2.6, 'abs'], ['hips', 'y', -0.1, 'add']],
    extend: [
      ['upperArmR', 'x', -0.25, 'abs'], ['upperArmR', 'y', 0.5, 'abs'], ['upperArmR', 'z', -1.6, 'abs'],
      ['foreArmR', 'x', -2.65, 'abs'],
      ['hips', 'y', 0.4, 'add'], ['chest', 'y', 0.45, 'add'], ['neck', 'y', -0.5, 'add'], ['spine', 'x', 0.1, 'add'],
    ],
  },
};

export const GUARD_POSES: Record<'high' | 'body', PoseEntry[]> = {
  high: [
    ['upperArmL', 'x', -0.85, 'abs'], ['upperArmL', 'y', 0.3, 'abs'], ['upperArmL', 'z', -0.35, 'abs'], ['foreArmL', 'x', -2.55, 'abs'],
    ['upperArmR', 'x', -0.85, 'abs'], ['upperArmR', 'y', 0.45, 'abs'], ['upperArmR', 'z', 0.4, 'abs'], ['foreArmR', 'x', -2.6, 'abs'],
    ['handL', 'x', 0.3, 'abs'], ['handR', 'x', 0.3, 'abs'],
    ['head', 'x', 0.12, 'add'], ['spine', 'x', 0.06, 'add'],
  ],
  body: [
    ['upperArmL', 'x', -0.3, 'abs'], ['upperArmL', 'y', 0.35, 'abs'], ['upperArmL', 'z', -0.3, 'abs'], ['foreArmL', 'x', -2.25, 'abs'],
    ['upperArmR', 'x', -0.3, 'abs'], ['upperArmR', 'y', 0.45, 'abs'], ['upperArmR', 'z', 0.3, 'abs'], ['foreArmR', 'x', -2.25, 'abs'],
    ['spine', 'x', 0.22, 'add'], ['chest', 'x', 0.08, 'add'], ['head', 'x', 0.1, 'add'], ['hipsPos', 'y', -0.04, 'add'],
  ],
};

/** Additive dodge offsets at full dodge amount. */
export const DODGE_POSES: Record<'left' | 'right' | 'back', PoseEntry[]> = {
  left: [['spine', 'z', -0.3, 'add'], ['chest', 'z', -0.18, 'add'], ['neck', 'z', -0.1, 'add'], ['hipsPos', 'x', 0.06, 'add'], ['hipsPos', 'y', -0.05, 'add'], ['spine', 'x', 0.1, 'add']],
  right: [['spine', 'z', 0.3, 'add'], ['chest', 'z', 0.18, 'add'], ['neck', 'z', 0.1, 'add'], ['hipsPos', 'x', -0.06, 'add'], ['hipsPos', 'y', -0.05, 'add'], ['spine', 'x', 0.1, 'add']],
  back: [['spine', 'x', -0.3, 'add'], ['chest', 'x', -0.15, 'add'], ['head', 'x', 0.15, 'add'], ['hipsPos', 'z', -0.07, 'add']],
};

/** Additive hit reactions at full strength. */
export const REACTION_POSES: Record<'head' | 'body' | 'legL' | 'legR' | 'block', PoseEntry[]> = {
  head: [['head', 'x', -0.45, 'add'], ['neck', 'x', -0.2, 'add'], ['spine', 'x', -0.1, 'add'], ['head', 'y', 0.2, 'add']],
  body: [['spine', 'x', 0.35, 'add'], ['chest', 'x', 0.12, 'add'], ['hipsPos', 'z', -0.03, 'add'], ['hipsPos', 'y', -0.02, 'add']],
  legL: [['shinL', 'x', 0.45, 'add'], ['thighL', 'x', 0.15, 'add'], ['hipsPos', 'y', -0.04, 'add'], ['spine', 'z', -0.08, 'add']],
  legR: [['shinR', 'x', 0.45, 'add'], ['thighR', 'x', 0.15, 'add'], ['hipsPos', 'y', -0.04, 'add'], ['spine', 'z', 0.08, 'add']],
  block: [['upperArmL', 'x', 0.15, 'add'], ['upperArmR', 'x', 0.15, 'add'], ['spine', 'x', -0.06, 'add'], ['head', 'x', -0.08, 'add']],
};
