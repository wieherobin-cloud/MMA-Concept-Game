import * as THREE from 'three';
import { STRIKE_IDS, type StrikeId } from '../combat/CombatTypes';
import { STRIKES, type LocalPoint } from '../combat/StrikeData';
import { BONE_INDEX, type BoneName } from '../fighter/FighterModel';
import { CH, HIPS_POS, PoseFK, rc, solvePose, type SolveEffector, type SolveParam } from './PoseSolver';

/** Archetype stance parameters (see AnimationController.STANCE_STYLES). */
export interface StanceStyle {
  /** Extra hip drop (m). */
  crouch: number;
  /** Extra forward torso lean (rad). */
  lean: number;
  /** Idle bounce amplitude (m) and frequency (Hz). */
  bounce: number;
  bounceHz: number;
  /** Raises (+) or lowers (−) the guard (rad on forearm bend). */
  guardHeight: number;
  /** Stance width multiplier. */
  width: number;
}

/** Fist centre in the hand bone frame and the kicking contact point in the foot frame. */
export const FIST_LOCAL = new THREE.Vector3(0, -0.055, 0);
export const FOOT_LOCAL = new THREE.Vector3(0, 0, 0.1);
const ORIGIN = new THREE.Vector3();

/** Writes the archetype's guard stance (absolute channel values) into `t`. */
export function buildStancePose(s: StanceStyle, t: Float32Array): void {
  t.fill(0);
  // Orthodox stance: left side leads.
  t[rc('hips', 1)] = -0.5;
  t[HIPS_POS + 1] = -0.045 - s.crouch;
  t[rc('spine')] = 0.07 + s.lean * 0.6;
  t[rc('spine', 1)] = -0.06;
  t[rc('chest')] = 0.05 + s.lean * 0.4;
  t[rc('chest', 1)] = -0.06;
  t[rc('neck')] = -0.04 - s.lean * 0.5;
  t[rc('neck', 1)] = 0.32;
  t[rc('head')] = -0.04 - s.lean * 0.4;
  t[rc('head', 1)] = 0.28;

  // Lead (left) arm: extended guard. Rear (right) arm: hand at the chin.
  const g = s.guardHeight;
  t[rc('upperArmL')] = -0.95 + g * 0.3;
  t[rc('upperArmL', 1)] = 0.45;
  t[rc('upperArmL', 2)] = -0.12;
  t[rc('foreArmL')] = -1.85 - g;
  t[rc('handL')] = 0.15;
  t[rc('upperArmR')] = -0.7 + g * 0.3;
  t[rc('upperArmR', 1)] = 0.6;
  t[rc('upperArmR', 2)] = 0.25;
  t[rc('foreArmR')] = -2.3 - g;
  t[rc('handR')] = 0.2;

  // Legs: knees bent, lead leg forward, rear heel slightly raised.
  const w = s.width;
  const bend = s.crouch * 2.2;
  t[rc('thighL')] = -0.2 - bend;
  t[rc('thighL', 2)] = 0.05 * w;
  t[rc('thighL', 1)] = 0.25;
  t[rc('shinL')] = 0.3 + bend * 1.6;
  t[rc('footL')] = -0.1 - bend * 0.6;
  t[rc('footL', 1)] = 0.15;
  t[rc('thighR')] = 0.1 - bend;
  t[rc('thighR', 2)] = -0.08 * w;
  t[rc('thighR', 1)] = 0.3;
  t[rc('shinR')] = 0.32 + bend * 1.6;
  t[rc('footR')] = -0.35 - bend * 0.6;
  t[rc('footR', 1)] = 0.2;
}

/**
 * Key poses of one strike, stored as DELTAS from the guard stance so they can be added
 * on top of the (blended) base pose at runtime.
 */
export interface StrikeKeys {
  /** Wind-up / chamber, reached part-way through startup. */
  windup: Float32Array;
  /** Full extension at head level, reached at the start of the active phase. */
  extend: Float32Array;
  /** Full extension for body-level punches (null if the strike cannot target the body). */
  extendBody: Float32Array | null;
  /** Re-chamber during recovery (kicks), or null to retract straight to guard. */
  retract: Float32Array | null;
}

export interface PoseLibrary {
  stance: Float32Array;
  strikes: Record<StrikeId, StrikeKeys>;
  /** Full high guard (delta). */
  block: Float32Array;
}

