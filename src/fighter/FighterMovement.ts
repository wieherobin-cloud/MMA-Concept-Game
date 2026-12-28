/**
 * Fixed-step fighter locomotion on the XZ plane (metres, seconds).
 *
 * - Velocity approaches a target velocity with limited acceleration/deceleration
 *   (no instant position changes, no animation-locked movement).
 * - Fighters automatically turn to face their opponent at a capped turn rate.
 * - Previous-step state is kept for interpolated rendering.
 *
 * Pure math: no Three.js objects, no per-step allocations.
 */
export const MOVE_TUNING = {
  forwardSpeed: 2.0,
  backwardSpeed: 1.7,
  lateralSpeed: 1.8,
  fastSpeed: 3.2,
  acceleration: 8,
  deceleration: 10,
  maxTurnRate: Math.PI * 2, // 360°/s
  bodyRadius: 0.34,
};

export interface MoveIntent {
  /** Desired world-space direction (x, z), magnitude 0..1. */
  x: number;
  z: number;
  fast: boolean;
}

/** Per-step modifiers supplied by other systems (stamina, leg damage, attack commitment). */
export interface MoveModifiers {
  speedMul: number;
  accelMul: number;
  /** False while committed to an attack: facing is frozen. */
  canRotate: boolean;
}

export const DEFAULT_MOVE_MODIFIERS: Readonly<MoveModifiers> = { speedMul: 1, accelMul: 1, canRotate: true };

const TWO_PI = Math.PI * 2;

export function wrapAngle(a: number): number {
  a = (a + Math.PI) % TWO_PI;
  if (a < 0) a += TWO_PI;
  return a - Math.PI;
}

export class FighterMovement {
  x = 0;
  z = 0;
  vx = 0;
  vz = 0;
  /** Facing angle: 0 = +Z. Forward vector = (sin yaw, cos yaw). */
  yaw = 0;
  prevX = 0;
  prevZ = 0;
  prevYaw = 0;

  /** Attribute-derived base speed multiplier. */
  attributeSpeedMul = 1;

  reset(x: number, z: number, yaw: number): void {
    this.x = this.prevX = x;
    this.z = this.prevZ = z;
    this.yaw = this.prevYaw = yaw;
    this.vx = this.vz = 0;
  }

  /** Forward component of velocity in the fighter's own frame. */
  get localForwardSpeed(): number {
    return this.vx * Math.sin(this.yaw) + this.vz * Math.cos(this.yaw);
  }

  /** Rightward component of velocity in the fighter's own frame. */
  get localRightSpeed(): number {
    // right = (-cos yaw, sin yaw)
    return -this.vx * Math.cos(this.yaw) + this.vz * Math.sin(this.yaw);
  }

  get speed(): number {
    return Math.hypot(this.vx, this.vz);
  }

  step(dt: number, intent: MoveIntent, targetX: number, targetZ: number, mods: Readonly<MoveModifiers> = DEFAULT_MOVE_MODIFIERS): void {
    this.prevX = this.x;
    this.prevZ = this.z;
    this.prevYaw = this.yaw;

    // 1. Face the opponent with a capped turn rate.
    if (mods.canRotate) {
      const dx = targetX - this.x;
      const dz = targetZ - this.z;
      if (dx * dx + dz * dz > 1e-6) {
        const desired = Math.atan2(dx, dz);
        const diff = wrapAngle(desired - this.yaw);
        const maxTurn = MOVE_TUNING.maxTurnRate * dt;
        this.yaw = wrapAngle(this.yaw + Math.max(-maxTurn, Math.min(maxTurn, diff)));
      }
    }

    // 2. Convert intent into a local-frame target velocity with direction-dependent speeds.
    const sinY = Math.sin(this.yaw);
    const cosY = Math.cos(this.yaw);
    let ix = intent.x;
    let iz = intent.z;
    const mag = Math.hypot(ix, iz);
    if (mag > 1) {
      ix /= mag;
      iz /= mag;
    }
    const f = ix * sinY + iz * cosY; // forward component
    const r = -ix * cosY + iz * sinY; // right component

    let fwdSpeed: number;
    let backSpeed: number;
    let latSpeed: number;
    if (intent.fast) {
      fwdSpeed = MOVE_TUNING.fastSpeed;
      backSpeed = MOVE_TUNING.fastSpeed * (MOVE_TUNING.backwardSpeed / MOVE_TUNING.forwardSpeed);
      latSpeed = MOVE_TUNING.fastSpeed * (MOVE_TUNING.lateralSpeed / MOVE_TUNING.forwardSpeed);
    } else {
      fwdSpeed = MOVE_TUNING.forwardSpeed;
      backSpeed = MOVE_TUNING.backwardSpeed;
      latSpeed = MOVE_TUNING.lateralSpeed;
    }
    const speedMul = this.attributeSpeedMul * mods.speedMul;
    const tf = f * (f >= 0 ? fwdSpeed : backSpeed) * speedMul;
    const tr = r * latSpeed * speedMul;
    const tvx = sinY * tf - cosY * tr;
    const tvz = cosY * tf + sinY * tr;

    // 3. Accelerate towards target velocity (accelerate when speeding up along the
    //    current direction, decelerate otherwise).
    const dvx = tvx - this.vx;
    const dvz = tvz - this.vz;
    const dvLen = Math.hypot(dvx, dvz);
    if (dvLen > 1e-9) {
      const targetSpeed = Math.hypot(tvx, tvz);
      const curSpeed = Math.hypot(this.vx, this.vz);
      const speedingUp = targetSpeed >= curSpeed && tvx * this.vx + tvz * this.vz >= 0;
      const rate = (speedingUp ? MOVE_TUNING.acceleration : MOVE_TUNING.deceleration) * mods.accelMul;
      const maxDelta = rate * dt;
      if (dvLen <= maxDelta) {
        this.vx = tvx;
        this.vz = tvz;
      } else {
        const k = maxDelta / dvLen;
        this.vx += dvx * k;
        this.vz += dvz * k;
      }
    }

    // 4. Integrate.
    this.x += this.vx * dt;
    this.z += this.vz * dt;
  }
}

