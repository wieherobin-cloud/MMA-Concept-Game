import * as THREE from 'three';
import { BONE_INDEX, BONE_NAMES, type BoneName } from '../fighter/FighterModel';

/**
 * Pose channel layout shared by the animation layers: 3 Euler rotations per bone
 * (order YXZ, same as the rig) followed by the hips position offset (x, y, z) in the
 * fighter-local frame.
 */
export const NB = BONE_NAMES.length;
export const CH = NB * 3 + 3;
export const HIPS_POS = NB * 3;

/** Channel index of a bone rotation axis (0 = X, 1 = Y, 2 = Z). */
export function rc(name: BoneName, axis: 0 | 1 | 2 = 0): number {
  return BONE_INDEX[name] * 3 + axis;
}

/**
 * Forward kinematics on a channel buffer, mirroring the rig hierarchy without touching
 * the live bones. Used only at construction time (key-pose solving), so it may allocate.
 */
export class PoseFK {
  private readonly local: THREE.Matrix4[] = [];
  readonly world: THREE.Matrix4[] = [];
  private readonly euler = new THREE.Euler(0, 0, 0, 'YXZ');

  constructor(
    private readonly parents: readonly number[],
    private readonly rest: readonly THREE.Vector3[],
  ) {
    for (let i = 0; i < NB; i++) {
      this.local.push(new THREE.Matrix4());
      this.world.push(new THREE.Matrix4());
    }
  }

  static fromBones(bones: readonly THREE.Bone[], rest: readonly THREE.Vector3[]): PoseFK {
    const parents = bones.map((b) => (b.parent ? bones.indexOf(b.parent as THREE.Bone) : -1));
    return new PoseFK(parents, rest);
  }

  compute(pose: Float32Array): void {
    for (let b = 0; b < NB; b++) {
      const m = this.local[b];
      this.euler.set(pose[b * 3], pose[b * 3 + 1], pose[b * 3 + 2], 'YXZ');
      m.makeRotationFromEuler(this.euler);
      const p = this.rest[b];
      if (b === 0) m.setPosition(p.x + pose[HIPS_POS], p.y + pose[HIPS_POS + 1], p.z + pose[HIPS_POS + 2]);
      else m.setPosition(p.x, p.y, p.z);
      const parent = this.parents[b];
      if (parent >= 0) this.world[b].multiplyMatrices(this.world[parent], m);
      else this.world[b].copy(m);
    }
  }

  point(bone: number, local: THREE.Vector3, out: THREE.Vector3): THREE.Vector3 {
    return out.copy(local).applyMatrix4(this.world[bone]);
  }
}

export interface SolveParam {
  ch: number;
  /** Preferred absolute value. */
  prior: number;
  /** Residual weight of deviating from the prior (per rad or per m). */
  stiff: number;
  min?: number;
  max?: number;
}

export interface SolveEffector {
  bone: number;
  local: THREE.Vector3;
  target: THREE.Vector3;
  /** Residual weight per axis (x, y, z). */
  weight: readonly [number, number, number];
}

/**
 * Damped least-squares (Levenberg–Marquardt) pose solver with soft priors: moves the
 * listed channels so the effectors reach their targets while staying close to the
 * authored priors. Numeric Jacobian; construction-time only.
 */
