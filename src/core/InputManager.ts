/**
 * Keyboard input. Exactly one keydown and one keyup listener are registered for the
 * lifetime of the manager; state is polled by the fixed-step simulation.
 */
const GAME_KEYS = new Set([
  'KeyW', 'KeyA', 'KeyS', 'KeyD', 'ShiftLeft', 'ShiftRight', 'Space',
  'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight',
]);

export class InputManager {
  private readonly down = new Set<string>();
  /** Keys pressed (not repeats) since the last clearPressed(): edge input for the fixed step. */
  private readonly pressed = new Set<string>();
  private readonly pressedListeners = new Map<string, () => void>();

  constructor(private readonly target: Window = window) {
    target.addEventListener('keydown', this.onKeyDown);
    target.addEventListener('keyup', this.onKeyUp);
    target.addEventListener('blur', this.onBlur);
  }

  isDown(code: string): boolean {
    return this.down.has(code);
  }

  /** True if the key was pressed since the last clearPressed(). */
  wasPressed(code: string): boolean {
    return this.pressed.has(code);
  }

  /** Call after each fixed simulation step that consumed edge input. */
  clearPressed(): void {
    this.pressed.clear();
  }

  /** Register a one-shot action fired on key press (not repeat). One handler per key. */
  onPress(code: string, handler: () => void): void {
    this.pressedListeners.set(code, handler);
  }

  /**
   * Movement axes from a key set, written into `out` to avoid allocation.
   * x = screen right, y = screen up/away. Magnitude is normalised to <= 1.
   */
  readMoveAxes(
    out: { x: number; y: number },
    up: string, down: string, left: string, right: string,
  ): void {
    let x = 0;
    let y = 0;
    if (this.down.has(right)) x += 1;
    if (this.down.has(left)) x -= 1;
    if (this.down.has(up)) y += 1;
    if (this.down.has(down)) y -= 1;
    const len = Math.hypot(x, y);
    if (len > 1) {
      x /= len;
      y /= len;
    }
    out.x = x;
    out.y = y;
  }

  dispose(): void {
    this.target.removeEventListener('keydown', this.onKeyDown);
    this.target.removeEventListener('keyup', this.onKeyUp);
    this.target.removeEventListener('blur', this.onBlur);
    this.down.clear();
    this.pressed.clear();
    this.pressedListeners.clear();
  }

  private readonly onKeyDown = (e: KeyboardEvent): void => {
    const target = e.target as HTMLElement | null;
    if (target && (target.tagName === 'INPUT' || target.tagName === 'SELECT' || target.tagName === 'TEXTAREA')) return;
    if (GAME_KEYS.has(e.code)) e.preventDefault();
    if (!e.repeat) {
      this.pressed.add(e.code);
      const handler = this.pressedListeners.get(e.code);
      if (handler) handler();
    }
    this.down.add(e.code);
  };

  private readonly onKeyUp = (e: KeyboardEvent): void => {
    this.down.delete(e.code);
  };

  private readonly onBlur = (): void => {
    this.down.clear();
  };
}