type Side = 'L' | 'R';
/** Prior entry: [channel, value, stiffness, min?, max?]; value is a delta unless `abs` set. */
interface Prior {
  ch: number;
  v: number;
  s: number;
  abs?: boolean;
  min?: number;
  max?: number;
}
const d = (ch: number, v: number, s: number, min?: number, max?: number): Prior => ({ ch, v, s, min, max });
const a = (ch: number, v: number, s: number, min?: number, max?: number): Prior => ({ ch, v, s, abs: true, min, max });

const cache = new Map<string, PoseLibrary>();

/** Builds (or returns the cached) key-pose library for a rig + stance style. */
export function getPoseLibrary(
  bones: readonly THREE.Bone[],
  rest: readonly THREE.Vector3[],
  style: StanceStyle,
): PoseLibrary {
  const key =
    rest.map((v) => `${v.x.toFixed(4)},${v.y.toFixed(4)},${v.z.toFixed(4)}`).join(';') +
    `|${style.crouch},${style.lean},${style.guardHeight},${style.width}`;
  let lib = cache.get(key);
  if (!lib) {
    lib = new PoseBuilder(PoseFK.fromBones(bones, rest), rest, style).build();
    cache.set(key, lib);
  }
  return lib;
}

class PoseBuilder {
  private readonly stance = new Float32Array(CH);
  private readonly h: number;
  private readonly footL = new THREE.Vector3();
  private readonly footR = new THREE.Vector3();
  private readonly fist = { L: new THREE.Vector3(), R: new THREE.Vector3() };
  private readonly headPt = new THREE.Vector3();

  constructor(
    private readonly fk: PoseFK,
    rest: readonly THREE.Vector3[],
    style: StanceStyle,
  ) {
    buildStancePose(style, this.stance);
    this.h = rest[0].y / 0.96;
    fk.compute(this.stance);
    fk.point(BONE_INDEX.footL, ORIGIN, this.footL);
    fk.point(BONE_INDEX.footR, ORIGIN, this.footR);
    fk.point(BONE_INDEX.handL, FIST_LOCAL, this.fist.L);
    fk.point(BONE_INDEX.handR, FIST_LOCAL, this.fist.R);
    fk.point(BONE_INDEX.head, new THREE.Vector3(0, 0.1, 0.02), this.headPt);
  }

  build(): PoseLibrary {
    const strikes = {} as Record<StrikeId, StrikeKeys>;
    for (const id of STRIKE_IDS) strikes[id] = this.buildStrike(id);
    return { stance: this.stance, strikes, block: this.buildBlock() };
  }

  /** Fighter-local target for a strike point at heightScale 1, scaled to this rig. */
  private target(p: LocalPoint, dy = 0): THREE.Vector3 {
    return new THREE.Vector3(p[0], (p[1] + dy) * this.h, p[2]);
  }

  private plantedFeet(supportOnly: boolean, zWeight = 6): SolveEffector[] {
    const out: SolveEffector[] = [
      { bone: BONE_INDEX.footL, local: ORIGIN, target: this.footL, weight: [6, 10, zWeight] },
    ];
    if (!supportOnly) out.push({ bone: BONE_INDEX.footR, local: ORIGIN, target: this.footR, weight: [6, 10, 6] });
    return out;
  }

  private legParams(side: Side, stiff = 0.4): Prior[] {
    return [
      d(rc(`thigh${side}`), 0, stiff),
      d(rc(`thigh${side}`, 2), 0, stiff),
      d(rc(`shin${side}`), 0, stiff, 0.03, 2.4),
    ];
  }

  private armParams(
    side: Side,
    upperX: number,
    upperY: number,
    upperZ: number,
    fore: number,
    stiff = 0.15,
    elbowStiff = stiff * 1.5,
  ): Prior[] {
    return [
      a(rc(`upperArm${side}`), upperX, stiff),
      a(rc(`upperArm${side}`, 1), upperY, stiff),
      a(rc(`upperArm${side}`, 2), upperZ, stiff),
      a(rc(`foreArm${side}`), fore, elbowStiff, -2.6, -0.04),
      d(rc(`hand${side}`), 0, 0.6),
    ];
  }

  private hipsPos(z: number, y: number, stiff = 3): Prior[] {
    return [d(HIPS_POS, 0, stiff), d(HIPS_POS + 1, y, stiff), d(HIPS_POS + 2, z, stiff)];
  }

