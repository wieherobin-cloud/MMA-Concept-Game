import * as THREE from 'three';

/**
 * Pooled impact flashes (spec 1.3: object pooling for temporary effects).
 * A fixed pool of sprites shares one texture and one material per kind; nothing is
 * created or disposed during a fight.
 */
const POOL = 8;
const LIFE = 0.14;

export class ImpactEffects {
  readonly group = new THREE.Group();
  private readonly sprites: THREE.Sprite[] = [];
  private readonly age = new Float32Array(POOL);
  private readonly size = new Float32Array(POOL);
  private next = 0;
  private readonly texture: THREE.CanvasTexture;
  private readonly hitMat: THREE.SpriteMaterial;
  private readonly blockMat: THREE.SpriteMaterial;

  constructor() {
    const c = document.createElement('canvas');
    c.width = c.height = 64;
    const g = c.getContext('2d')!;
    const grad = g.createRadialGradient(32, 32, 0, 32, 32, 32);
    grad.addColorStop(0, 'rgba(255,255,255,1)');
    grad.addColorStop(0.35, 'rgba(255,255,255,0.55)');
    grad.addColorStop(1, 'rgba(255,255,255,0)');
    g.fillStyle = grad;
    g.fillRect(0, 0, 64, 64);
    this.texture = new THREE.CanvasTexture(c);
    const common = { map: this.texture, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true };
    this.hitMat = new THREE.SpriteMaterial({ ...common, color: 0xffd9a0 });
    this.blockMat = new THREE.SpriteMaterial({ ...common, color: 0x8fb4ff });
    for (let i = 0; i < POOL; i++) {
      const s = new THREE.Sprite(this.hitMat);
      s.visible = false;
      this.sprites.push(s);
      this.group.add(s);
      this.age[i] = LIFE;
    }
  }

  spawn(x: number, y: number, z: number, blocked: boolean, strength: number): void {
    const i = this.next;
    this.next = (this.next + 1) % POOL;
    const s = this.sprites[i];
    s.material = blocked ? this.blockMat : this.hitMat;
    s.position.set(x, y, z);
    s.visible = true;
    this.age[i] = 0;
    this.size[i] = 0.18 + 0.3 * Math.min(1, strength);
  }

  update(dt: number): void {
    for (let i = 0; i < POOL; i++) {
      if (this.age[i] >= LIFE) continue;
      this.age[i] += dt;
      const s = this.sprites[i];
      if (this.age[i] >= LIFE) {
        s.visible = false;
        continue;
      }
      const t = this.age[i] / LIFE;
      const sc = this.size[i] * (0.6 + 0.8 * t);
      s.scale.set(sc, sc, sc);
      // Shared materials: fade via scale only (opacity would affect every live sprite).
    }
  }

  dispose(): void {
    this.group.removeFromParent();
    this.texture.dispose();
    this.hitMat.dispose();
    this.blockMat.dispose();
  }
}
