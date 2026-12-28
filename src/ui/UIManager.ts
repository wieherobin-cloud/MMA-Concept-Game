import type { CombatEvent, HudFighterView } from '../combat/CombatTypes';
import type { QualityLevel } from '../core/QualitySettings';
import type { Fighter } from '../fighter/Fighter';
import { CombatPopups, FighterBars } from './CombatHud';

export interface UICallbacks {
  onQualityChange(level: QualityLevel): void;
  onTogglePerf(): void;
  onToggleP2Control(enabled: boolean): void;
  onResetPositions(): void;
  /** Optional: debug opponent blocks automatically. */
  onToggleAutoBlock?(enabled: boolean): void;
}

/**
 * HTML/CSS overlay: fighter plates with combat bars, hit popups, controls help and dev
 * settings. Round timer and results are added in later phases.
 */
export class UIManager {
  private readonly root: HTMLElement;
  private readonly hud: HTMLDivElement;
  private readonly settings: HTMLDivElement;
  private readonly qualitySelect: HTMLSelectElement;
  private readonly p2Checkbox: HTMLInputElement;
  private readonly autoBlockCheckbox: HTMLInputElement;
  private readonly popups: CombatPopups;
  private redBars: FighterBars | null = null;
  private blueBars: FighterBars | null = null;

  constructor(root: HTMLElement, private readonly cb: UICallbacks) {
    this.root = root;
    this.hud = document.createElement('div');
    this.hud.className = 'hud';
    root.append(this.hud);
    this.popups = new CombatPopups(root);

    const help = document.createElement('div');
    help.className = 'help';
    help.innerHTML = `
      <div class="help-col">
        <div class="help-title">You (red)</div>
        <div><kbd>W</kbd><kbd>A</kbd><kbd>S</kbd><kbd>D</kbd> move · <kbd>Shift</kbd> fast</div>
        <div><kbd>J</kbd> jab · <kbd>K</kbd> cross · <kbd>U</kbd> lead hook</div>
        <div><kbd>I</kbd> rear hook · <kbd>O</kbd> uppercut</div>
        <div><kbd>N</kbd> leg · <kbd>M</kbd> body · <kbd>L</kbd> head kick</div>
        <div>hold <kbd>Q</kbd> punch body · hold <kbd>Space</kbd> block</div>
      </div>
      <div class="help-col">
        <div class="help-title">Opponent (debug)</div>
        <div><kbd>↑</kbd><kbd>←</kbd><kbd>↓</kbd><kbd>→</kbd> move</div>
        <div>Num <kbd>1</kbd><kbd>2</kbd><kbd>4</kbd><kbd>5</kbd><kbd>6</kbd> punches</div>
        <div>Num <kbd>7</kbd><kbd>8</kbd><kbd>9</kbd> kicks · <kbd>0</kbd> block</div>
        <div>Num <kbd>.</kbd> body level</div>
        <div><kbd>R</kbd> reset · <kbd>F3</kbd> perf panel</div>
      </div>`;
    root.append(help);

    this.settings = document.createElement('div');
    this.settings.className = 'settings';
    const ql = document.createElement('label');
    ql.textContent = 'Graphics ';
    this.qualitySelect = document.createElement('select');
    for (const q of ['low', 'medium', 'high'] as const) {
      const o = document.createElement('option');
      o.value = q;
      o.textContent = q[0].toUpperCase() + q.slice(1);
      this.qualitySelect.append(o);
    }
    this.qualitySelect.addEventListener('change', () => {
      this.cb.onQualityChange(this.qualitySelect.value as QualityLevel);
      this.qualitySelect.blur();
    });
    ql.append(this.qualitySelect);

    const pl = document.createElement('label');
    this.p2Checkbox = document.createElement('input');
    this.p2Checkbox.type = 'checkbox';
    this.p2Checkbox.checked = true;
    this.p2Checkbox.addEventListener('change', () => {
      this.cb.onToggleP2Control(this.p2Checkbox.checked);
      this.p2Checkbox.blur();
    });
    pl.append(this.p2Checkbox, ' Arrow keys move opponent');

    const al = document.createElement('label');
    this.autoBlockCheckbox = document.createElement('input');
    this.autoBlockCheckbox.type = 'checkbox';
    this.autoBlockCheckbox.checked = false;
    this.autoBlockCheckbox.addEventListener('change', () => {
      this.cb.onToggleAutoBlock?.(this.autoBlockCheckbox.checked);
      this.autoBlockCheckbox.blur();
    });
    al.append(this.autoBlockCheckbox, ' Opponent auto-block');

    const perfBtn = document.createElement('button');
    perfBtn.textContent = 'Perf panel';
    perfBtn.addEventListener('click', () => {
      this.cb.onTogglePerf();
      perfBtn.blur();
    });
    const resetBtn = document.createElement('button');
    resetBtn.textContent = 'Reset';
    resetBtn.addEventListener('click', () => {
      this.cb.onResetPositions();
      resetBtn.blur();
    });
    this.settings.append(ql, pl, al, perfBtn, resetBtn);
    root.append(this.settings);
  }

  setQuality(level: QualityLevel): void {
    this.qualitySelect.value = level;
  }

  /** (Re)builds both plates and their combat bars. Safe to call again on fighter change. */
  setFighters(red: Fighter, blue: Fighter): void {
    // Old plates hold no listeners; dropping them and the bar objects frees everything.
    this.hud.replaceChildren();
    this.redBars = null;
    this.blueBars = null;
    for (const f of [red, blue]) {
      const plate = document.createElement('div');
      plate.className = `plate plate-${f.corner}`;
      const name = document.createElement('div');
      name.className = 'plate-name';
      name.textContent = f.def.name;
      const arch = document.createElement('div');
      arch.className = 'plate-arch';
      arch.textContent = `${f.def.archetype} · ${f.corner === 'red' ? 'Red' : 'Blue'} corner`;
      plate.append(name, arch);
      const bars = new FighterBars(plate);
      if (f.corner === 'red') this.redBars = bars;
      else this.blueBars = bars;
      this.hud.append(plate);
    }
  }

  /** Called every render frame. Writes to the DOM only when a displayed value changes. */
  updateCombat(red: HudFighterView, blue: HudFighterView, nowMs: number): void {
    if (this.redBars) this.redBars.update(red, nowMs);
    if (this.blueBars) this.blueBars.update(blue, nowMs);
  }

  /** Short popup under the defender's plate for a hit or block (rare; pooled elements). */
  showCombatEvent(e: CombatEvent, attackerCorner: 'red' | 'blue'): void {
    this.popups.show(e, attackerCorner);
  }

  dispose(): void {
    this.redBars = null;
    this.blueBars = null;
    this.root.innerHTML = '';
  }
}
