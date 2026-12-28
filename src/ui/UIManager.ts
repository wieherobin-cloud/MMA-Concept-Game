import { DUMMY_MODES, type DummyMode } from '../ai/DummyController';
import type { QualityLevel } from '../core/QualitySettings';
import type { Fighter } from '../fighter/Fighter';

export interface UICallbacks {
  onQualityChange(level: QualityLevel): void;
  onTogglePerf(): void;
  onToggleP2Control(enabled: boolean): void;
  onResetPositions(): void;
  onDummyMode(mode: DummyMode): void;
}

interface PlateRefs {
  bars: Record<'head' | 'body' | 'legL' | 'legR' | 'stamina', HTMLDivElement>;
  last: Record<'head' | 'body' | 'legL' | 'legR' | 'stamina', number>;
  event: HTMLDivElement;
  eventUntil: number;
}

const BAR_KEYS = ['head', 'body', 'legL', 'legR'] as const;
const BAR_LABELS: Record<(typeof BAR_KEYS)[number], string> = { head: 'Head', body: 'Body', legL: 'L leg', legR: 'R leg' };

/**
 * HTML/CSS overlay: fighter plates with per-region health and stamina, an event line,
 * controls help and dev settings. The DOM is written at most 15 times per second and only
 * when a value changed.
 */
export class UIManager {
  private readonly root: HTMLElement;
  private readonly hud: HTMLDivElement;
  private readonly settings: HTMLDivElement;
  private readonly qualitySelect: HTMLSelectElement;
  private readonly p2Checkbox: HTMLInputElement;
  private plates: PlateRefs[] = [];
  private lastHudUpdate = 0;

  constructor(root: HTMLElement, private readonly cb: UICallbacks) {
    this.root = root;
    this.hud = document.createElement('div');
    this.hud.className = 'hud';
    root.append(this.hud);

    const help = document.createElement('div');
    help.className = 'help';
    help.innerHTML = `
      <div class="help-title">Controls</div>
      <div><kbd>W</kbd><kbd>A</kbd><kbd>S</kbd><kbd>D</kbd> move · <kbd>Shift</kbd> fast</div>
      <div><kbd>J</kbd> jab · <kbd>K</kbd> cross · <kbd>N</kbd> front kick · <kbd>M</kbd> low kick</div>
      <div>hold <kbd>Q</kbd> hooks / body kick · hold <kbd>E</kbd> uppercuts / head kick</div>
      <div><kbd>V</kbd> knee · <kbd>B</kbd> elbow · hold <kbd>X</kbd> punch to body</div>
      <div><kbd>Space</kbd> high guard · <kbd>C</kbd> body guard</div>
      <div><kbd>F</kbd> dodge: + sideways key = slip, otherwise pull back</div>
      <div><kbd>↑</kbd><kbd>←</kbd><kbd>↓</kbd><kbd>→</kbd> move opponent · <kbd>R</kbd> reset · <kbd>F3</kbd> perf</div>`;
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

    const dl = document.createElement('label');
    dl.textContent = 'Opponent ';
    const dummySelect = document.createElement('select');
    dummySelect.className = 'dummy-mode';
    for (const m of DUMMY_MODES) {
      const o = document.createElement('option');
      o.value = m.id;
      o.textContent = m.label;
      dummySelect.append(o);
    }
    dummySelect.addEventListener('change', () => {
      this.cb.onDummyMode(dummySelect.value as DummyMode);
      dummySelect.blur();
    });
    dl.append(dummySelect);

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
    this.settings.append(ql, dl, pl, perfBtn, resetBtn);
    root.append(this.settings);
  }

  setQuality(level: QualityLevel): void {
    this.qualitySelect.value = level;
  }

  setFighters(red: Fighter, blue: Fighter): void {
    this.hud.innerHTML = '';
    this.plates = [];
    for (const f of [red, blue]) {
      const plate = document.createElement('div');
      plate.className = `plate plate-${f.corner}`;
      const name = document.createElement('div');
      name.className = 'plate-name';
      name.textContent = f.def.name;
      const arch = document.createElement('div');
      arch.className = 'plate-arch';
      arch.textContent = `${f.def.archetype} · ${f.corner === 'red' ? 'Red' : 'Blue'} corner`;
      const regions = document.createElement('div');
      regions.className = 'regions';
      const bars = {} as PlateRefs['bars'];
      for (const k of BAR_KEYS) {
        const cell = document.createElement('div');
        cell.className = 'region';
        const label = document.createElement('span');
        label.textContent = BAR_LABELS[k];
        const track = document.createElement('div');
        track.className = 'bar-track';
        const fill = document.createElement('div');
        fill.className = 'bar-fill';
        track.append(fill);
        cell.append(label, track);
        regions.append(cell);
        bars[k] = fill;
      }
      const stam = document.createElement('div');
      stam.className = 'stamina';
      const stamLabel = document.createElement('span');
      stamLabel.textContent = 'Stamina';
      const stamTrack = document.createElement('div');
      stamTrack.className = 'bar-track';
      const stamFill = document.createElement('div');
      stamFill.className = 'bar-fill stamina-fill';
      stamTrack.append(stamFill);
      stam.append(stamLabel, stamTrack);
      bars.stamina = stamFill;
      const event = document.createElement('div');
      event.className = 'plate-event';
      plate.append(name, arch, regions, stam, event);
      this.hud.append(plate);
      this.plates.push({ bars, last: { head: -1, body: -1, legL: -1, legR: -1, stamina: -1 }, event, eventUntil: 0 });
    }
  }

  /** Show a short combat event line under a fighter's plate. */
  showEvent(index: 0 | 1, text: string, now: number, kind: 'hit' | 'block' | 'miss' | 'info' = 'info'): void {
    const p = this.plates[index];
    if (!p) return;
    p.event.textContent = text;
    p.event.className = `plate-event ev-${kind}`;
    p.eventUntil = now + 1.6;
  }

  update(now: number, red: Fighter, blue: Fighter): void {
    if (now - this.lastHudUpdate < 1 / 15) return;
    this.lastHudUpdate = now;
    const fs = [red, blue];
    for (let i = 0; i < this.plates.length; i++) {
      const p = this.plates[i];
      const c = fs[i].combat;
      for (const k of BAR_KEYS) this.writeBar(p, k, c.health[k]);
      this.writeBar(p, 'stamina', c.stamina.value);
      if (p.eventUntil > 0 && now > p.eventUntil) {
        p.event.textContent = '';
        p.eventUntil = 0;
      }
    }
  }

  private writeBar(p: PlateRefs, key: keyof PlateRefs['bars'], value: number): void {
    const v = Math.round(value);
    if (p.last[key] === v) return;
    p.last[key] = v;
    const el = p.bars[key];
    el.style.width = `${v}%`;
    if (key !== 'stamina') el.className = 'bar-fill ' + (v > 60 ? 'hp-ok' : v > 30 ? 'hp-warn' : 'hp-bad');
  }

  dispose(): void {
    this.root.innerHTML = '';
  }
}
