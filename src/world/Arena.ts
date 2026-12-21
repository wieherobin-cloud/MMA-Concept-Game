import * as THREE from 'three';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import type { QualityPreset } from '../core/QualitySettings';
import { OctagonBounds } from '../fighter/FighterMovement';

/**
 * Optimised octagon arena.
 *
 * Draw-call budget (approx.): mat 1, apron/platform 1, floor 1, fence mesh 1,
 * posts 1 (instanced), rails 1 (instanced), pads 1 (instanced), stands 1,
 * crowd 1 (instanced, vertex-shader animation), lighting rig 2 (instanced).
 * Triangles: arena ≈ 4–6k, crowd ≤ 30k.
 */
export const CAGE_INRADIUS = 4.6;
export const FENCE_HEIGHT = 1.75;
const PLATFORM_HEIGHT = 1.0;

export class Arena {
  readonly group = new THREE.Group();
  readonly bounds = new OctagonBounds(CAGE_INRADIUS);
  private readonly disposables: { dispose(): void }[] = [];
  private crowd: THREE.InstancedMesh | null = null;
  private crowdMaterial: THREE.MeshLambertMaterial;
  private readonly crowdTime = { value: 0 };

  constructor(preset: QualityPreset) {
    this.buildFloorAndPlatform();
    this.buildFence();
    this.buildStands();
    this.buildLightingRig();
    this.crowdMaterial = this.createCrowdMaterial();
    this.rebuildCrowd(preset.crowdCount);
  }

  update(time: number): void {
    this.crowdTime.value = time;
  }

  setQuality(preset: QualityPreset): void {
    if (!this.crowd || this.crowd.count !== preset.crowdCount) this.rebuildCrowd(preset.crowdCount);
  }

  private track<T extends { dispose(): void }>(d: T): T {
    this.disposables.push(d);
    return d;
  }

