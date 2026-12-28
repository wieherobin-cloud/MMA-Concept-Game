import type { CombatCommands } from '../combat/Combatant';
import type { StrikeId } from '../combat/StrikeSystem';
import type { FighterMovement } from '../fighter/FighterMovement';
import type { InputManager } from './InputManager';

/**
 * Keyboard → combat commands for the player.
 *
 *   J lead hand   K rear hand   N lead leg   M rear leg   V knee   B elbow
 *   hold Q: hooks / body kick     hold E: uppercuts / head kick     hold X: punches to the body
 *   Space high guard   C body guard   F dodge (+ A/D slip, S or none = pull back)
 */
export const PLAYER_KEYS = {
  lead: 'KeyJ', rear: 'KeyK', leadKick: 'KeyN', rearKick: 'KeyM', knee: 'KeyV', elbow: 'KeyB',
  hookMod: 'KeyQ', upperMod: 'KeyE', bodyMod: 'KeyX',
  highGuard: 'Space', bodyGuard: 'KeyC', dodge: 'KeyF',
};

export function resolvePlayerStrike(input: InputManager): StrikeId | null {
  const K = PLAYER_KEYS;
  const hook = input.isDown(K.hookMod);
  const upper = input.isDown(K.upperMod);
  if (input.wasPressed(K.lead)) return hook ? 'leadHook' : upper ? 'leadUppercut' : 'jab';
  if (input.wasPressed(K.rear)) return hook ? 'rearHook' : upper ? 'rearUppercut' : 'cross';
  if (input.wasPressed(K.leadKick)) return 'frontKick';
  if (input.wasPressed(K.rearKick)) return hook ? 'bodyKick' : upper ? 'headKick' : 'lowKick';
  if (input.wasPressed(K.knee)) return 'knee';
  if (input.wasPressed(K.elbow)) return 'elbow';
  return null;
}

/**
 * Write the player's commands for this step. `worldX/worldZ` is the current movement input
 * direction in world space (screen-relative), used to pick the dodge direction.
 */
export function writePlayerCommands(input: InputManager, cmd: CombatCommands, mv: FighterMovement, worldX: number, worldZ: number): void {
  const K = PLAYER_KEYS;
  cmd.strike = resolvePlayerStrike(input);
  cmd.body = input.isDown(K.bodyMod);
  cmd.guard = input.isDown(K.bodyGuard) ? 'body' : input.isDown(K.highGuard) ? 'high' : 'none';
  cmd.guardPressed = input.wasPressed(K.highGuard) || input.wasPressed(K.bodyGuard);
  cmd.dodge = input.wasPressed(K.dodge);
  if (cmd.dodge) {
    // Fighter-local components of the input: forward = (sin, cos), right = (−cos, sin).
    const f = worldX * Math.sin(mv.yaw) + worldZ * Math.cos(mv.yaw);
    const r = -worldX * Math.cos(mv.yaw) + worldZ * Math.sin(mv.yaw);
    cmd.dodgeDir = Math.abs(r) > 0.3 && Math.abs(r) >= Math.abs(f) ? (r > 0 ? 'right' : 'left') : 'back';
  }
}
