import type { CombatEvent, HealthZones, HudFighterView } from '../combat/CombatTypes';
import { STRIKES } from '../combat/StrikeData';
import { MAX_HEALTH } from '../fighter/FighterAttributes';

/**
 * Combat HUD pieces: per-fighter bars (built into a plate) and a pooled hit popup layer.
 *
 * Per-frame cost: values are quantised to permille (0..1000, i.e. 0.1 health at 100 max);
 * the DOM is only written when a quantised value changes, transforms come from a
 * pre-built string table (no string allocation), and classes are toggled only on state
 * changes. The damage trail is animated in JS from `nowMs`, so it is frame-rate independent.
 */

/** Pre-built `scaleX(..)` strings for 0..1000 permille: no per-frame string allocation. */
const SCALE_X: string[] = [];
for (let i = 0; i <= 1000; i++) SCALE_X.push(`scaleX(${(i / 1000).toFixed(3)})`);

/** Trail holds at the pre-damage value this long after the last hit, then catches up. */
const TRAIL_HOLD_MS = 600;
/** Exponential catch-up time constant of the trail after the hold. */
const TRAIL_TAU_MS = 90;
const STAMINA_LOW = 25;
const GUARD_ON = 0.5;

const HEALTH_KEYS = ['head', 'body', 'legL', 'legR'] as const;
type HealthKey = (typeof HEALTH_KEYS)[number];
const HEALTH_LABELS: Record<HealthKey, string> = { head: 'HEAD', body: 'BODY', legL: 'L LEG', legR: 'R LEG' };

/** Colour bucket from a permille value: 0 healthy .. 3 critical. */
function healthTier(pm: number): number {
  return pm > 650 ? 0 : pm > 400 ? 1 : pm > 200 ? 2 : 3;
}
const TIER_CLASSES = ['hp-ok', 'hp-mid', 'hp-low', 'hp-crit'];

function toPermille(v: number, max: number): number {
  const r = max > 0 ? v / max : 0;
  return r <= 0 ? 0 : r >= 1 ? 1000 : Math.round(r * 1000);
}

function div(cls: string, parent?: HTMLElement, text?: string): HTMLDivElement {
  const d = document.createElement('div');
  d.className = cls;
  if (text !== undefined) d.textContent = text;
  if (parent) parent.append(d);
  return d;
}

class HealthBar {
  private readonly fill: HTMLDivElement;
  private readonly trail: HTMLDivElement;
  /** Displayed (quantised) values; -1 forces the first write. */
  private shownFill = -1;
  private shownTrail = -1;
  private tier = -1;
  /** Trail value in permille (float while animating). */
  private trailValue = 1000;
  private lastValue = 1000;
  private holdUntil = 0;
  private lastNow = -1;

  constructor(parent: HTMLElement, label: string) {
    const row = div('cbar-row', parent);
    div('cbar-label', row, label);
    const track = div('cbar-track', row);
    this.trail = div('cbar-trail', track);
    this.fill = div('cbar-fill', track);
  }

  update(value: number, nowMs: number): void {
    const pm = toPermille(value, MAX_HEALTH);
    const dt = this.lastNow < 0 ? 0 : Math.max(0, nowMs - this.lastNow);
    this.lastNow = nowMs;

    if (pm < this.lastValue) {
      // New damage: keep the trail where it was and (re)start the hold.
      this.holdUntil = nowMs + TRAIL_HOLD_MS;
    }
    this.lastValue = pm;

    if (pm >= this.trailValue) {
      this.trailValue = pm; // healed / reset: no trail
    } else if (nowMs >= this.holdUntil) {
      const k = Math.exp(-dt / TRAIL_TAU_MS);
      this.trailValue = pm + (this.trailValue - pm) * k;
      if (this.trailValue - pm < 1) this.trailValue = pm;
    }

    if (pm !== this.shownFill) {
      this.shownFill = pm;
      this.fill.style.transform = SCALE_X[pm];
      const t = healthTier(pm);
      if (t !== this.tier) {
        if (this.tier >= 0) this.fill.classList.remove(TIER_CLASSES[this.tier]);
        this.fill.classList.add(TIER_CLASSES[t]);
        this.tier = t;
      }
    }
    const tr = Math.round(this.trailValue);
    if (tr !== this.shownTrail) {
      this.shownTrail = tr;
      this.trail.style.transform = SCALE_X[tr];
    }
  }
}

