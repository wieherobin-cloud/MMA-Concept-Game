import { Game } from './core/Game';

const container = document.getElementById('app')!;
const uiRoot = document.getElementById('ui-root')!;

const game = new Game(container, uiRoot);
game.start();

// Debug handle for automated tests and console inspection (?debug or dev server).
if (import.meta.env.DEV || new URLSearchParams(location.search).has('debug')) {
  (window as unknown as { __mma: Game }).__mma = game;
}
