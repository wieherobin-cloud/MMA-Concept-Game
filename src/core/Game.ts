import * as THREE from 'three';
import { CombatSystem } from '../combat/CombatSystem';
import type { StrikeId } from '../combat/CombatTypes';
import {
  DEBUG_BLOCK_KEY,
  DEBUG_BODY_LEVEL_KEY,
  DEBUG_STRIKE_KEYS,
  PLAYER_BLOCK_KEY,
  PLAYER_BODY_LEVEL_KEY,
  PLAYER_STRIKE_KEYS,
} from '../combat/StrikeData';
import { Fighter } from '../fighter/Fighter';
import { ARCHETYPES, type ArchetypeId } from '../fighter/FighterAttributes';
import { separateFightersInBounds } from '../fighter/FighterMovement';
import { PerformanceMonitor } from '../ui/PerformanceMonitor';
import { UIManager } from '../ui/UIManager';
import { Arena } from '../world/Arena';
import { CameraController } from '../world/CameraController';
import { GameLoop } from './GameLoop';
import { InputManager } from './InputManager';
import { QUALITY_PRESETS, type QualityLevel, type QualityPreset, loadQuality, saveQuality } from './QualitySettings';

const START_SEPARATION = 3.0;

/**
 * Composition root: owns renderer, scene, systems and the fixed-step loop.
 * Phase 1: arena, two fighters, movement, camera, performance monitoring.
 * Phase 2: striking, hit detection, blocking, health and stamina (CombatSystem).
 */
export class Game {
  renderer!: THREE.WebGLRenderer;
  readonly scene = new THREE.Scene();
  readonly cameraCtl: CameraController;
  readonly arena: Arena;
  readonly input: InputManager;
  readonly perf: PerformanceMonitor;
  readonly ui: UIManager;
  readonly loop: GameLoop;
  readonly fighterMaterial: THREE.MeshStandardMaterial;
  red!: Fighter;
  blue!: Fighter;
  quality: QualityPreset;
  p2Manual = true;
  /** Debug: the opponent holds its guard up permanently. */
  autoBlock = false;
  readonly combat = new CombatSystem();
  /** Running totals of combat events (for tests and debugging). */
  readonly combatStats = { hits: 0, blocked: 0 };
  /** Elapsed simulation time (s). */
  simTime = 0;

  private readonly hemi: THREE.HemisphereLight;
  private readonly key: THREE.DirectionalLight;
  private readonly fill: THREE.DirectionalLight;
  private readonly axes = { x: 0, y: 0 };
  private readonly basisR = { x: 0, z: 0 };
  /** Antialias value the current renderer was REQUESTED with (the granted value may differ). */
  private rendererAntialias = false;
  private readonly basisF = { x: 0, z: 0 };
  private readonly posA = new THREE.Vector3();
  private readonly posB = new THREE.Vector3();
  private renderTime = 0;

