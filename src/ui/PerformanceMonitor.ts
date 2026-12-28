import type * as THREE from 'three';

export interface PerfStats {
  fps: number;
  avgFps: number;
  /** Lowest per-second FPS seen in the rolling window. */
  minFps: number;
  frameMs: number;
  /** p99 frame time in the rolling window (ms). */
  p99FrameMs: number;
  /** JS time per frame for animation+camera+renderer.render() submission (ms). Excludes fixed-step simulation. */
  cpuMs: number;
  /** Portion of cpuMs spent before renderer.render(): animation, camera, scene updates. */
  logicMs: number;
  drawCalls: number;
  triangles: number;
  geometries: number;
  textures: number;
  heapMB: number | null;
  frames: number;
  sessionAvgFps: number;
}

/** Span (ms) of the Avg FPS and p99 window, as the panel label says. */
const AVG_WINDOW_MS = 10000;
/** Ring size: holds 10 s of frames up to 240 FPS. */
const WINDOW = 2400;
/** CPU / logic timing ring size (frames). */
const CPU_WINDOW = 60;

/**
 * Lightweight in-game performance panel. Samples every frame into fixed ring buffers
 * (no allocation) and only touches the DOM 4 times per second.
 */
export class PerformanceMonitor {
  private readonly frameTimes = new Float32Array(WINDOW);
  private readonly sorted = new Float32Array(WINDOW);
  private readonly cpuTimes = new Float32Array(CPU_WINDOW);
  private readonly logicTimes = new Float32Array(CPU_WINDOW);
  /** Number of CPU ring slots written since the last reset. */
  private cpuFilled = 0;
  private index = 0;
  private filled = 0;
  private cpuIndex = 0;
  private lastFrame = -1;
  private lastDom = 0;
  private sessionFrames = 0;
  private sessionTime = 0;
  private secondFrames = 0;
  private secondTime = 0;
  private readonly secondFps: number[] = [];
  private readonly panel: HTMLDivElement;
  private readonly fields: Record<string, HTMLSpanElement> = {};
  private visible: boolean;
  readonly stats: PerfStats = {
    fps: 0, avgFps: 0, minFps: 0, frameMs: 0, p99FrameMs: 0, cpuMs: 0, logicMs: 0,
    drawCalls: 0, triangles: 0, geometries: 0, textures: 0, heapMB: null, frames: 0, sessionAvgFps: 0,
  };

  constructor(parent: HTMLElement, visible = true) {
    this.visible = visible;
    this.panel = document.createElement('div');
    this.panel.className = 'perf-panel';
    const rows: [string, string][] = [
      ['fps', 'FPS'], ['avgFps', 'Avg FPS (10s)'], ['minFps', 'Min 1s FPS'], ['frameMs', 'Frame ms'],
      ['p99FrameMs', 'p99 frame ms'], ['cpuMs', 'CPU ms'], ['logicMs', 'Anim+cam ms'], ['drawCalls', 'Draw calls'],
      ['triangles', 'Triangles'], ['geometries', 'Geometries'], ['textures', 'Textures'], ['heapMB', 'JS heap MB'],
    ];
    for (const [key, label] of rows) {
      const row = document.createElement('div');
      const l = document.createElement('span');
      l.className = 'perf-label';
      l.textContent = label;
      const v = document.createElement('span');
      v.className = 'perf-value';
      row.append(l, v);
      this.panel.append(row);
      this.fields[key] = v;
    }
    const hint = document.createElement('div');
    hint.className = 'perf-hint';
    hint.textContent = 'F3 / ` to toggle';
    this.panel.append(hint);
    parent.append(this.panel);
    this.panel.style.display = visible ? '' : 'none';
  }

  get isVisible(): boolean {
    return this.visible;
  }

  toggle(force?: boolean): void {
    this.visible = force ?? !this.visible;
    this.panel.style.display = this.visible ? '' : 'none';
  }