  /** Runs the solver from the stance plus fixed authored deltas; returns the DELTA pose. */
  private solve(fixed: Prior[], priors: Prior[], effectors: SolveEffector[]): Float32Array {
    const pose = new Float32Array(this.stance);
    for (const f of fixed) pose[f.ch] = f.abs ? f.v : pose[f.ch] + f.v;
    const params: SolveParam[] = priors.map((p) => ({
      ch: p.ch,
      prior: p.abs ? p.v : this.stance[p.ch] + p.v,
      stiff: p.s,
      min: p.min,
      max: p.max,
    }));
    solvePose(this.fk, pose, params, effectors);
    const delta = new Float32Array(CH);
    for (let i = 0; i < CH; i++) delta[i] = pose[i] - this.stance[i];
    this.keepGaze(delta);
    this.flattenFeet(delta);
    return delta;
  }

  /** Counter-rotates neck/head so the eyes stay on the opponent. */
  private keepGaze(dl: Float32Array): void {
    const yaw = dl[rc('hips', 1)] + dl[rc('spine', 1)] + dl[rc('chest', 1)];
    const pitch = dl[rc('hips')] + dl[rc('spine')] + dl[rc('chest')];
    const roll = dl[rc('hips', 2)] + dl[rc('spine', 2)] + dl[rc('chest', 2)];
    dl[rc('neck', 1)] -= yaw * 0.45;
    dl[rc('head', 1)] -= yaw * 0.4;
    dl[rc('neck')] -= pitch * 0.4;
    dl[rc('head')] -= pitch * 0.3;
    dl[rc('neck', 2)] -= roll * 0.4;
    dl[rc('head', 2)] -= roll * 0.3;
  }

  /** Keeps planted soles roughly flat when the knees bend. */
  private flattenFeet(dl: Float32Array): void {
    for (const side of ['L', 'R'] as const) {
      const foot = rc(`foot${side}`);
      if (dl[foot] !== 0) continue; // authored (kicking foot)
      dl[foot] = -(dl[rc(`thigh${side}`)] + dl[rc(`shin${side}`)] + dl[rc('hips')]);
    }
  }

  private fistEffector(side: Side, target: THREE.Vector3, w = 12): SolveEffector {
    return { bone: BONE_INDEX[`hand${side}` as BoneName], local: FIST_LOCAL, target, weight: [w, w, w] };
  }

  // ---------------------------------------------------------------------------
  // Strikes
  // ---------------------------------------------------------------------------

  private buildStrike(id: StrikeId): StrikeKeys {
    const def = STRIKES[id];
    if (def.kind === 'kick') return this.buildKick(id);
    const side: Side = def.limb === 'handL' ? 'L' : 'R';
    // Wind-up first; the extension is then solved as the smallest change from it so that
    // interpolating the Euler channels between the keys sweeps the limb along a sane path.
    const windup = this.solvePunchWindup(id, side);
    const extend = this.solvePunch(id, side, this.target(def.to), false, windup);
    const extendBody = def.canTargetBody
      ? this.solvePunch(id, side, this.target(def.to, def.bodyDrop), true, windup)
      : null;
    return { windup, extend, extendBody, retract: null };
  }

