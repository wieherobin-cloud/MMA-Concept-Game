import type { Combatant } from '../combat/Combatant';

/**
 * Scripted test opponent for Phase 2 (until the tactical AI arrives in Phase 4).
 * It reacts only to what has already happened (strike startup it can see), never to input.
 */
export type DummyMode = 'idle' | 'highGuard' | 'bodyGuard' | 'jabber' | 'dodger';

export const DUMMY_MODES: { id: DummyMode; label: string }[] = [
  { id: 'idle', label: 'Idle' },
  { id: 'highGuard', label: 'Holds high guard' },
  { id: 'bodyGuard', label: 'Holds body guard' },
  { id: 'jabber', label: 'Throws jabs' },
  { id: 'dodger', label: 'Dodges strikes' },
];

export class DummyController {
  mode: DummyMode = 'idle';
  private nextJab = 0;
  private slipLeft = true;
  private reactedTo = -Infinity;
  /** Seconds after seeing a strike start before the dummy reacts. */
  reactionDelay = 0.06;

  update(now: number, self: Combatant, opp: Combatant): void {
    const c = self.commands;
    c.guard = this.mode === 'highGuard' ? 'high' : this.mode === 'bodyGuard' ? 'body' : 'none';
    if (this.mode === 'jabber') {
      const d = Math.hypot(self.movement.x - opp.movement.x, self.movement.z - opp.movement.z);
      if (now >= this.nextJab && d < 1.5) {
        c.strike = 'jab';
        this.nextJab = now + 1.4;
      }
    } else if (this.mode === 'dodger') {
      const s = opp.strike;
      if (s.def && s.phase === 'startup' && s.lastStartTime !== this.reactedTo && now - s.lastStartTime >= this.reactionDelay) {
        this.reactedTo = s.lastStartTime;
        c.dodge = true;
        c.dodgeDir = s.def.id === 'jab' || s.def.id === 'cross' ? (this.slipLeft ? 'left' : 'right') : 'back';
        this.slipLeft = !this.slipLeft;
      }
    }
  }
}