  /** Call once per rendered frame after renderer.render(). */
  frame(now: number, cpuMs: number, logicMs: number, renderer: THREE.WebGLRenderer): void {
    if (this.lastFrame >= 0) {
      const dt = now - this.lastFrame;
      this.frameTimes[this.index] = dt;
      this.index = (this.index + 1) % WINDOW;
      if (this.filled < WINDOW) this.filled++;
      this.sessionFrames++;
      this.sessionTime += dt;
      this.secondFrames++;
      this.secondTime += dt;
      if (this.secondTime >= 1000) {
        this.secondFps.push((this.secondFrames * 1000) / this.secondTime);
        if (this.secondFps.length > 10) this.secondFps.shift();
        this.secondFrames = 0;
        this.secondTime = 0;
      }
    }
    this.lastFrame = now;
    this.cpuTimes[this.cpuIndex] = cpuMs;
    this.logicTimes[this.cpuIndex] = logicMs;
    this.cpuIndex = (this.cpuIndex + 1) % this.cpuTimes.length;
    if (this.cpuFilled < CPU_WINDOW) this.cpuFilled++;

    const info = renderer.info;
    this.stats.drawCalls = info.render.calls;
    this.stats.triangles = info.render.triangles;

    if (now - this.lastDom >= 250) {
      this.lastDom = now;
      this.compute(renderer);
      if (this.visible) this.writeDom();
    }
  }

  private compute(renderer: THREE.WebGLRenderer): void {
    const s = this.stats;
    const n = this.filled;
    if (n === 0) return;
    // Recent FPS over the last ~0.5 s
    let recent = 0;
    let recentCount = 0;
    for (let i = 1; i <= n && recent < 500; i++) {
      recent += this.frameTimes[(this.index - i + WINDOW) % WINDOW];
      recentCount++;
    }
    s.fps = recent > 0 ? (recentCount * 1000) / recent : 0;
    // Avg FPS and p99 over the frames of the last AVG_WINDOW_MS (newest first), so the window
    // is 10 s at any frame rate.
    let total = 0;
    let m = 0;
    while (m < n && total < AVG_WINDOW_MS) {
      const ft = this.frameTimes[(this.index - 1 - m + WINDOW) % WINDOW];
      this.sorted[m] = ft;
      total += ft;
      m++;
    }
    s.avgFps = total > 0 ? (m * 1000) / total : 0;
    s.frameMs = recent / Math.max(1, recentCount);
    const view = this.sorted.subarray(0, m);
    view.sort();
    s.p99FrameMs = view[Math.min(m - 1, Math.floor(m * 0.99))];
    s.minFps = this.secondFps.length ? Math.min(...this.secondFps) : s.fps;
    let cpu = 0;
    let logic = 0;
    // Average only the slots written so far (unwritten slots are 0 and would read low).
    const cf = this.cpuFilled;
    for (let i = 0; i < cf; i++) {
      cpu += this.cpuTimes[i];
      logic += this.logicTimes[i];
    }
    s.cpuMs = cf > 0 ? cpu / cf : 0;
    s.logicMs = cf > 0 ? logic / cf : 0;
    s.geometries = renderer.info.memory.geometries;
    s.textures = renderer.info.memory.textures;
    const mem = (performance as Performance & { memory?: { usedJSHeapSize: number } }).memory;
    s.heapMB = mem ? mem.usedJSHeapSize / 1048576 : null;
    s.frames = this.sessionFrames;
    s.sessionAvgFps = this.sessionTime > 0 ? (this.sessionFrames * 1000) / this.sessionTime : 0;
  }

  private writeDom(): void {
    const s = this.stats;
    const f = this.fields;
    f.fps.textContent = s.fps.toFixed(0);
    f.fps.className = 'perf-value ' + (s.fps >= 55 ? 'ok' : s.fps >= 45 ? 'warn' : 'bad');
    f.avgFps.textContent = s.avgFps.toFixed(1);
    f.minFps.textContent = s.minFps.toFixed(0);
    f.frameMs.textContent = s.frameMs.toFixed(2);
    f.p99FrameMs.textContent = s.p99FrameMs.toFixed(1);
    f.cpuMs.textContent = s.cpuMs.toFixed(2);
    f.logicMs.textContent = s.logicMs.toFixed(2);
    f.drawCalls.textContent = String(s.drawCalls);
    f.triangles.textContent = s.triangles.toLocaleString();
    f.geometries.textContent = String(s.geometries);
    f.textures.textContent = String(s.textures);
    f.heapMB.textContent = s.heapMB === null ? 'n/a' : s.heapMB.toFixed(1);
  }

  resetWindow(): void {
    this.filled = 0;
    this.index = 0;
    this.secondFps.length = 0;
    // The next frame must not measure the pause before the reset.
    this.lastFrame = -1;
    this.secondFrames = 0;
    this.secondTime = 0;
    this.cpuFilled = 0;
    this.cpuIndex = 0;
  }

  dispose(): void {
    this.panel.remove();
  }
}