/** Bars inside one fighter plate. */
export class FighterBars {
  private readonly bars: Record<HealthKey, HealthBar>;
  private readonly staminaFill: HTMLDivElement;
  private readonly staminaRow: HTMLDivElement;
  private readonly guard: HTMLDivElement;
  private shownStamina = -1;
  private staminaLow = false;
  private guardOn = false;

  constructor(plate: HTMLElement) {
    const wrap = div('cbars', plate);
    const head = new HealthBar(wrap, HEALTH_LABELS.head);
    const body = new HealthBar(wrap, HEALTH_LABELS.body);
    const legs = div('cbar-legs', wrap);
    const legL = new HealthBar(legs, HEALTH_LABELS.legL);
    const legR = new HealthBar(legs, HEALTH_LABELS.legR);
    this.bars = { head, body, legL, legR };

    this.staminaRow = div('cbar-row cbar-stamina', wrap);
    div('cbar-label', this.staminaRow, 'STA');
    const track = div('cbar-track', this.staminaRow);
    this.staminaFill = div('cbar-fill', track);
    this.guard = div('guard', this.staminaRow, 'GUARD');
  }

  update(v: HudFighterView, nowMs: number): void {
    const h: Readonly<HealthZones> = v.health;
    for (let i = 0; i < HEALTH_KEYS.length; i++) {
      const k = HEALTH_KEYS[i];
      this.bars[k].update(h[k], nowMs);
    }

    const pm = toPermille(v.stamina, v.maxStamina);
    if (pm !== this.shownStamina) {
      this.shownStamina = pm;
      this.staminaFill.style.transform = SCALE_X[pm];
    }
    const low = v.stamina < STAMINA_LOW;
    if (low !== this.staminaLow) {
      this.staminaLow = low;
      this.staminaRow.classList.toggle('low', low);
    }
    const g = v.block > GUARD_ON;
    if (g !== this.guardOn) {
      this.guardOn = g;
      this.guard.classList.toggle('on', g);
    }
  }
}

const POPUP_POOL = 6;
const POPUP_ROWS = 3;

interface Popup {
  el: HTMLDivElement;
  tag: HTMLSpanElement;
  name: HTMLSpanElement;
  dmg: HTMLSpanElement;
}

/**
 * Hit/block popups under the defender's plate. A fixed pool of elements is reused
 * round-robin; the DOM never grows.
 */
export class CombatPopups {
  readonly layer: HTMLDivElement;
  private readonly pool: Popup[] = [];
  private next = 0;
  private readonly rowCounter = { red: 0, blue: 0 };

  constructor(parent: HTMLElement) {
    this.layer = div('cpopups', parent);
    for (let i = 0; i < POPUP_POOL; i++) {
      const el = div('cpopup', this.layer);
      const tag = document.createElement('span');
      tag.className = 'cpopup-tag';
      const name = document.createElement('span');
      name.className = 'cpopup-name';
      const dmg = document.createElement('span');
      dmg.className = 'cpopup-dmg';
      el.append(tag, name, dmg);
      this.pool.push({ el, tag, name, dmg });
    }
  }

  show(e: CombatEvent, attackerCorner: 'red' | 'blue'): void {
    const defender = attackerCorner === 'red' ? 'blue' : 'red';
    const p = this.pool[this.next];
    this.next = (this.next + 1) % POPUP_POOL;
    const row = this.rowCounter[defender]++ % POPUP_ROWS;

    const blocked = e.type === 'blocked';
    p.tag.textContent = blocked ? 'BLOCKED' : e.counter ? 'COUNTER' : '';
    p.name.textContent = STRIKES[e.strike].name;
    p.dmg.textContent = e.damage > 0 ? `-${e.damage.toFixed(1)}` : '';

    const el = p.el;
    el.className = 'cpopup';
    // Restart the CSS animation (rare event, a forced style flush is acceptable here).
    void el.offsetWidth;
    el.className =
      `cpopup show side-${defender} row-${row}` +
      (blocked ? ' blocked' : '') +
      (e.counter ? ' counter' : '');
  }
}
