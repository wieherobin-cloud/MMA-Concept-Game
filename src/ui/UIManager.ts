import type { QualityLevel } from '../core/QualitySettings';
import type { Fighter } from '../fighter/Fighter';

export interface UICallbacks {
  onQualityChange(level: QualityLevel): void;
  onTogglePerf(): void;
  onToggleP2Control(enabled: boolean): void;
  onResetPositions(): void;
}

/**
 * HTML/CSS overlay. Phase 1: fighter name plates, controls help and dev settings.
 * Damage/stamina bars, round timer and results are added in later phases.
 */
export class UIManager {
  private readonly root: HTMLElement;
  private readonly hud: HTMLDivElement;
  private readonly settings: HTMLDivElement;
  private readonly qualitySelect: HTMLSelectElement;
  private readonly p2Checkbox: HTMLInputElement;

  constructor(root: HTMLElement, private readonly cb: UICallbacks) {
    this.root = root;
    this.hud = document.createElement('div');
    this.hud.className = 'hud';
    root.append(this.hud);

    const help = document.createElement('div');
    help.className = 'help';
    help.innerHTML = `
      <div class="help-title">Controls</div>
      <div><kbd>W</kbd><kbd>A</kbd><kbd>S</kbd><kbd>D</kbd> move (screen-relative)</div>
      <div><kbd>Shift</kbd> fast movement</div>
      <div><kbd>↑</kbd><kbd>←</kbd><kbd>↓</kbd><kbd>→</kbd> move opponent (debug)</div>
      <div><kbd>R</kbd> reset positions · <kbd>F3</kbd> perf panel</div>`;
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
    this.settings.append(ql, pl, perfBtn, resetBtn);
    root.append(this.settings);
  }

  setQuality(level: QualityLevel): void {
    this.qualitySelect.value = level;
  }

  setFighters(red: Fighter, blue: Fighter): void {
    this.hud.innerHTML = '';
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
      this.hud.append(plate);
    }
  }

  dispose(): void {
    this.root.innerHTML = '';
  }
}
