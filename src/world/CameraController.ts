import * as THREE from 'three';

/**
 * Broadcast-style third-person camera.
 *
 * - Sits on the side of the fighter line (perpendicular to it) so both fighters are
 *   visible in profile; it keeps whichever side it is already on (no flipping).
 * - Distance grows smoothly with fighter separation (base 7 m at 1.5 m separation).
 * - Height 3.5 m keeps it above the 1.75 m fence top and above fighters' heads,
 *   which is what prevents clipping through fence/fighters.
 * - All motion is exponentially damped (frame-rate independent), no shake, no snaps.
 */
export const CAMERA_TUNING = {
  height: 3.5,
  baseDistance: 7,
  minDistance: 6.2,
  maxDistance: 10.5,
  distancePerMetreSeparation: 0.9,
  fov: 45,
  lookHeight: 1.15,
  positionDamping: 2.6,
  targetDamping: 5,
  sideDamping: 1.1,
  /** Max angular speed of the camera orbit (rad/s). */
  maxSwingRate: 1.4,
  /** Fight-centre radius beyond which the camera prefers the arena-interior side. */
  fenceAwareRadius: 2.6,
  /** Keep the camera inside the empty ring between cage and stands. */
  maxRadiusFromCentre: 8.6,
  /** Extra distance in grappling (wider, steadier shot). Used from phase 5. */
  grappleDistanceBonus: 0.6,
};

function wrap(a: number): number {
  a = (a + Math.PI) % (Math.PI * 2);
  if (a < 0) a += Math.PI * 2;
  return a - Math.PI;
}

export class CameraController {
  readonly camera: THREE.PerspectiveCamera;
  private readonly position = new THREE.Vector3();
  private readonly lookTarget = new THREE.Vector3();
  private readonly desiredPos = new THREE.Vector3();
  private readonly desiredTarget = new THREE.Vector3();
  /** Unit vector (x,z) from fight centre towards camera, smoothed. */
  private sideAngle = 0;
  private sideX = 0;
  private sideZ = 1;
  private initialised = false;
  grappling = false;

  constructor(aspect: number) {
    this.camera = new THREE.PerspectiveCamera(CAMERA_TUNING.fov, aspect, 0.1, 120);
  }

  setAspect(aspect: number): void {
    this.camera.aspect = aspect;
    this.camera.updateProjectionMatrix();
  }

  /** Screen-relative input basis on the ground plane (no allocation). */
  getGroundBasis(outRight: { x: number; z: number }, outForward: { x: number; z: number }): void {
    // Actual view direction projected onto the ground.
    let fx = this.lookTarget.x - this.position.x;
    let fz = this.lookTarget.z - this.position.z;
    const len = Math.hypot(fx, fz);
    if (len < 1e-4) {
      fx = -this.sideX;
      fz = -this.sideZ;
    } else {
      fx /= len;
      fz /= len;
    }
    outForward.x = fx;
    outForward.z = fz;
    // right = forward × up  => (−fz, fx)
    outRight.x = -outForward.z;
    outRight.z = outForward.x;
  }

  update(dt: number, a: THREE.Vector3, b: THREE.Vector3): void {
    const T = CAMERA_TUNING;
    const midX = (a.x + b.x) * 0.5;
    const midZ = (a.z + b.z) * 0.5;
    let lx = b.x - a.x;
    let lz = b.z - a.z;
    const sep = Math.hypot(lx, lz);
    if (sep > 1e-4) {
      lx /= sep;
      lz /= sep;
    } else {
      lx = 1;
      lz = 0;
    }
    // Candidate camera sides: perpendicular to the fighter line (profile view).
    const candA = Math.atan2(-lz, lx);
    const candB = wrap(candA + Math.PI);
    // Hysteresis: keep the side the camera is already on...
    let target = Math.abs(wrap(candA - this.sideAngle)) <= Math.abs(wrap(candB - this.sideAngle)) ? candA : candB;
    // ...unless the fight is near the fence and that side would look through the fence.
    const midR = Math.hypot(midX, midZ);
    const nearFence = Math.min(1, Math.max(0, (midR - T.fenceAwareRadius) / 1.2));
    if (nearFence > 0.5) {
      const outward = (Math.sin(target) * midX + Math.cos(target) * midZ) / midR;
      if (outward > 0.2) target = wrap(target + Math.PI);
    }
    if (!this.initialised) {
      this.sideAngle = target;
    } else {
      const diff = wrap(target - this.sideAngle);
      const maxStep = T.maxSwingRate * dt;
      const step = Math.max(-maxStep, Math.min(maxStep, diff * (1 - Math.exp(-T.sideDamping * dt))));
      this.sideAngle = wrap(this.sideAngle + step);
    }
    this.sideX = Math.sin(this.sideAngle);
    this.sideZ = Math.cos(this.sideAngle);

    let dist = T.baseDistance + Math.max(0, sep - 1.5) * T.distancePerMetreSeparation;
    if (this.grappling) dist += T.grappleDistanceBonus;
    dist = Math.min(T.maxDistance, Math.max(T.minDistance, dist));

    let cxp = midX + this.sideX * dist;
    let czp = midZ + this.sideZ * dist;
    // Keep inside the ring between the cage and the stands.
    const r = Math.hypot(cxp, czp);
    if (r > T.maxRadiusFromCentre) {
      cxp *= T.maxRadiusFromCentre / r;
      czp *= T.maxRadiusFromCentre / r;
    }
    this.desiredPos.set(cxp, T.height, czp);
    this.desiredTarget.set(midX, T.lookHeight, midZ);

    if (!this.initialised) {
      this.position.copy(this.desiredPos);
      this.lookTarget.copy(this.desiredTarget);
      this.initialised = true;
    } else {
      this.position.lerp(this.desiredPos, 1 - Math.exp(-T.positionDamping * dt));
      this.lookTarget.lerp(this.desiredTarget, 1 - Math.exp(-T.targetDamping * dt));
    }
    this.camera.position.copy(this.position);
    this.camera.lookAt(this.lookTarget);
  }

  reset(): void {
    this.initialised = false;
  }
}
