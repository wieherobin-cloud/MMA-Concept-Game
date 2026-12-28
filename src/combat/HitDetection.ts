/**
 * Simple capsule/sphere hit detection (spec 5.5). Pure math, no allocation in the hot path.
 *
 * - Each defender has four hit volumes: head (sphere), torso (capsule), left and right leg (capsules).
 * - A strike is tested only during its active window, as a capsule from the limb root
 *   (shoulder or hip) to the striking tip, computed from the same phase timing the animation uses.
 * - Contact can only happen within the limb's real reach: there is no distance-only "hit".
 *
 * Local frame of a fighter: +Z forward (towards the opponent), +X the fighter's left, +Y up.
 */
import type { Limb, StrikeDef, TargetRegion } from './StrikeSystem';

export interface Capsule {
  ax: number; ay: number; az: number;
  bx: number; by: number; bz: number;
  r: number;
}

export function makeCapsule(): Capsule {
  return { ax: 0, ay: 0, az: 0, bx: 0, by: 0, bz: 0, r: 0 };
}

export interface Hitboxes {
  head: Capsule;
  torso: Capsule;
  legL: Capsule;
  legR: Capsule;
}

export function makeHitboxes(): Hitboxes {
  return { head: makeCapsule(), torso: makeCapsule(), legL: makeCapsule(), legR: makeCapsule() };
}

/** Defender pose inputs that move hit volumes. */
export interface DefenderPose {
  x: number;
  z: number;
  yaw: number;
  /** Extra crouch (m) from guard or stance. */
  crouch: number;
  /** Head displacement from dodging, local (m). */
  headX: number;
  headZ: number;
}

export const HITBOX = {
  headHeight: 1.63,
  headForward: 0.05,
  headRadius: 0.12,
  torsoLow: 0.95,
  torsoHigh: 1.42,
  torsoRadius: 0.18,
  legRadius: 0.085,
};

// --- transforms ---------------------------------------------------------------
/** Local → world on the ground plane. Writes into out[0..2] style fields of a capsule end. */
function lx(px: number, yaw: number, x: number, z: number): number {
  return px + Math.cos(yaw) * x + Math.sin(yaw) * z;
}
function lz(pz: number, yaw: number, x: number, z: number): number {
  return pz - Math.sin(yaw) * x + Math.cos(yaw) * z;
}

function setLocal(c: Capsule, px: number, pz: number, yaw: number,
  ax: number, ay: number, az: number, bx: number, by: number, bz: number, r: number): void {
  c.ax = lx(px, yaw, ax, az);
  c.ay = ay;
  c.az = lz(pz, yaw, ax, az);
  c.bx = lx(px, yaw, bx, bz);
  c.by = by;
  c.bz = lz(pz, yaw, bx, bz);
  c.r = r;
}

export function writeHitboxes(out: Hitboxes, p: DefenderPose): void {
  const H = HITBOX;
  const c = p.crouch;
  const hx = p.headX;
  const hz = H.headForward + p.headZ;
  const hy = H.headHeight - c;
  setLocal(out.head, p.x, p.z, p.yaw, hx, hy, hz, hx, hy, hz, H.headRadius);
  // Torso leans with the head a little during dodges.
  setLocal(out.torso, p.x, p.z, p.yaw, 0, H.torsoLow - c * 0.6, 0.02, hx * 0.45, H.torsoHigh - c, 0.02 + p.headZ * 0.45, H.torsoRadius);
  // Orthodox stance: left (lead) leg forward, right (rear) leg back.
  setLocal(out.legL, p.x, p.z, p.yaw, 0.09, 0.85 - c, 0.04, 0.14, 0.1, 0.22, H.legRadius);
  setLocal(out.legR, p.x, p.z, p.yaw, -0.09, 0.85 - c, -0.03, -0.14, 0.1, -0.2, H.legRadius);
}

const LIMB_ROOT: Record<Limb, [number, number, number]> = {
  leadHand: [0.12, 1.42, 0.1],
  rearHand: [-0.12, 1.42, -0.06],
  leadLeg: [0.1, 0.9, 0.05],
  rearLeg: [-0.1, 0.9, -0.05],
};

/**
 * Striking limb capsule at normalised active-window progress `t` (0..1).
 * The tip sits at full extension (`reach`) and sweeps sideways / rises for hooks,
 * roundhouses and uppercuts.
 */
export function writeStrikeCapsule(out: Capsule, def: StrikeDef, target: TargetRegion, t: number, ax: number, az: number, yaw: number): void {
  const root = LIMB_ROOT[def.limb];
  const tipX = def.sideFrom + (def.sideTo - def.sideFrom) * t;
  const tipY = (def.heights[target] ?? def.heights[def.target]!) - def.rise * (1 - t);
  setLocal(out, ax, az, yaw, root[0], root[1], root[2], tipX, tipY, def.reach, def.tipRadius);
}

// --- distance -------------------------------------------------------------------
function clamp01(v: number): number {
  return v < 0 ? 0 : v > 1 ? 1 : v;
}

/**
 * Squared distance between segments p1q1 and p2q2 (Ericson, Real-Time Collision Detection 5.1.9).
 */
export function segmentDistanceSq(
  p1x: number, p1y: number, p1z: number, q1x: number, q1y: number, q1z: number,
  p2x: number, p2y: number, p2z: number, q2x: number, q2y: number, q2z: number,
): number {
  const d1x = q1x - p1x, d1y = q1y - p1y, d1z = q1z - p1z;
  const d2x = q2x - p2x, d2y = q2y - p2y, d2z = q2z - p2z;
  const rx = p1x - p2x, ry = p1y - p2y, rz = p1z - p2z;
  const a = d1x * d1x + d1y * d1y + d1z * d1z;
  const e = d2x * d2x + d2y * d2y + d2z * d2z;
  const f = d2x * rx + d2y * ry + d2z * rz;
  const EPS = 1e-12;
  let s: number;
  let t: number;
  if (a <= EPS && e <= EPS) {
    s = t = 0;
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
  const cx = p1x + d1x * s - (p2x + d2x * t);
  const cy = p1y + d1y * s - (p2y + d2y * t);
  const cz = p1z + d1z * s - (p2z + d2z * t);
  return cx * cx + cy * cy + cz * cz;
}

/** Penetration depth (>0 = contact) between two capsules. */
export function capsuleContact(a: Capsule, b: Capsule): number {
  const d2 = segmentDistanceSq(a.ax, a.ay, a.az, a.bx, a.by, a.bz, b.ax, b.ay, b.az, b.bx, b.by, b.bz);
  return a.r + b.r - Math.sqrt(d2);
}

export type HitPart = 'head' | 'torso' | 'legL' | 'legR';

/**
 * Test a strike capsule against the defender volumes valid for its target region.
 * Returns the part hit, or null. Leg strikes may hit either leg.
 */
export function testStrike(strike: Capsule, target: TargetRegion, boxes: Hitboxes): HitPart | null {
  if (target === 'head') return capsuleContact(strike, boxes.head) > 0 ? 'head' : null;
  if (target === 'body') return capsuleContact(strike, boxes.torso) > 0 ? 'torso' : null;
  const l = capsuleContact(strike, boxes.legL);
  const r = capsuleContact(strike, boxes.legR);
  if (l <= 0 && r <= 0) return null;
  return l >= r ? 'legL' : 'legR';
}
