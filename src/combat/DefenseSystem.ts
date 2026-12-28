/**
 * Defense (spec part 6): high guard, body guard and evasive dodges. Pure logic.
 *
 * - Guards ramp up over GUARD_RAISE_S: a guard raised at the last moment blocks less.
 * - Guards are directional: high guard protects the head (and a little of the body),
 *   body guard protects the body; neither protects the legs. Blocking never removes all damage.
 * - Dodges are not invincibility frames: they physically move the head (and some of the torso)
 *   out of the strike's path, so timing and direction matter. A slip into a hook still gets hit.
 */
export type GuardType = 'none' | 'high' | 'body';
export type DodgeDir = 'left' | 'right' | 'back';

export const DEFENSE_TUNING = {
  highBlockReduction: 0.65,
  bodyBlockReduction: 0.6,
  /** High guard partly covers the body (arms in the way). */
  highGuardBodyReduction: 0.2,
  guardRaiseS: 0.08,
  guardLowerS: 0.1,
  guardMoveSpeedMul: 0.75,
  /** Attacks from outside this half-angle of the defender's facing are not blocked. */
  guardArcRad: (80 * Math.PI) / 180,
  dodgeInS: 0.07,
  dodgeHoldS: 0.16,
  dodgeOutS: 0.09,
  dodgeCooldownS: 0.35,
  slipHeadOffset: 0.28,
  pullHeadOffset: 0.3,
  /** Body displacement during a dodge (m). */
  slipStep: 0.12,
  pullStep: 0.15,
  /** After an attack whiffs against a dodge, the defender's counter window (s). */
  counterWindowS: 0.45,
};

export class DefenseState {
  /** Guard requested this step. */
  guard: GuardType = 'none';
  /** Which guard is (or was last) up, and how far it is raised (0..1). */
  guardShape: GuardType = 'none';
  guardLevel = 0;

  dodgeDir: DodgeDir = 'back';
  /** Time since the dodge started; < 0 when no dodge is active. */
  dodgeT = -1;
  cooldownUntil = -Infinity;
  /** Counter opportunity after a successful evade. */
  counterUntil = -Infinity;
  /** Dodge history by direction (for AI pattern learning). */
  readonly dodgeCounts: Record<DodgeDir, number> = { left: 0, right: 0, back: 0 };
  lastDodgeDir: DodgeDir | null = null;
  /** Set when the current dodge overlapped an opponent's active window. */
  dodgeOverlappedActive = false;

  get dodging(): boolean {
    return this.dodgeT >= 0;
  }

  get dodgeTotal(): number {
    return DEFENSE_TUNING.dodgeInS + DEFENSE_TUNING.dodgeHoldS + DEFENSE_TUNING.dodgeOutS;
  }

  /** 0..1 displacement curve of the current dodge. */
  dodgeAmount(t = this.dodgeT): number {
    if (t < 0) return 0;
    const D = DEFENSE_TUNING;
    if (t < D.dodgeInS) return smooth(t / D.dodgeInS);
    if (t < D.dodgeInS + D.dodgeHoldS) return 1;
    const o = (t - D.dodgeInS - D.dodgeHoldS) / D.dodgeOutS;
    return o >= 1 ? 0 : 1 - smooth(o);
  }

  canDodge(now: number): boolean {
    return this.dodgeT < 0 && now >= this.cooldownUntil;
  }

  startDodge(dir: DodgeDir): void {
    this.dodgeDir = dir;
    this.dodgeT = 0;
    this.dodgeCounts[dir]++;
    this.lastDodgeDir = dir;
    this.dodgeOverlappedActive = false;
  }

  /** Local head offset (x = fighter's left, z = forward) from the dodge. */
  headOffsetX(t = this.dodgeT): number {
    const a = this.dodgeAmount(t);
    if (this.dodgeDir === 'left') return DEFENSE_TUNING.slipHeadOffset * a;
    if (this.dodgeDir === 'right') return -DEFENSE_TUNING.slipHeadOffset * a;
    return 0;
  }

  headOffsetZ(t = this.dodgeT): number {
    return this.dodgeDir === 'back' ? -DEFENSE_TUNING.pullHeadOffset * this.dodgeAmount(t) : 0;
  }

  /** Body displacement velocity factor of the dodge this step (fraction of the step distance per second). */
  dodgeStepRate(): number {
    // The step is taken during the "in" phase only.
    return this.dodgeT >= 0 && this.dodgeT < DEFENSE_TUNING.dodgeInS ? 1 / DEFENSE_TUNING.dodgeInS : 0;
  }

  /** Advance guard and dodge timers. */
  step(dt: number, now: number, guardAllowed: boolean): void {
    const D = DEFENSE_TUNING;
    const want = guardAllowed ? this.guard : 'none';
    if (want !== 'none') {
      if (this.guardShape !== want) {
        // Switching guard shape lowers the current one first (no instant switch).
        this.guardLevel = Math.max(0, this.guardLevel - dt / D.guardLowerS);
        if (this.guardLevel === 0) this.guardShape = want;
      } else {
        this.guardLevel = Math.min(1, this.guardLevel + dt / D.guardRaiseS);
      }
    } else {
      this.guardLevel = Math.max(0, this.guardLevel - dt / D.guardLowerS);
    }
    if (this.dodgeT >= 0) {
      this.dodgeT += dt;
      if (this.dodgeT >= this.dodgeTotal) {
        this.dodgeT = -1;
        this.cooldownUntil = now + D.dodgeCooldownS;
      }
    }
  }

  /**
   * Fraction of damage removed by the guard for a hit on `region`, given the attack's
   * angle relative to the defender's facing.
   */
  blockReduction(region: 'head' | 'body' | 'leg', attackAngle: number): number {
    if (this.guardLevel <= 0 || Math.abs(attackAngle) > DEFENSE_TUNING.guardArcRad) return 0;
    const D = DEFENSE_TUNING;
    let r = 0;
    if (this.guardShape === 'high') r = region === 'head' ? D.highBlockReduction : region === 'body' ? D.highGuardBodyReduction : 0;
    else if (this.guardShape === 'body') r = region === 'body' ? D.bodyBlockReduction : 0;
    return r * this.guardLevel;
  }

  reset(): void {
    this.guard = 'none';
    this.guardShape = 'none';
    this.guardLevel = 0;
    this.dodgeT = -1;
    this.cooldownUntil = -Infinity;
    this.counterUntil = -Infinity;
    this.dodgeCounts.left = this.dodgeCounts.right = this.dodgeCounts.back = 0;
    this.lastDodgeDir = null;
  }
}

function smooth(t: number): number {
  t = t < 0 ? 0 : t > 1 ? 1 : t;
  return t * t * (3 - 2 * t);
}
