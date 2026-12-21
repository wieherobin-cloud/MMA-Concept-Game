/**
 * Hit detection geometry. Pure math, no Three.js, no per-call allocations.
 *
 * Fighter-local frame: +X = fighter's LEFT, +Y = up, +Z = forward. With
 * forward = (sin yaw, cos yaw) and right = (−cos yaw, sin yaw) (FighterMovement),
 * left = (cos yaw, −sin yaw), so a local point (lx, ly, lz) maps to world
 *   x = px + lx·cos(yaw) + lz·sin(yaw)
 *   z = pz − lx·sin(yaw) + lz·cos(yaw)
 *   y = ly · heightScale
 * Only heights scale with the fighter's height; horizontal offsets and radii do not.
 *
 * Hurt volumes (height scale 1):
 *   head  sphere  centre (0, 1.68, +0.02), r 0.12
 *   torso capsule (0, 1.0 → 1.45, 0), r 0.17
 *   lead (left) leg  capsule (+0.11, 0.05 → 0.85, +0.12), r 0.085
 *   rear (right) leg capsule (−0.11, 0.05 → 0.85, −0.12), r 0.085
 *
 * Strikes are tested as a swept sphere (capsule along the segment the hit sphere moved
 * during the step), so the 3–5 step active windows cannot tunnel.
 * Target rules: head strikes test the head, then the torso as a fallback ('body' zone,
 * reduced damage, see CombatSystem); body strikes test the torso only; leg kicks test
 * both legs and take the deeper contact.
 */

export interface Vec3 {
  x: number;
  y: number;
  z: number;
}

export const HURT = {
  headY: 1.68,
  headZ: 0.02,
  headRadius: 0.12,
  torsoY0: 1.0,
  torsoY1: 1.45,
  torsoRadius: 0.17,
  legX: 0.11,
  legZ: 0.12,
  legY0: 0.05,
  legY1: 0.85,
  legRadius: 0.085,
} as const;

/** Hurt part ids returned by testStrike. */
export const PART_NONE = 0;
export const PART_HEAD = 1;
export const PART_TORSO = 2;
export const PART_LEG_L = 3;
export const PART_LEG_R = 4;
export type HurtPart = 0 | 1 | 2 | 3 | 4;

export type StrikeTarget = 'head' | 'body' | 'legs';

/** Transform a fighter-local point to world space. */
export function localToWorld(
  out: Vec3,
  px: number,
  pz: number,
  yaw: number,
  lx: number,
  ly: number,
  lz: number,
  heightScale: number,
): Vec3 {
  const c = Math.cos(yaw);
  const s = Math.sin(yaw);
  out.x = px + lx * c + lz * s;
  out.y = ly * heightScale;
  out.z = pz - lx * s + lz * c;
  return out;
}

function vec(): Vec3 {
  return { x: 0, y: 0, z: 0 };
}

/** World-space hurt volumes of one fighter; call update() before testing. */
export class HurtVolumes {
  readonly head = vec();
  readonly torsoA = vec();
  readonly torsoB = vec();
  readonly legLA = vec();
  readonly legLB = vec();
  readonly legRA = vec();
  readonly legRB = vec();

  update(x: number, z: number, yaw: number, heightScale: number): void {
    const H = HURT;
    localToWorld(this.head, x, z, yaw, 0, H.headY, H.headZ, heightScale);
    localToWorld(this.torsoA, x, z, yaw, 0, H.torsoY0, 0, heightScale);
    localToWorld(this.torsoB, x, z, yaw, 0, H.torsoY1, 0, heightScale);
    localToWorld(this.legLA, x, z, yaw, H.legX, H.legY0, H.legZ, heightScale);
    localToWorld(this.legLB, x, z, yaw, H.legX, H.legY1, H.legZ, heightScale);
    localToWorld(this.legRA, x, z, yaw, -H.legX, H.legY0, -H.legZ, heightScale);
    localToWorld(this.legRB, x, z, yaw, -H.legX, H.legY1, -H.legZ, heightScale);
  }
}

/** Closest points between two primitives: `a` on the first, `b` on the second. */
export interface ClosestPair {
  a: Vec3;
  b: Vec3;
}

export function createClosestPair(): ClosestPair {
  return { a: vec(), b: vec() };
}

function clamp01(v: number): number {
  return v < 0 ? 0 : v > 1 ? 1 : v;
}

/** Closest point on segment p0–p1 to q. Returns squared distance. */
export function closestSegmentPoint(out: ClosestPair, p0: Vec3, p1: Vec3, q: Vec3): number {
  const dx = p1.x - p0.x;
  const dy = p1.y - p0.y;
  const dz = p1.z - p0.z;
  const len2 = dx * dx + dy * dy + dz * dz;
  let t = 0;
  if (len2 > 1e-12) t = clamp01(((q.x - p0.x) * dx + (q.y - p0.y) * dy + (q.z - p0.z) * dz) / len2);
  out.a.x = p0.x + dx * t;
  out.a.y = p0.y + dy * t;
  out.a.z = p0.z + dz * t;
  out.b.x = q.x;
  out.b.y = q.y;
  out.b.z = q.z;
  const ex = out.a.x - q.x;
  const ey = out.a.y - q.y;
  const ez = out.a.z - q.z;
  return ex * ex + ey * ey + ez * ez;
}