/**
 * Push two fighters apart so their body circles do not overlap, and remove the
 * closing component of their velocities. Mass split is equal.
 */
export function separateFighters(a: FighterMovement, b: FighterMovement, minDist = MOVE_TUNING.bodyRadius * 2): void {
  let dx = b.x - a.x;
  let dz = b.z - a.z;
  let dist = Math.hypot(dx, dz);
  if (dist >= minDist) return;
  if (dist < 1e-6) {
    // Coincident: separate along +X (dx / dist must stay a unit vector).
    dx = 1e-6;
    dz = 0;
    dist = 1e-6;
  }
  const nx = dx / dist;
  const nz = dz / dist;
  const push = (minDist - dist) * 0.5;
  a.x -= nx * push;
  a.z -= nz * push;
  b.x += nx * push;
  b.z += nz * push;
  // Relative velocity along the normal: remove the approaching part.
  const rel = (b.vx - a.vx) * nx + (b.vz - a.vz) * nz;
  if (rel < 0) {
    const imp = rel * 0.5;
    a.vx += nx * imp;
    a.vz += nz * imp;
    b.vx -= nx * imp;
    b.vz -= nz * imp;
  }
}

/**
 * Separate two fighters and keep both inside the bounds. When the cage clamps one of them back
 * (pinned on the fence), the other one takes the rest of the correction, so the pair always
 * ends at least `minDist` apart unless both are pinned.
 */
export function separateFightersInBounds(
  a: FighterMovement,
  b: FighterMovement,
  bounds: OctagonBounds,
  minDist = MOVE_TUNING.bodyRadius * 2,
): void {
  separateFighters(a, b, minDist);
  bounds.constrain(a);
  bounds.constrain(b);
  for (let pass = 0; pass < 2; pass++) {
    const dx = b.x - a.x;
    const dz = b.z - a.z;
    const dist = Math.hypot(dx, dz);
    if (dist >= minDist - 1e-9 || dist < 1e-9) return;
    // Move the fighter with more room to the fence away from the other one.
    const moveB = bounds.distanceToFence(b.x, b.z) >= bounds.distanceToFence(a.x, a.z);
    const push = minDist - dist;
    const nx = dx / dist;
    const nz = dz / dist;
    if (moveB) {
      b.x += nx * push;
      b.z += nz * push;
      bounds.constrain(b);
    } else {
      a.x -= nx * push;
      a.z -= nz * push;
      bounds.constrain(a);
    }
  }
}

/** Regular octagon boundary with flat edges whose normals point at k × 45°. */
export class OctagonBounds {
  private readonly nx: Float64Array;
  private readonly nz: Float64Array;

  constructor(readonly inradius: number) {
    this.nx = new Float64Array(8);
    this.nz = new Float64Array(8);
    for (let i = 0; i < 8; i++) {
      const a = (i * Math.PI) / 4;
      this.nx[i] = Math.sin(a);
      this.nz[i] = Math.cos(a);
    }
  }

  get circumradius(): number {
    return this.inradius / Math.cos(Math.PI / 8);
  }

  /** Clamp a body circle of `radius` inside the octagon and kill outward velocity. */
  constrain(m: FighterMovement, radius = MOVE_TUNING.bodyRadius): void {
    const limit = this.inradius - radius;
    for (let i = 0; i < 8; i++) {
      const nx = this.nx[i];
      const nz = this.nz[i];
      const d = m.x * nx + m.z * nz;
      if (d > limit) {
        m.x -= nx * (d - limit);
        m.z -= nz * (d - limit);
        const vn = m.vx * nx + m.vz * nz;
        if (vn > 0) {
          m.vx -= nx * vn;
          m.vz -= nz * vn;
        }
      }
    }
  }

  /** Distance from point to the nearest fence edge (positive inside). */
  distanceToFence(x: number, z: number): number {
    let min = Infinity;
    for (let i = 0; i < 8; i++) {
      const d = this.inradius - (x * this.nx[i] + z * this.nz[i]);
      if (d < min) min = d;
    }
    return min;
  }
}