  constructor(private readonly container: HTMLElement, uiRoot: HTMLElement) {
    this.quality = QUALITY_PRESETS[loadQuality()];
    this.createRenderer();

    this.scene.background = new THREE.Color(0x07070a);
    this.scene.fog = new THREE.Fog(0x07070a, 16, 40);

    // Lights: hemisphere (ambient) + 1 shadow-casting key + optional fill = max 3.
    this.hemi = new THREE.HemisphereLight(0xc9d4ff, 0x1a1410, 0.9);
    this.key = new THREE.DirectionalLight(0xfff3e0, 2.6);
    this.key.position.set(1.5, 12, 2.5);
    this.key.target.position.set(0, 0, 0);
    this.key.castShadow = true;
    const sc = this.key.shadow.camera;
    sc.left = sc.bottom = -6;
    sc.right = sc.top = 6;
    sc.near = 4;
    sc.far = 20;
    this.key.shadow.bias = -0.0005;
    this.key.shadow.normalBias = 0.02;
    this.fill = new THREE.DirectionalLight(0x9fb8ff, 0.8);
    this.fill.position.set(-6, 5, -8);
    this.scene.add(this.hemi, this.key, this.key.target, this.fill);

    this.arena = new Arena(this.quality);
    this.scene.add(this.arena.group);

    this.fighterMaterial = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.62, metalness: 0.0 });

    this.cameraCtl = new CameraController(container.clientWidth / Math.max(1, container.clientHeight));
    this.input = new InputManager();
    this.perf = new PerformanceMonitor(uiRoot, true);
    this.ui = new UIManager(uiRoot, {
      onQualityChange: (q) => this.setQuality(q),
      onTogglePerf: () => this.perf.toggle(),
      onToggleP2Control: (on) => (this.p2Manual = on),
      onResetPositions: () => this.resetFight(),
      onToggleAutoBlock: (on) => (this.autoBlock = on),
    });
    this.ui.setQuality(this.quality.level);

    this.input.onPress('F3', () => this.perf.toggle());
    this.input.onPress('Backquote', () => this.perf.toggle());
    this.input.onPress('KeyR', () => this.resetFight());
    // Strike keys are edges: queue the strike for the next fixed step.
    for (const [code, id] of Object.entries(PLAYER_STRIKE_KEYS)) {
      this.input.onPress(code, () => this.queueStrike(this.red, id));
    }
    for (const [code, id] of Object.entries(DEBUG_STRIKE_KEYS)) {
      this.input.onPress(code, () => {
        if (this.p2Manual) this.queueStrike(this.blue, id);
      });
    }

    this.setFighters('striker', 'wrestler');
    this.applyQuality();

    window.addEventListener('resize', this.onResize);
    this.onResize();
    this.loop = new GameLoop(this.fixedUpdate, this.render);
  }

  start(): void {
    this.loop.start();
  }

  setFighters(redId: ArchetypeId, blueId: ArchetypeId): void {
    if (this.red) this.red.dispose();
    if (this.blue) this.blue.dispose();
    this.red = new Fighter(ARCHETYPES[redId], 'red', this.fighterMaterial);
    this.blue = new Fighter(ARCHETYPES[blueId], 'blue', this.fighterMaterial);
    this.scene.add(this.red.object, this.blue.object);
    this.ui.setFighters(this.red, this.blue);
    this.resetFight();
  }

  /** Reset positions, health, stamina and any strike in progress. */
  resetFight(): void {
    this.red.resetCombat();
    this.blue.resetCombat();
    this.combat.reset(this.red, this.blue);
    this.resetPositions();
  }

  private queueStrike(f: Fighter, id: StrikeId): void {
    f.commands.strike = id;
  }

  resetPositions(): void {
    this.red.movement.reset(-START_SEPARATION / 2, 0, Math.PI / 2);
    this.blue.movement.reset(START_SEPARATION / 2, 0, -Math.PI / 2);
    this.cameraCtl.reset();
  }

  setQuality(level: QualityLevel): void {
    this.quality = QUALITY_PRESETS[level];
    saveQuality(level);
    this.ui.setQuality(level);
    this.applyQuality();
    this.perf.resetWindow();
  }

  private createRenderer(): void {
    const r = new THREE.WebGLRenderer({ antialias: this.quality.antialias, powerPreference: 'high-performance' });
    this.rendererAntialias = this.quality.antialias;
    r.outputColorSpace = THREE.SRGBColorSpace;
    r.toneMapping = THREE.ACESFilmicToneMapping;
    r.toneMappingExposure = 1.05;
    r.shadowMap.enabled = true;
    r.info.autoReset = true;
    this.container.append(r.domElement);
    this.renderer = r;
  }

  private applyQuality(): void {
    const q = this.quality;
    // Antialias is a context-creation flag; recreate the renderer only when the requested value
    // changes (compare with the request, not with what the context granted: a device without
    // MSAA never grants it, which would recreate the renderer on every quality change).
    if (this.rendererAntialias !== q.antialias) {
      this.renderer.dispose();
      this.renderer.domElement.remove();
      this.createRenderer();
      this.onResize();
    }
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, q.maxPixelRatio));
    this.renderer.shadowMap.type = THREE.PCFShadowMap;
    this.key.shadow.radius = q.shadowRadius;
    this.renderer.shadowMap.enabled = q.shadows;
    this.key.castShadow = q.shadows;
    if (this.key.shadow.mapSize.x !== q.shadowMapSize) {
      this.key.shadow.mapSize.set(q.shadowMapSize, q.shadowMapSize);
      if (this.key.shadow.map) {
        this.key.shadow.map.dispose();
        this.key.shadow.map = null;
      }
    }
    this.fill.visible = q.fillLight;
    this.arena.setQuality(q);
    this.scene.traverse((o) => {
      const m = (o as THREE.Mesh).material as THREE.Material | undefined;
      if (m) m.needsUpdate = true;
    });
  }

  private readonly onResize = (): void => {
    const w = this.container.clientWidth;
    const h = this.container.clientHeight;
    // A hidden or collapsed container has no size to follow: keep the current size.
    if (w === 0 || h === 0) return;
    this.renderer.setSize(w, h);
    this.cameraCtl.setAspect(w / Math.max(1, h));
  };

  // ---------------------------------------------------------------------------
  private readonly fixedUpdate = (dt: number): void => {
    this.simTime += dt;
    const input = this.input;
    this.cameraCtl.getGroundBasis(this.basisR, this.basisF);

    // Player (red): WASD, screen-relative.
    input.readMoveAxes(this.axes, 'KeyW', 'KeyS', 'KeyA', 'KeyD');
    this.writeIntent(this.red, this.axes.x, this.axes.y, input.isDown('ShiftLeft') || input.isDown('ShiftRight'));

    // Opponent (blue): debug arrow keys until the AI arrives in phase 4.
    if (this.p2Manual) {
      input.readMoveAxes(this.axes, 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight');
      this.writeIntent(this.blue, this.axes.x, this.axes.y, input.isDown('ControlRight'));
    } else {
      this.writeIntent(this.blue, 0, 0, false);
    }

    this.red.commands.block = input.isDown(PLAYER_BLOCK_KEY);
    this.red.commands.bodyLevel = input.isDown(PLAYER_BODY_LEVEL_KEY);
    this.blue.commands.block = this.autoBlock || (this.p2Manual && input.isDown(DEBUG_BLOCK_KEY));
    this.blue.commands.bodyLevel = this.p2Manual && input.isDown(DEBUG_BODY_LEVEL_KEY);

    // Combat before movement: strike state machines, stamina, guard and movement modifiers.
    this.combat.preStep(dt, this.red, this.blue);

    this.red.fixedUpdate(dt, this.blue);
    this.blue.fixedUpdate(dt, this.red);
    separateFightersInBounds(this.red.movement, this.blue.movement, this.arena.bounds);

    // Combat after movement: hit detection against the final positions of this step.
    this.combat.postStep(dt, this.red, this.blue);
    const events = this.combat.events;
    for (let i = 0; i < events.length; i++) {
      const e = events[i];
      if (e.type === 'hit') this.combatStats.hits++;
      else this.combatStats.blocked++;
      this.ui.showCombatEvent(e, e.attacker === 0 ? 'red' : 'blue');
    }
  };

  private writeIntent(f: Fighter, sx: number, sy: number, fast: boolean): void {
    const R = this.basisR;
    const F = this.basisF;
    f.intent.x = R.x * sx + F.x * sy;
    f.intent.z = R.z * sx + F.z * sy;
    f.intent.fast = fast;
  }

  private readonly render = (alpha: number, frameDt: number): void => {
    const t0 = performance.now();
    this.renderTime += frameDt;
    this.red.render(alpha, frameDt);
    this.blue.render(alpha, frameDt);
    this.cameraCtl.update(frameDt, this.red.getRenderPosition(this.posA), this.blue.getRenderPosition(this.posB));
    this.arena.update(this.renderTime);
    const t1 = performance.now();
    this.renderer.render(this.scene, this.cameraCtl.camera);
    const t2 = performance.now();
    this.ui.updateCombat(this.red, this.blue, t2);
    this.perf.frame(t2, t2 - t0, t1 - t0, this.renderer);
  };

  dispose(): void {
    this.loop.stop();
    window.removeEventListener('resize', this.onResize);
    this.input.dispose();
    this.red.dispose();
    this.blue.dispose();
    this.arena.dispose();
    this.fighterMaterial.dispose();
    this.perf.dispose();
    this.ui.dispose();
    this.renderer.dispose();
    this.renderer.domElement.remove();
  }
}