  /**
   * Torso/off-hand priors per punch (deltas; `body` adds a level change for body shots) and
   * arm priors [upperArm X, Y, Z, foreArm X] (absolute). Straight punches and the uppercut
   * only use the elbow value; their upper arm follows the smallest change from the wind-up.
   */
  private punchBody(id: StrikeId, body: boolean): { torso: Prior[]; fixed: Prior[]; arm: [number, number, number, number] } {
    const dip = body ? -0.13 : 0;
    const lean = body ? 0.22 : 0;
    switch (id) {
      case 'jab':
        return {
          torso: [
            d(rc('hips', 1), -0.2, 2), d(rc('spine', 1), -0.1, 2), d(rc('chest', 1), -0.15, 2),
            d(rc('spine'), 0.12 + lean, 2), d(rc('chest'), 0.05, 3), d(rc('spine', 2), 0, 3),
            ...this.hipsPos(0.08, -0.02 + dip),
          ],
          fixed: [d(rc('upperArmR'), -0.05, 0), d(rc('foreArmR'), -0.05, 0)],
          arm: [-1.45, 0.25, -0.1, -0.15],
        };
      case 'cross':
        return {
          torso: [
            d(rc('hips', 1), 0.55, 1.5), d(rc('spine', 1), 0.2, 2), d(rc('chest', 1), 0.25, 2),
            d(rc('spine'), 0.18 + lean, 2), d(rc('chest'), 0.06, 3), d(rc('spine', 2), 0, 3),
            ...this.hipsPos(0.12, -0.03 + dip),
          ],
          // Lead hand returns to guard the chin.
          fixed: [d(rc('upperArmL'), 0.35, 0), d(rc('foreArmL'), -0.35, 0), d(rc('upperArmL', 1), 0.1, 0)],
          arm: [-1.5, -0.2, 0.1, -0.15],
        };
      case 'leadHook':
        return {
          torso: [
            d(rc('hips', 1), 0.35, 1.5), d(rc('spine', 1), 0.15, 2), d(rc('chest', 1), 0.2, 2),
            d(rc('spine'), 0.08 + lean, 2), d(rc('spine', 2), body ? 0.15 : 0.05, 2),
            ...this.hipsPos(0.03, -0.04 + dip),
          ],
          fixed: [],
          // Upper arm abducted (Z) then yawed forward (Y): the elbow hinge axis becomes
          // vertical, so the bent forearm sweeps horizontally across. Elbow ~90°.
          arm: [0.0, -1.2, 1.45, -1.55],
        };
      case 'rearHook':
        return {
          torso: [
            d(rc('hips', 1), 0.75, 1.5), d(rc('spine', 1), 0.25, 2), d(rc('chest', 1), 0.3, 2),
            d(rc('spine'), 0.1 + lean, 2), d(rc('spine', 2), body ? -0.12 : -0.04, 2),
            ...this.hipsPos(0.06, -0.04 + dip),
          ],
          fixed: [d(rc('upperArmL'), 0.35, 0), d(rc('foreArmL'), -0.35, 0)],
          arm: [0.0, 1.2, -1.45, -1.55],
        };
      case 'uppercut':
      default:
        return {
          torso: [
            d(rc('hips', 1), 0.5, 1.5), d(rc('spine', 1), 0.15, 2), d(rc('chest', 1), 0.2, 2),
            d(rc('spine'), -0.05, 2), d(rc('chest'), -0.05, 3), d(rc('spine', 2), -0.05, 3),
            ...this.hipsPos(0.05, 0.0),
          ],
          fixed: [d(rc('upperArmL'), 0.3, 0), d(rc('foreArmL'), -0.3, 0)],
          // Elbow bent, forearm vertical, fist driving up under the chin.
          arm: [-0.9, 0.1, 0.25, -1.75],
        };
    }
  }

  private solvePunch(id: StrikeId, side: Side, target: THREE.Vector3, body: boolean, from: Float32Array): Float32Array {
    const spec = this.punchBody(id, body);
    const hook = STRIKES[id].path === 'hook';
    const fore = spec.arm[3];
    const up = `upperArm${side}` as BoneName;
    const st = this.stance;
    // Hooks follow the authored arm family; straight punches / uppercut take the smallest
    // change from the wind-up.
    const ux = hook ? spec.arm[0] : st[rc(up)] + from[rc(up)];
    const uy = hook ? spec.arm[1] : st[rc(up, 1)] + from[rc(up, 1)];
    const uz = hook ? spec.arm[2] : st[rc(up, 2)] + from[rc(up, 2)];
    const armStiff = hook ? 0.5 : 0.15;
    // Bent-arm punches keep their elbow angle; straight punches extend freely.
    const elbowStiff = STRIKES[id].path === 'straight' ? 0.2 : 1.2;
    // Keep the head up (soft): reach should come from rotation and the step, not a dive.
    const headUp: SolveEffector = {
      bone: BONE_INDEX.head,
      local: ORIGIN,
      target: new THREE.Vector3(0, this.headPt.y - 0.1 - (body ? 0.12 : 0.02), 0),
      weight: [0, 3, 0],
    };
    const effectors = [this.fistEffector(side, target), headUp, ...this.plantedFeet(false)];
    if (STRIKES[id].path === 'hook') {
      // Hooks: forearm roughly horizontal, elbow out to the punching side.
      const out = side === 'L' ? 1 : -1;
      effectors.push({
        bone: BONE_INDEX[`foreArm${side}` as BoneName],
        local: ORIGIN,
        target: new THREE.Vector3(target.x + 0.3 * out, target.y - (body ? 0.0 : 0.06), target.z - 0.12),
        weight: [4, 4, 4],
      });
    }
    return this.solve(
      spec.fixed,
      [
        ...spec.torso,
        ...this.armParams(side, ux, uy, uz, fore, armStiff, elbowStiff),
        ...this.legParams('L'),
        ...this.legParams('R'),
      ],
      effectors,
    );
  }