export function solvePose(
  fk: PoseFK,
  pose: Float32Array,
  params: readonly SolveParam[],
  effectors: readonly SolveEffector[],
  iterations = 120,
): void {
  const n = params.length;
  const m = effectors.length * 3 + n;
  const res = new Float64Array(m);
  const res2 = new Float64Array(m);
  const J = new Float64Array(m * n);
  const A = new Float64Array(n * n);
  const g = new Float64Array(n);
  const delta = new Float64Array(n);
  const backup = new Float64Array(n);
  const tmp = new THREE.Vector3();

  for (const p of params) pose[p.ch] = clampParam(p, p.prior);

  const residuals = (out: Float64Array): number => {
    fk.compute(pose);
    let k = 0;
    for (const e of effectors) {
      fk.point(e.bone, e.local, tmp);
      out[k++] = (tmp.x - e.target.x) * e.weight[0];
      out[k++] = (tmp.y - e.target.y) * e.weight[1];
      out[k++] = (tmp.z - e.target.z) * e.weight[2];
    }
    for (const p of params) out[k++] = (pose[p.ch] - p.prior) * p.stiff;
    let s = 0;
    for (let i = 0; i < m; i++) s += out[i] * out[i];
    return s;
  };

  let cost = residuals(res);
  let lambda = 1e-3;
  const h = 1e-5;
  for (let it = 0; it < iterations; it++) {
    // Numeric Jacobian.
    for (let j = 0; j < n; j++) {
      const ch = params[j].ch;
      const v = pose[ch];
      pose[ch] = v + h;
      residuals(res2);
      pose[ch] = v;
      for (let i = 0; i < m; i++) J[i * n + j] = (res2[i] - res[i]) / h;
    }
    // Normal equations.
    for (let a = 0; a < n; a++) {
      let ga = 0;
      for (let i = 0; i < m; i++) ga += J[i * n + a] * res[i];
      g[a] = -ga;
      for (let b = a; b < n; b++) {
        let s = 0;
        for (let i = 0; i < m; i++) s += J[i * n + a] * J[i * n + b];
        A[a * n + b] = s;
        A[b * n + a] = s;
      }
    }
    for (let j = 0; j < n; j++) backup[j] = pose[params[j].ch];
    let improved = false;
    for (let attempt = 0; attempt < 8; attempt++) {
      if (!solveDamped(A, g, lambda, n, delta)) {
        lambda *= 10;
        continue;
      }
      for (let j = 0; j < n; j++) pose[params[j].ch] = clampParam(params[j], backup[j] + delta[j]);
      const c = residuals(res2);
      if (c < cost) {
        cost = c;
        res.set(res2);
        lambda = Math.max(1e-7, lambda * 0.3);
        improved = true;
        break;
      }
      for (let j = 0; j < n; j++) pose[params[j].ch] = backup[j];
      lambda *= 10;
    }
    if (!improved) break;
  }
  fk.compute(pose);
}

function clampParam(p: SolveParam, v: number): number {
  if (p.min !== undefined && v < p.min) return p.min;
  if (p.max !== undefined && v > p.max) return p.max;
  return v;
}

/** Solves (A + λ·diag(A)+λ) x = g with Gaussian elimination; returns false if singular. */
function solveDamped(A: Float64Array, g: Float64Array, lambda: number, n: number, x: Float64Array): boolean {
  const M = new Float64Array(n * (n + 1));
  for (let i = 0; i < n; i++) {
    for (let j = 0; j < n; j++) M[i * (n + 1) + j] = A[i * n + j];
    M[i * (n + 1) + i] += lambda * (A[i * n + i] + 1e-6);
    M[i * (n + 1) + n] = g[i];
  }
  const w = n + 1;
  for (let c = 0; c < n; c++) {
    let piv = c;
    for (let r = c + 1; r < n; r++) if (Math.abs(M[r * w + c]) > Math.abs(M[piv * w + c])) piv = r;
    if (Math.abs(M[piv * w + c]) < 1e-12) return false;
    if (piv !== c) {
      for (let k = 0; k < w; k++) {
        const t = M[c * w + k];
        M[c * w + k] = M[piv * w + k];
        M[piv * w + k] = t;
      }
    }
    for (let r = c + 1; r < n; r++) {
      const f = M[r * w + c] / M[c * w + c];
      if (f === 0) continue;
      for (let k = c; k < w; k++) M[r * w + k] -= f * M[c * w + k];
    }
  }
  for (let r = n - 1; r >= 0; r--) {
    let s = M[r * w + n];
    for (let k = r + 1; k < n; k++) s -= M[r * w + k] * x[k];
    x[r] = s / M[r * w + r];
  }
  return true;
}
