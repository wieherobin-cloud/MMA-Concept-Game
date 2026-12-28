import * as THREE from 'three';
import { DummyController, type DummyMode } from '../ai/DummyController';
import { CombatSystem, type CombatEvent } from '../combat/CombatSystem';
import { resolveTiming, STRIKES } from '../combat/StrikeSystem';
import { Fighter } from '../fighter/Fighter';
import { ARCHETYPES, type ArchetypeId } from '../fighter/FighterAttributes';
import { separateFightersInBounds } from '../fighter/FighterMovement';
import { PerformanceMonitor } from '../ui/PerformanceMonitor';
import { UIManager } from '../ui/UIManager';
import { Arena } from '../world/Arena';
import { CameraController } from '../world/CameraController';
import { ImpactEffects } from '../world/ImpactEffects';
import { GameLoop } from './GameLoop';
import { InputManager } from './InputManager';
import { writePlayerCommands } from './PlayerController';
import { QUALITY_PRESETS, type QualityLevel, type QualityPreset, loadQuality, saveQuality } from './QualitySettings';

const START_SEPARATION = 3.0;

/**
 * Composition root: owns renderer, scene, systems and the fixed-step loop.
 * Phase 1: arena, two fighters, movement, camera, performance monitoring.
 * Phase 2: striking, hit detection, blocking/dodging, health and stamina (CombatSystem).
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
  readonly combat = new CombatSystem();
  readonly dummy = new DummyController();
  readonly impacts = new ImpactEffects();
  red!: Fighter;
  blue!: Fighter;
  quality: QualityPreset;
  p2Manual = true;
  /** Elapsed simulation time (s). */
  simTime = 0;
  /** Debug: freezes the simulation (rendering and animation continue). */
  paused = false;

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
      onResetPositions: () => this.resetPositions(),
      onDummyMode: (m) => this.setDummyMode(m),
    });
    this.scene.add(this.impacts.group);
    this.combat.on(this.onCombatEvent);
    this.ui.setQuality(this.quality.level);

    this.input.onPress('F3', () => this.perf.toggle());
    this.input.onPress('Backquote', () => this.perf.toggle());
    this.input.onPress('KeyR', () => this.resetPositions());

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
    this.resetPositions();
  }

  /** Reset positions and combat state (health, stamina, strikes). */
  resetPositions(): void {
    this.red.combat.reset();
    this.blue.combat.reset();
    this.red.movement.reset(-START_SEPARATION / 2, 0, Math.PI / 2);
    this.blue.movement.reset(START_SEPARATION / 2, 0, -Math.PI / 2);
    this.cameraCtl.reset();
  }

  /**
   * Debug/testing: freeze the red fighter at `elapsed` seconds into a strike so its pose can
   * be inspected. Pauses the simulation; call resume() to continue.
   */
  debugPoseStrike(id: import('../combat/StrikeSystem').StrikeId, elapsed: number): void {
    const c = this.red.combat;
    const def = STRIKES[id];
    const t = resolveTiming(def, 75, 1, false, { startup: 0, active: 0, recovery: 0 });
    c.strike.start(def, def.target, t, this.simTime, false);
    c.strike.elapsed = elapsed;
    this.paused = true;
  }

  resume(): void {
    this.paused = false;
  }

  setDummyMode(mode: DummyMode): void {
    this.dummy.mode = mode;
  }

  private readonly onCombatEvent = (e: Readonly<CombatEvent>): void => {
    const attackerIdx = e.attacker === this.red.combat ? 0 : 1;
    const name = e.strike?.name ?? '';
    const now = this.simTime;
    switch (e.type) {
      case 'hit': {
        const region = e.region === 'legL' ? 'left leg' : e.region === 'legR' ? 'right leg' : e.region;
        const tag = e.blocked ? 'blocked' : e.counter ? 'COUNTER' : 'landed';
        this.ui.showEvent(attackerIdx, `${name} ${tag} · ${region} −${e.damage.toFixed(1)}`, now, e.blocked ? 'block' : 'hit');
        this.impacts.spawn(e.x, e.y, e.z, e.blocked, e.damage / 12);
        break;
      }
      case 'miss':
        this.ui.showEvent(attackerIdx, `${name} missed`, now, 'miss');
        break;
      case 'evaded':
        this.ui.showEvent(attackerIdx === 0 ? 1 : 0, `Evaded ${name} — counter!`, now, 'info');
        break;
      case 'feint':
        this.ui.showEvent(attackerIdx, `Feint`, now, 'info');
        break;
      default:
        break;
    }
  };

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
    if (this.paused) return;
    this.simTime += dt;
    const input = this.input;
    this.cameraCtl.getGroundBasis(this.basisR, this.basisF);

    // Player (red): WASD, screen-relative, plus combat keys.
    input.readMoveAxes(this.axes, 'KeyW', 'KeyS', 'KeyA', 'KeyD');
    this.writeIntent(this.red, this.axes.x, this.axes.y, input.isDown('ShiftLeft') || input.isDown('ShiftRight'));
    writePlayerCommands(input, this.red.combat.commands, this.red.movement, this.red.intent.x, this.red.intent.z);
    this.dummy.update(this.simTime, this.blue.combat, this.red.combat);

    // Opponent (blue): debug arrow keys until the AI arrives in phase 4.
    if (this.p2Manual) {
      input.readMoveAxes(this.axes, 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight');
      this.writeIntent(this.blue, this.axes.x, this.axes.y, input.isDown('ControlRight'));
    } else {
      this.writeIntent(this.blue, 0, 0, false);
    }

    const a = this.red.combat;
    const b = this.blue.combat;
    this.combat.preStep(this.simTime, a, b);
    this.red.fixedUpdate(dt, this.blue);
    this.blue.fixedUpdate(dt, this.red);
    this.combat.displace(dt, a, b);
    separateFightersInBounds(this.red.movement, this.blue.movement, this.arena.bounds);
    this.combat.postStep(dt, this.simTime, a, b);
    input.clearPressed();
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
    this.impacts.update(frameDt);
    this.ui.update(this.renderTime, this.red, this.blue);
    const t1 = performance.now();
    this.renderer.render(this.scene, this.cameraCtl.camera);
    const t2 = performance.now();
    this.perf.frame(t2, t2 - t0, t1 - t0, this.renderer);
  };

  dispose(): void {
    this.loop.stop();
    window.removeEventListener('resize', this.onResize);
    this.input.dispose();
    this.red.dispose();
    this.blue.dispose();
    this.arena.dispose();
    this.impacts.dispose();
    this.fighterMaterial.dispose();
    this.perf.dispose();
    this.ui.dispose();
    this.renderer.dispose();
    this.renderer.domElement.remove();
  }
}
