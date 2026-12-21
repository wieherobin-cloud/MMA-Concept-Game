/**
 * Blocking and defence. Pure functions and constants, no allocations.
 *
 * - Guard weight ramps 0 → 1 in `guardUpTime` while block is held (and the fighter is
 *   not striking and not in hitstun), and 1 → 0 in `guardDownTime` otherwise.
 * - A strike is blocked if, at impact, guard weight ≥ `blockThreshold`, the defender is
 *   not throwing a strike, the zone is head or body (leg kicks are never blocked by the
 *   guard), and the attacker is within ±`blockArcDeg` of the defender's facing.
 * - Blocked: health damage × `chipMul`, defender stamina −(base damage × `blockStaminaMul`),
 *   blockstun instead of hitstun, no counter bonus.
 */
import type { FighterAttributes } from '../fighter/FighterAttributes';
import type { Zone } from './CombatTypes';

export const DEFENSE = {
  guardUpTime: 0.08,
  guardDownTime: 0.1,
  blockThreshold: 0.5,
  blockArcDeg: 75,
  chipMul: 0.15,
  blockStaminaMul: 0.6,
  /** Movement speed multiplier at full guard (lerped by guard weight). */
  guardMoveMul: 0.75,
} as const;

const COS_BLOCK_ARC = Math.cos((DEFENSE.blockArcDeg * Math.PI) / 180);

/** Ramp the guard weight one step towards 1 (held) or 0 (released). */
export function stepGuard(weight: number, held: boolean, dt: number): number {
  if (held) {
    const w = weight + dt / DEFENSE.guardUpTime;
    return w > 1 ? 1 : w;
  }
  const w = weight - dt / DEFENSE.guardDownTime;
  return w < 0 ? 0 : w;
}

/** True if a point (attacker position) lies within ±blockArcDeg of the defender's facing. */
export function isInFront(defX: number, defZ: number, defYaw: number, px: number, pz: number): boolean {
  const dx = px - defX;
  const dz = pz - defZ;
  const len = Math.hypot(dx, dz);
  if (len < 1e-6) return true;
  return (dx * Math.sin(defYaw) + dz * Math.cos(defYaw)) / len >= COS_BLOCK_ARC;
}

/** Whether the guard stops a strike to `zone`. */
export function isBlocked(
  guardWeight: number,
  defenderStriking: boolean,
  zone: Zone,
  defX: number,
  defZ: number,
  defYaw: number,
  attX: number,
  attZ: number,
): boolean {
  if (zone === 'legs' || defenderStriking || guardWeight < DEFENSE.blockThreshold) return false;
  return isInFront(defX, defZ, defYaw, attX, attZ);
}

/** Damage multiplier from the defender's zone defence: 1.15 − defence/100 × 0.35. */
export function defenceFactor(attrs: FighterAttributes, zone: Zone): number {
  const d = zone === 'head' ? attrs.headDefense : zone === 'body' ? attrs.bodyDefense : attrs.legDefense;
  return 1.15 - (d / 100) * 0.35;
}