  private solvePunchWindup(id: StrikeId, side: Side): Float32Array {
    const def = STRIKES[id];
    const from = this.target(def.from);
    let wf: number;
    let torso: Prior[];
    let fixed: Prior[] = [];
    switch (id) {
      case 'jab':
        wf = 0.25;
        torso = [d(rc('hips', 1), 0.05, 3), d(rc('chest', 1), 0.05, 3), ...this.hipsPos(-0.01, -0.02)];
        break;
      case 'cross':
        wf = 0.3;
        torso = [d(rc('hips', 1), -0.12, 3), d(rc('chest', 1), -0.06, 3), ...this.hipsPos(-0.02, -0.025)];
        break;
      case 'leadHook':
        wf = 0.55;
        torso = [
          d(rc('hips', 1), -0.12, 3), d(rc('chest', 1), -0.1, 3), d(rc('spine', 2), -0.08, 3),
          ...this.hipsPos(0.0, -0.04),
        ];
        break;
      case 'rearHook':
        wf = 0.55;
        torso = [
          d(rc('hips', 1), -0.2, 3), d(rc('chest', 1), -0.1, 3), d(rc('spine', 2), 0.08, 3),
          ...this.hipsPos(-0.02, -0.04),
        ];
        fixed = [d(rc('upperArmL'), 0.15, 0)];
        break;
      case 'uppercut':
      default:
        // Dip: drop the level, lean towards the punching side, rear hand sinks.
        wf = 0.9;
        torso = [
          d(rc('hips', 1), -0.1, 3), d(rc('spine'), 0.12, 3), d(rc('spine', 2), 0.12, 3),
          ...this.hipsPos(0.0, -0.1),
        ];
        fixed = [d(rc('upperArmL'), 0.2, 0)];
        break;
    }
    const target = new THREE.Vector3().copy(this.fist[side]).lerp(from, wf);
    const st = this.stance;
    const up = `upperArm${side}` as BoneName;
    const fo = `foreArm${side}` as BoneName;
    // Hooks: start raising the elbow towards the hook arm family during the wind-up.
    const arm = this.punchBody(id, false).arm;
    const k = def.path === 'hook' ? 0.35 : 0;
    const prior = (ch: number, v: number): number => st[ch] + (v - st[ch]) * k;
    return this.solve(
      fixed,
      [
        ...torso,
        ...this.armParams(
          side,
          prior(rc(up), arm[0]),
          prior(rc(up, 1), arm[1]),
          prior(rc(up, 2), arm[2]),
          prior(rc(fo), arm[3]),
          0.4,
        ),
        ...this.legParams('L'),
        ...this.legParams('R'),
      ],
      [this.fistEffector(side, target, 8), ...this.plantedFeet(false)],
    );
  }