/** Closest points between segments p0–p1 and q0–q1 (Ericson, RTCD 5.1.9). Returns squared distance. */
export function closestSegmentSegment(out: ClosestPair, p0: Vec3, p1: Vec3, q0: Vec3, q1: Vec3): number {
  const d1x = p1.x - p0.x, d1y = p1.y - p0.y, d1z = p1.z - p0.z;
  const d2x = q1.x - q0.x, d2y = q1.y - q0.y, d2z = q1.z - q0.z;
  const rx = p0.x - q0.x, ry = p0.y - q0.y, rz = p0.z - q0.z;
  const a = d1x * d1x + d1y * d1y + d1z * d1z;
  const e = d2x * d2x + d2y * d2y + d2z * d2z;
  const f = d2x * rx + d2y * ry + d2z * rz;
  const EPS = 1e-12;
  let s: number;
  let t: number;
  if (a <= EPS && e <= EPS) {
    s = 0;
    t = 0;
  } else if (a <= EPS) {
    s = 0;
    t = clamp01(f / e);
  } else {
    const c = d1x * rx + d1y * ry + d1z * rz;
    if (e <= EPS) {
      t = 0;
      s = clamp01(-c / a);
    } else {
      const b = d1x * d2x + d1y * d2y + d1z * d2z;
      const denom = a * e - b * b;
      s = denom > EPS ? clamp01((b * f - c * e) / denom) : 0;
      t = (b * s + f) / e;
      if (t < 0) {
        t = 0;
        s = clamp01(-c / a);
      } else if (t > 1) {
        t = 1;
        s = clamp01((b - c) / a);
      }
    }
  }
  out.a.x = p0.x + d1x * s;
  out.a.y = p0.y + d1y * s;
  out.a.z = p0.z + d1z * s;
  out.b.x = q0.x + d2x * t;
  out.b.y = q0.y + d2y * t;
  out.b.z = q0.z + d2z * t;
  const ex = out.a.x - out.b.x;
  const ey = out.a.y - out.b.y;
  const ez = out.a.z - out.b.z;
  return ex * ex + ey * ey + ez * ez;
}

const scratch = createClosestPair();

/**
 * Impact point on the hurt volume surface: from the hurt-volume closest point (`b`)
 * towards the strike's closest point (`a`) by `radius`.
 */
function writeImpact(out: Vec3, pair: ClosestPair, radius: number): void {
  const dx = pair.a.x - pair.b.x;
  const dy = pair.a.y - pair.b.y;
  const dz = pair.a.z - pair.b.z;
  const len = Math.hypot(dx, dy, dz);
  const k = len > 1e-6 ? Math.min(radius, len) / len : 0;
  out.x = pair.b.x + dx * k;
  out.y = pair.b.y + dy * k;
  out.z = pair.b.z + dz * k;
}

/** Swept strike sphere (p0 → p1, radius r) against a sphere. Returns penetration depth (< 0 = miss). */
function sweepVsSphere(p0: Vec3, p1: Vec3, r: number, c: Vec3, R: number): number {
  return r + R - Math.sqrt(closestSegmentPoint(scratch, p0, p1, c));
}

/** Swept strike sphere against a capsule (a → b, radius R). Returns penetration depth (< 0 = miss). */
function sweepVsCapsule(p0: Vec3, p1: Vec3, r: number, a: Vec3, b: Vec3, R: number): number {
  return r + R - Math.sqrt(closestSegmentSegment(scratch, p0, p1, a, b));
}

/**
 * Test a swept strike sphere against a fighter's hurt volumes for a given target.
 * On a hit writes the world impact point into `outImpact` and returns the hurt part.
 */
export function testStrike(
  vol: HurtVolumes,
  target: StrikeTarget,
  p0: Vec3,
  p1: Vec3,
  r: number,
  outImpact: Vec3,
): HurtPart {
  if (target === 'legs') {
    const dl = sweepVsCapsule(p0, p1, r, vol.legLA, vol.legLB, HURT.legRadius);
    const dr = sweepVsCapsule(p0, p1, r, vol.legRA, vol.legRB, HURT.legRadius);
    if (dl < 0 && dr < 0) return PART_NONE;
    if (dl >= dr) {
      sweepVsCapsule(p0, p1, r, vol.legLA, vol.legLB, HURT.legRadius);
      writeImpact(outImpact, scratch, HURT.legRadius);
      return PART_LEG_L;
    }
    // scratch still holds the right-leg result.
    writeImpact(outImpact, scratch, HURT.legRadius);
    return PART_LEG_R;
  }
  if (target === 'head') {
    if (sweepVsSphere(p0, p1, r, vol.head, HURT.headRadius) >= 0) {
      writeImpact(outImpact, scratch, HURT.headRadius);
      return PART_HEAD;
    }
  }
  if (sweepVsCapsule(p0, p1, r, vol.torsoA, vol.torsoB, HURT.torsoRadius) >= 0) {
    writeImpact(outImpact, scratch, HURT.torsoRadius);
    return PART_TORSO;
  }
  return PART_NONE;
}