  // ---------------------------------------------------------------------------
  private buildFloorAndPlatform(): void {
    const R = this.bounds.circumradius;

    // Canvas mat texture (drawn once to a canvas).
    const size = 1024;
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = size;
    const ctx = canvas.getContext('2d')!;
    ctx.fillStyle = '#d9d6cf';
    ctx.fillRect(0, 0, size, size);
    // subtle canvas grain
    for (let i = 0; i < 9000; i++) {
      const v = 200 + Math.random() * 30;
      ctx.fillStyle = `rgba(${v},${v - 3},${v - 10},0.25)`;
      ctx.fillRect(Math.random() * size, Math.random() * size, 2, 2);
    }
    const c = size / 2;
    const scale = size / 2 / (R + 0.7);
    // Dark apron outside the fence line.
    ctx.fillStyle = '#18181b';
    ctx.beginPath();
    ctx.rect(0, 0, size, size);
    for (let i = 8; i >= 0; i--) {
      const a = ((i + 0.5) * Math.PI) / 4;
      const px = c + Math.sin(a) * (R + 0.02) * scale;
      const py = c + Math.cos(a) * (R + 0.02) * scale;
      if (i === 8) ctx.moveTo(px, py);
      else ctx.lineTo(px, py);
    }
    ctx.closePath();
    ctx.fill('evenodd');
    // Octagon border band
    ctx.strokeStyle = '#2b2b2b';
    ctx.lineWidth = 0.35 * scale;
    ctx.beginPath();
    for (let i = 0; i <= 8; i++) {
      const a = ((i + 0.5) * Math.PI) / 4;
      const px = c + Math.sin(a) * (R - 0.15) * scale;
      const py = c + Math.cos(a) * (R - 0.15) * scale;
      if (i === 0) ctx.moveTo(px, py);
      else ctx.lineTo(px, py);
    }
    ctx.stroke();
    // Centre logo ring (generic, unbranded)
    ctx.strokeStyle = '#9b1b1b';
    ctx.lineWidth = 0.08 * scale;
    ctx.beginPath();
    ctx.arc(c, c, 1.1 * scale, 0, Math.PI * 2);
    ctx.stroke();
    ctx.fillStyle = 'rgba(155,27,27,0.85)';
    ctx.font = `bold ${Math.round(0.55 * scale)}px Arial, sans-serif`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText('MMA', c, c);
    // Corner markers
    ctx.fillStyle = '#b3121d';
    ctx.beginPath();
    ctx.arc(c - (R - 0.9) * scale * 0.7, c - (R - 0.9) * scale * 0.7, 0.25 * scale, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = '#1846b8';
    ctx.beginPath();
    ctx.arc(c + (R - 0.9) * scale * 0.7, c + (R - 0.9) * scale * 0.7, 0.25 * scale, 0, Math.PI * 2);
    ctx.fill();

    const tex = this.track(new THREE.CanvasTexture(canvas));
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.anisotropy = 4;
    const matMaterial = this.track(new THREE.MeshStandardMaterial({ map: tex, roughness: 0.9, metalness: 0 }));
    // Octagonal mat: an 8-segment circle.
    const octGeo = this.track(new THREE.CircleGeometry(R + 0.7, 8, Math.PI / 8));
    octGeo.rotateX(-Math.PI / 2);
    // Re-map UVs from world xz so the texture lines up with the octagon.
    const pos = octGeo.attributes.position;
    const uv = octGeo.attributes.uv;
    for (let i = 0; i < pos.count; i++) {
      uv.setXY(i, 0.5 + pos.getX(i) / (2 * (R + 0.7)), 0.5 - pos.getZ(i) / (2 * (R + 0.7)));
    }
    const mat = new THREE.Mesh(octGeo, matMaterial);
    mat.receiveShadow = true;
    this.group.add(mat);

    // Platform skirt
    const skirtGeo = this.track(new THREE.CylinderGeometry(R + 0.7, R + 0.9, PLATFORM_HEIGHT, 8, 1, true, Math.PI / 8));
    skirtGeo.translate(0, -PLATFORM_HEIGHT / 2 - 0.001, 0);
    const skirt = new THREE.Mesh(skirtGeo, this.track(new THREE.MeshLambertMaterial({ color: 0x141414 })));
    this.group.add(skirt);

    // Arena floor
    const floorGeo = this.track(new THREE.CircleGeometry(40, 24));
    floorGeo.rotateX(-Math.PI / 2);
    floorGeo.translate(0, -PLATFORM_HEIGHT, 0);
    const floor = new THREE.Mesh(floorGeo, this.track(new THREE.MeshLambertMaterial({ color: 0x0b0b0e })));
    this.group.add(floor);
  }

  private buildFence(): void {
    const R = this.bounds.circumradius;
    const verts: THREE.Vector3[] = [];
    for (let i = 0; i < 8; i++) {
      const a = ((i + 0.5) * Math.PI) / 4;
      verts.push(new THREE.Vector3(Math.sin(a) * R, 0, Math.cos(a) * R));
    }

    // Chain-link texture (small, tiled, alpha-tested => no transparency sorting).
    const tc = document.createElement('canvas');
    tc.width = tc.height = 64;
    const t = tc.getContext('2d')!;
    t.strokeStyle = '#1c1c1c';
    t.lineWidth = 3;
    t.beginPath();
    t.moveTo(0, 32); t.lineTo(32, 0); t.lineTo(64, 32); t.lineTo(32, 64); t.closePath();
    t.stroke();
    const linkTex = this.track(new THREE.CanvasTexture(tc));
    linkTex.wrapS = linkTex.wrapT = THREE.RepeatWrapping;
    linkTex.colorSpace = THREE.SRGBColorSpace;
    const fenceMat = this.track(new THREE.MeshLambertMaterial({
      map: linkTex, alphaTest: 0.35, side: THREE.DoubleSide, color: 0x555555,
    }));
    // Screen-door fade of fence panels close to the camera so the near fence does not
    // obscure the fight. Stays in the opaque pass (no transparency sorting).
    fenceMat.onBeforeCompile = (shader) => {
      shader.vertexShader = shader.vertexShader
        .replace('#include <common>', '#include <common>\nvarying vec3 vFenceWorld;')
        .replace('#include <begin_vertex>', '#include <begin_vertex>\nvFenceWorld = (modelMatrix * vec4(transformed, 1.0)).xyz;');
      shader.fragmentShader = shader.fragmentShader
        .replace('#include <common>', '#include <common>\nvarying vec3 vFenceWorld;')
        .replace(
          '#include <alphatest_fragment>',
          `#include <alphatest_fragment>
  float fenceFade = smoothstep(3.0, 6.0, distance(vFenceWorld, cameraPosition));
  float dither = fract(sin(dot(floor(gl_FragCoord.xy), vec2(12.9898, 78.233))) * 43758.5453);
  if (dither > 0.25 + 0.75 * fenceFade) discard;`,
        );
    };

    const planes: THREE.BufferGeometry[] = [];
    for (let i = 0; i < 8; i++) {
      const a = verts[i];
      const b = verts[(i + 1) % 8];
      const len = a.distanceTo(b);
      const g = new THREE.PlaneGeometry(len, FENCE_HEIGHT - 0.35);
      const uvs = g.attributes.uv;
      for (let k = 0; k < uvs.count; k++) uvs.setXY(k, uvs.getX(k) * len * 9, uvs.getY(k) * (FENCE_HEIGHT - 0.35) * 9);
      g.rotateY(Math.atan2(b.x - a.x, b.z - a.z) - Math.PI / 2);
      g.translate((a.x + b.x) / 2, 0.35 + (FENCE_HEIGHT - 0.35) / 2, (a.z + b.z) / 2);
      planes.push(g);
    }
    const fenceGeo = this.track(mergeGeometries(planes)!);
    planes.forEach((p) => p.dispose());
    this.group.add(new THREE.Mesh(fenceGeo, fenceMat));

    const padMat = this.track(new THREE.MeshLambertMaterial({ color: 0x111111 }));
    // Posts (instanced)
    const postGeo = this.track(new THREE.CylinderGeometry(0.07, 0.07, FENCE_HEIGHT + 0.12, 10));
    postGeo.translate(0, (FENCE_HEIGHT + 0.12) / 2, 0);
    const posts = new THREE.InstancedMesh(postGeo, padMat, 8);
    const m = new THREE.Matrix4();
    for (let i = 0; i < 8; i++) {
      m.makeTranslation(verts[i].x, 0, verts[i].z);
      posts.setMatrixAt(i, m);
    }
    posts.castShadow = true;
    this.group.add(posts);

    // Top rails and bottom pads (instanced boxes along each edge).
    const railGeo = this.track(new THREE.BoxGeometry(1, 1, 1));
    const rails = new THREE.InstancedMesh(railGeo, padMat, 16);
    const q = new THREE.Quaternion();
    const s = new THREE.Vector3();
    const p = new THREE.Vector3();
    for (let i = 0; i < 8; i++) {
      const a = verts[i];
      const b = verts[(i + 1) % 8];
      const len = a.distanceTo(b);
      q.setFromAxisAngle(new THREE.Vector3(0, 1, 0), Math.atan2(b.x - a.x, b.z - a.z) - Math.PI / 2);
      p.set((a.x + b.x) / 2, FENCE_HEIGHT, (a.z + b.z) / 2);
      s.set(len, 0.14, 0.14);
      rails.setMatrixAt(i, m.compose(p, q, s));
      p.set((a.x + b.x) / 2, 0.175, (a.z + b.z) / 2);
      s.set(len, 0.35, 0.09);
      rails.setMatrixAt(8 + i, m.compose(p, q, s));
    }
    rails.castShadow = true;
    this.group.add(rails);
  }

  private buildStands(): void {
    // One lathe geometry of stepped seating tiers (single draw call).
    const pts: THREE.Vector2[] = [];
    const rows = 14;
    const r0 = 9.2;
    pts.push(new THREE.Vector2(r0 - 0.01, -PLATFORM_HEIGHT));
    for (let i = 0; i < rows; i++) {
      const r = r0 + i * 0.9;
      const y = -PLATFORM_HEIGHT + 0.4 + i * 0.5;
      pts.push(new THREE.Vector2(r, y));
      pts.push(new THREE.Vector2(r + 0.9, y));
    }
    pts.push(new THREE.Vector2(r0 + rows * 0.9 + 0.2, -PLATFORM_HEIGHT + rows * 0.5 + 3));
    const standGeo = this.track(new THREE.LatheGeometry(pts, 32));
    const stands = new THREE.Mesh(standGeo, this.track(new THREE.MeshLambertMaterial({ color: 0x1a1a22, side: THREE.DoubleSide })));
    this.group.add(stands);
  }

  private buildLightingRig(): void {
    // Octagonal truss above the cage with emissive light panels (no real lights).
    const trussMat = this.track(new THREE.MeshLambertMaterial({ color: 0x222226 }));
    const panelMat = this.track(new THREE.MeshBasicMaterial({ color: 0xfff6e0 }));
    const box = this.track(new THREE.BoxGeometry(1, 1, 1));
    const truss = new THREE.InstancedMesh(box, trussMat, 8);
    const panels = new THREE.InstancedMesh(box, panelMat, 16);
    const m = new THREE.Matrix4();
    const q = new THREE.Quaternion();
    const p = new THREE.Vector3();
    const s = new THREE.Vector3();
    const R = 5.2;
    const y = 8.5;
    const up = new THREE.Vector3(0, 1, 0);
    for (let i = 0; i < 8; i++) {
      const a = (i * Math.PI) / 4;
      const edge = 2 * R * Math.tan(Math.PI / 8);
      q.setFromAxisAngle(up, a);
      p.set(Math.sin(a) * R, y, Math.cos(a) * R);
      truss.setMatrixAt(i, m.compose(p, q, s.set(edge + 0.3, 0.35, 0.35)));
      for (let k = 0; k < 2; k++) {
        const off = (k - 0.5) * edge * 0.5;
        p.set(Math.sin(a) * (R - 0.05) + Math.cos(a) * off, y - 0.2, Math.cos(a) * (R - 0.05) - Math.sin(a) * off);
        panels.setMatrixAt(i * 2 + k, m.compose(p, q, s.set(0.8, 0.06, 0.4)));
      }
    }
    this.group.add(truss, panels);
  }

  private createCrowdMaterial(): THREE.MeshLambertMaterial {
    const mat = new THREE.MeshLambertMaterial({ color: 0xffffff });
    const uTime = this.crowdTime;
    // Cheap vertex-shader cheering: each instance bobs with its own phase. Zero CPU cost per member.
    mat.onBeforeCompile = (shader) => {
      shader.uniforms.uTime = uTime;
      shader.vertexShader = shader.vertexShader
        .replace('#include <common>', '#include <common>\nuniform float uTime;')
        .replace(
          '#include <begin_vertex>',
          `#include <begin_vertex>
#ifdef USE_INSTANCING
  float ph = instanceMatrix[3].x * 1.37 + instanceMatrix[3].z * 0.91;
  float cheer = step(0.82, fract(ph * 0.173));
  transformed.y += max(0.0, sin(uTime * (2.0 + cheer * 4.0) + ph)) * (0.03 + cheer * 0.12);
#endif`,
        );
    };
    return this.track(mat);
  }

  private rebuildCrowd(count: number): void {
    if (this.crowd) {
      this.group.remove(this.crowd);
      this.crowd.geometry.dispose();
      this.crowd.dispose();
      this.crowd = null;
    }
    // Spectator = body box + head box, merged: 24 triangles.
    const body = new THREE.BoxGeometry(0.42, 0.62, 0.3);
    body.translate(0, 0.31, 0);
    const head = new THREE.BoxGeometry(0.2, 0.22, 0.2);
    head.translate(0, 0.75, 0);
    const geo = mergeGeometries([body, head])!;
    body.dispose();
    head.dispose();

    const crowd = new THREE.InstancedMesh(geo, this.crowdMaterial, count);
    const m = new THREE.Matrix4();
    const q = new THREE.Quaternion();
    const p = new THREE.Vector3();
    const s = new THREE.Vector3(1, 1, 1);
    const color = new THREE.Color();
    const up = new THREE.Vector3(0, 1, 0);
    const shirts = [0x2a2a2a, 0x3a3f4a, 0x5a1a1a, 0x1d2f55, 0x6b6b6b, 0x8a7a5a, 0xa0a0a0, 0x203a2a, 0x7a2f2f];

    // Seat slots across all rows; fill a random subset so density scales with quality.
    const rows = 14;
    const slots: [number, number, number, number][] = [];
    for (let row = 0; row < rows; row++) {
      const r = 9.2 + row * 0.9 + 0.45;
      const y = -PLATFORM_HEIGHT + 0.4 + row * 0.5;
      const n = Math.floor((2 * Math.PI * r) / 0.62);
      for (let k = 0; k < n; k++) slots.push([r, y, ((k + (row % 2) * 0.5) / n) * Math.PI * 2, 0]);
    }
    // Deterministic random so the crowd looks the same across reloads. Front rows are
    // preferred (most visible); the jitter leaves natural gaps.
    let seed = 1234567;
    const rand = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
    for (const slot of slots) slot[3] = slot[0] + rand() * 6;
    slots.sort((a, b) => a[3] - b[3]);
    const n = Math.min(count, slots.length);
    for (let i = 0; i < n; i++) {
      const [r, y, a] = slots[i];
      p.set(Math.sin(a) * r, y, Math.cos(a) * r);
      q.setFromAxisAngle(up, a + Math.PI); // face the cage
      const sc = 0.9 + rand() * 0.2;
      s.set(sc, sc, sc);
      crowd.setMatrixAt(i, m.compose(p, q, s));
      const shade = 0.55 + rand() * 0.45;
      color.setHex(shirts[Math.floor(rand() * shirts.length)]).multiplyScalar(shade);
      crowd.setColorAt(i, color);
    }
    crowd.count = n;
    crowd.instanceMatrix.needsUpdate = true;
    if (crowd.instanceColor) crowd.instanceColor.needsUpdate = true;
    crowd.computeBoundingSphere();
    this.crowd = crowd;
    this.group.add(crowd);
  }

  dispose(): void {
    if (this.crowd) {
      this.crowd.geometry.dispose();
      this.crowd.dispose();
    }
    for (const d of this.disposables) d.dispose();
    this.disposables.length = 0;
    this.group.removeFromParent();
  }
}