  private buildKick(id: StrikeId): StrikeKeys {
    const def = STRIKES[id];
    const target = this.target(def.to);
    // 0 = leg kick, 1 = head kick.
    const hi = id === 'legKick' ? 0 : id === 'bodyKick' ? 0.6 : 1;

    // Arms: rear arm swings down/back for counter-balance, lead hand covers the chin.
    const arms: Prior[] = [
      d(rc('upperArmR'), 0.5 + 0.6 * hi, 0), d(rc('upperArmR', 2), -0.15 - 0.35 * hi, 0),
      d(rc('upperArmR', 1), -0.3, 0), d(rc('foreArmR'), 0.9 + 0.6 * hi, 0),
      d(rc('upperArmL'), -0.15, 0), d(rc('upperArmL', 1), 0.25, 0), d(rc('foreArmL'), -0.35, 0),
    ];
    const extend = this.solve(
      [...arms, a(rc('footR', 1), 0, 0)],
      [
        // Pivot: hips turn over towards the target, torso counter-leans back and away.
        d(rc('hips', 1), 0.8 + 0.5 * hi, 0.8),
        d(rc('hips', 2), -0.1 - 0.35 * hi, 0.8),
        d(rc('hips'), 0, 1.2),
        d(rc('spine'), -0.1 - 0.15 * hi, 1.5),
        d(rc('spine', 2), -0.05 - 0.15 * hi, 1.5),
        d(rc('chest', 1), -0.3 - 0.2 * hi, 1.5),
        ...this.hipsPos(0.12, 0.02 + 0.03 * hi, 1.5),
        // Kicking leg: thigh free, shin nearly straight at impact, foot pointed.
        d(rc('thighR'), 0, 0.05),
        d(rc('thighR', 1), 0, 0.15),
        d(rc('thighR', 2), 0, 0.05),
        a(rc('shinR'), 0.15, 0.5, 0.02, 2.4),
        a(rc('footR'), 0.8, 0.6, -0.4, 1.6),
        // Support leg pivots on the ball of the lead foot.
        d(rc('thighL'), 0, 0.3),
        d(rc('thighL', 1), -0.4 - 0.3 * hi, 0.4),
        d(rc('thighL', 2), 0, 0.3),
        d(rc('shinL'), 0, 0.3, 0.03, 2.4),
      ],
      [
        { bone: BONE_INDEX.footR, local: FOOT_LOCAL, target, weight: [10, 10, 10] },
        ...this.plantedFeet(true, 2.5),
      ],
    );

    // Chamber: knee lifts and turns over, foot tucked.
    const windup = new Float32Array(CH);
    const chamber = (dl: Float32Array, k: number): void => {
      dl[rc('hips', 1)] = (0.3 + 0.25 * hi) * k;
      dl[rc('hips', 2)] = -(0.04 + 0.12 * hi) * k;
      dl[rc('spine')] = -0.05 * hi * k;
      dl[rc('chest', 1)] = -(0.15 + 0.1 * hi) * k;
      dl[HIPS_POS + 1] = (0.0 + 0.02 * hi) * k;
      dl[HIPS_POS + 2] = 0.04 * k;
      dl[rc('thighR')] = -(0.75 + 0.45 * hi) * k;
      dl[rc('thighR', 2)] = -(0.15 + 0.35 * hi) * k;
      dl[rc('shinR')] = (1.1 + 0.5 * hi) * k;
      dl[rc('footR')] = 0.6 * k;
      dl[rc('thighL', 1)] = -(0.2 + 0.2 * hi) * k;
      dl[rc('shinL')] = 0.08 * k;
      dl[rc('upperArmR')] = (0.2 + 0.3 * hi) * k;
      dl[rc('upperArmR', 2)] = -0.15 * hi * k;
      dl[rc('foreArmL')] = -0.25 * k;
      dl[rc('upperArmL')] = -0.1 * k;
    };
    chamber(windup, 1);
    this.keepGaze(windup);
    const retract = new Float32Array(CH);
    chamber(retract, 0.75);
    this.keepGaze(retract);
    return { windup, extend, extendBody: null, retract };
  }

  // ---------------------------------------------------------------------------
  // Block
  // ---------------------------------------------------------------------------

  private buildBlock(): Float32Array {
    const hp = this.headPt;
    const crouch = -0.05;
    const gl = new THREE.Vector3(hp.x + 0.09, hp.y - 0.06 + crouch, hp.z + 0.13);
    const gr = new THREE.Vector3(hp.x - 0.09, hp.y - 0.08 + crouch, hp.z + 0.12);
    const el = new THREE.Vector3(hp.x + 0.16, hp.y - 0.38 + crouch, hp.z + 0.1);
    const er = new THREE.Vector3(hp.x - 0.16, hp.y - 0.4 + crouch, hp.z + 0.08);
    const dl = this.solve(
      [],
      [
        d(rc('spine'), 0.1, 3), d(rc('chest'), 0.04, 3), d(rc('hips', 1), 0.12, 2), d(rc('chest', 1), 0.05, 3),
        ...this.hipsPos(0, crouch, 4),
        ...this.armParams('L', -1.0, 0.5, -0.1, -2.3, 0.1),
        ...this.armParams('R', -1.0, -0.5, 0.1, -2.3, 0.1),
        ...this.legParams('L'),
        ...this.legParams('R'),
      ],
      [
        this.fistEffector('L', gl, 10),
        this.fistEffector('R', gr, 10),
        { bone: BONE_INDEX.foreArmL, local: ORIGIN, target: el, weight: [3, 3, 3] },
        { bone: BONE_INDEX.foreArmR, local: ORIGIN, target: er, weight: [3, 3, 3] },
        ...this.plantedFeet(false),
      ],
    );
    // Chin down behind the gloves.
    dl[rc('neck')] += 0.14;
    dl[rc('head')] += 0.1;
    return dl;
  }
}
