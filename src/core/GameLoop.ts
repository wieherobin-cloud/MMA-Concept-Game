/**
 * Fixed-timestep game loop with interpolated rendering.
 *
 * Simulation (movement, combat, AI timers) always advances in exact 1/60 s steps,
 * independent of the display refresh rate. Rendering runs once per animation frame
 * and receives `alpha` (0..1), the fraction of a step that has elapsed since the
 * last simulation update, so visuals can interpolate between the previous and
 * current simulation states.
 */
export const FIXED_STEP = 1 / 60;
/** Longest real frame we will try to catch up on (prevents the spiral of death after tab switches). */
export const MAX_FRAME_TIME = 0.25;
/** Upper bound on simulation steps per rendered frame. */
export const MAX_STEPS_PER_FRAME = 6;

export type FixedUpdateFn = (dt: number) => void;
export type RenderFn = (alpha: number, frameDt: number) => void;

export class GameLoop {
  private accumulator = 0;
  private lastTime = -1;
  private rafId = 0;
  private running = false;
  /** Total simulation steps executed. Useful for tests and diagnostics. */
  stepCount = 0;
  /** Simulation steps dropped because a frame needed more than MAX_STEPS_PER_FRAME. */
  droppedSteps = 0;

  constructor(
    private readonly update: FixedUpdateFn,
    private readonly render: RenderFn,
  ) {}

  start(): void {
    if (this.running) return;
    this.running = true;
    this.lastTime = -1;
    this.rafId = requestAnimationFrame(this.frame);
  }

  stop(): void {
    this.running = false;
    cancelAnimationFrame(this.rafId);
  }

  private readonly frame = (timeMs: number): void => {
    if (!this.running) return;
    this.rafId = requestAnimationFrame(this.frame);
    this.tick(timeMs);
  };

  /** Advance the loop to the given timestamp (ms). Public so it can be driven deterministically in tests. */
  tick(timeMs: number): void {
    if (this.lastTime < 0) {
      this.lastTime = timeMs;
      this.render(1, 0);
      return;
    }
    let frameDt = (timeMs - this.lastTime) / 1000;
    this.lastTime = timeMs;
    if (frameDt < 0) frameDt = 0;
    if (frameDt > MAX_FRAME_TIME) frameDt = MAX_FRAME_TIME;

    this.accumulator += frameDt;
    let steps = 0;
    while (this.accumulator >= FIXED_STEP && steps < MAX_STEPS_PER_FRAME) {
      this.update(FIXED_STEP);
      this.accumulator -= FIXED_STEP;
      steps++;
      this.stepCount++;
    }
    if (this.accumulator >= FIXED_STEP) {
      // Could not keep up: drop whole steps but keep the fractional remainder for smooth interpolation.
      const dropped = Math.floor(this.accumulator / FIXED_STEP);
      this.droppedSteps += dropped;
      this.accumulator -= dropped * FIXED_STEP;
    }
    this.render(this.accumulator / FIXED_STEP, frameDt);
  }
}
