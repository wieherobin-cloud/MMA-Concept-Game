import * as THREE from 'three';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import type { FighterAppearance } from './FighterAttributes';

/**
 * Procedural low-poly fighter rig.
 *
 * There are no GLB character assets in the project yet, so each fighter is built from
 * primitive body parts that are rigidly skinned to a skeleton and merged into a SINGLE
 * SkinnedMesh (one draw call + one shadow draw call per fighter, ≈5k triangles).
 * The AnimationController drives the bones; a GLB model with the same bone names can
 * replace this later without touching gameplay code.
 *
 * Local frame: +Z = forward (towards opponent), +X = fighter's left, +Y = up.
 */
export const BONE_NAMES = [
  'hips', 'spine', 'chest', 'neck', 'head',
  'upperArmL', 'foreArmL', 'handL',
  'upperArmR', 'foreArmR', 'handR',
  'thighL', 'shinL', 'footL',
  'thighR', 'shinR', 'footR',
] as const;
export type BoneName = (typeof BONE_NAMES)[number];
export const BONE_INDEX: Record<BoneName, number> = Object.fromEntries(
  BONE_NAMES.map((n, i) => [n, i]),
) as Record<BoneName, number>;

interface BoneSpec {
  parent: BoneName | null;
  offset: [number, number, number];
}

/** Rest offsets in metres for a 1.80 m fighter. */
const BONES: Record<BoneName, BoneSpec> = {
  hips: { parent: null, offset: [0, 0.96, 0] },
  spine: { parent: 'hips', offset: [0, 0.1, 0] },
  chest: { parent: 'spine', offset: [0, 0.2, 0] },
  neck: { parent: 'chest', offset: [0, 0.23, 0] },
  head: { parent: 'neck', offset: [0, 0.08, 0] },
  upperArmL: { parent: 'chest', offset: [0.2, 0.17, 0] },
  foreArmL: { parent: 'upperArmL', offset: [0, -0.29, 0] },
  handL: { parent: 'foreArmL', offset: [0, -0.26, 0] },
  upperArmR: { parent: 'chest', offset: [-0.2, 0.17, 0] },
  foreArmR: { parent: 'upperArmR', offset: [0, -0.29, 0] },
  handR: { parent: 'foreArmR', offset: [0, -0.26, 0] },
  thighL: { parent: 'hips', offset: [0.1, -0.05, 0] },
  shinL: { parent: 'thighL', offset: [0, -0.43, 0] },
  footL: { parent: 'shinL', offset: [0, -0.42, 0] },
  thighR: { parent: 'hips', offset: [-0.1, -0.05, 0] },
  shinR: { parent: 'thighR', offset: [0, -0.43, 0] },
  footR: { parent: 'shinR', offset: [0, -0.42, 0] },
};

export interface FighterModel {
  root: THREE.Group;
  mesh: THREE.SkinnedMesh;
  bones: THREE.Bone[];
  /** Rest-pose local positions, used by the animation controller as offsets. */
  restPositions: THREE.Vector3[];
  dispose(): void;
}

const tmpMat = new THREE.Matrix4();
const tmpQuat = new THREE.Quaternion();
const tmpEuler = new THREE.Euler();
const tmpPos = new THREE.Vector3();
const tmpScale = new THREE.Vector3();

function capsule(radius: number, length: number): THREE.BufferGeometry {
  return new THREE.CapsuleGeometry(radius, length, 3, 10);
}
function ellipsoid(): THREE.BufferGeometry {
  return new THREE.SphereGeometry(1, 12, 9);
}
function box(): THREE.BufferGeometry {
  return new THREE.BoxGeometry(1, 1, 1);
}

export function buildFighterModel(app: FighterAppearance, material: THREE.Material): FighterModel {
  const root = new THREE.Group();
  const h = app.height;
  const bulk = app.bulk;
  const sw = app.shoulderWidth;

  // --- Skeleton -----------------------------------------------------------
  const bones: THREE.Bone[] = [];
  const restPositions: THREE.Vector3[] = [];
  for (const name of BONE_NAMES) {
    const spec = BONES[name];
    const b = new THREE.Bone();
    b.name = name;
    b.rotation.order = 'YXZ';
    let [ox, oy, oz] = spec.offset;
    if (name === 'upperArmL' || name === 'upperArmR') ox *= sw;
    b.position.set(ox, oy * h, oz);
    restPositions.push(b.position.clone());
    bones.push(b);
    if (spec.parent) bones[BONE_INDEX[spec.parent]].add(b);
  }
  const hips = bones[BONE_INDEX.hips];

  // --- Body parts (bone-local transform + colour) ---------------------------
  const skin = new THREE.Color(app.skin);
  const shorts = new THREE.Color(app.shorts);
  const trim = new THREE.Color(app.shortsTrim);
  const gloves = new THREE.Color(app.gloves);
  const hair = new THREE.Color(app.hair);
  const tape = new THREE.Color(0xe8e8e8);
  const dark = new THREE.Color(0x15100d);

  const parts: THREE.BufferGeometry[] = [];
  const add = (
    bone: BoneName,
    geo: THREE.BufferGeometry,
    color: THREE.Color,
    pos: [number, number, number],
    scale: [number, number, number] = [1, 1, 1],
    rot: [number, number, number] = [0, 0, 0],
  ): void => {
    const g = geo;
    tmpEuler.set(rot[0], rot[1], rot[2]);
    tmpQuat.setFromEuler(tmpEuler);
    tmpPos.set(pos[0], pos[1], pos[2]);
    tmpScale.set(scale[0], scale[1], scale[2]);
    tmpMat.compose(tmpPos, tmpQuat, tmpScale);
    const boneIdx = BONE_INDEX[bone];
    // Bind pose: bone world matrix (relative to the mesh) × part local matrix.
    g.applyMatrix4(tmpMat);
    g.applyMatrix4(bones[boneIdx].matrixWorld);
    const count = g.attributes.position.count;
    const colors = new Float32Array(count * 3);
    const skinIndex = new Uint16Array(count * 4);
    const skinWeight = new Float32Array(count * 4);
    for (let i = 0; i < count; i++) {
      colors[i * 3] = color.r;
      colors[i * 3 + 1] = color.g;
      colors[i * 3 + 2] = color.b;
      skinIndex[i * 4] = boneIdx;
      skinWeight[i * 4] = 1;
    }
    g.setAttribute('color', new THREE.BufferAttribute(colors, 3));
    g.setAttribute('skinIndex', new THREE.Uint16BufferAttribute(skinIndex, 4));
    g.setAttribute('skinWeight', new THREE.Float32BufferAttribute(skinWeight, 4));
    g.deleteAttribute('uv');
    parts.push(g);
  };

  // Bone world matrices at rest (root at origin).
  root.add(hips);
  root.updateMatrixWorld(true);

  // Pelvis / shorts
  add('hips', ellipsoid(), shorts, [0, -0.03, 0], [0.17 * bulk, 0.12, 0.12 * bulk]);
  add('hips', capsule(0.165 * bulk, 0.02), trim, [0, 0.06, 0], [1, 0.35, 0.74]);
  // Abdomen and chest
  add('spine', ellipsoid(), skin, [0, 0.09, 0.0], [0.15 * bulk, 0.15, 0.105 * bulk]);
  add('chest', ellipsoid(), skin, [0, 0.07, 0.0], [0.19 * sw * bulk, 0.17, 0.12 * bulk]);
  add('chest', ellipsoid(), skin, [0, 0.16, 0.0], [0.13 * sw, 0.07, 0.09], [0, 0, 0]); // trapezius
  // Neck and head
  add('neck', capsule(0.055 * bulk, 0.06), skin, [0, 0.03, 0]);
  add('head', ellipsoid(), skin, [0, 0.11, 0.01], [0.092, 0.118, 0.105]);
  add('head', ellipsoid(), hair, [0, 0.16, -0.012], [0.096, 0.085, 0.104]);
  add('head', box(), skin, [0, 0.085, 0.1], [0.025, 0.04, 0.03]); // nose
  add('head', box(), dark, [0.035, 0.12, 0.093], [0.022, 0.012, 0.01]); // brows/eyes
  add('head', box(), dark, [-0.035, 0.12, 0.093], [0.022, 0.012, 0.01]);
  add('head', ellipsoid(), skin, [0, 0.03, 0.05], [0.06, 0.04, 0.06]); // jaw

  for (const side of ['L', 'R'] as const) {
    const s = side === 'L' ? 1 : -1;
    const upper = `upperArm${side}` as BoneName;
    const fore = `foreArm${side}` as BoneName;
    const hand = `hand${side}` as BoneName;
    const thigh = `thigh${side}` as BoneName;
    const shin = `shin${side}` as BoneName;
    const foot = `foot${side}` as BoneName;
    // Arms
    add(upper, ellipsoid(), skin, [0.01 * s, -0.02, 0], [0.072 * bulk, 0.075, 0.072 * bulk]); // deltoid
    add(upper, capsule(0.052 * bulk, 0.22), skin, [0, -0.145, 0]);
    add(fore, capsule(0.044 * bulk, 0.2), skin, [0, -0.12, 0]);
    add(fore, capsule(0.046, 0.03), tape, [0, -0.235, 0]);
    add(hand, ellipsoid(), gloves, [0, -0.055, 0.0], [0.058, 0.068, 0.062]);
    // Legs
    add(thigh, capsule(0.092 * bulk, 0.14), shorts, [0, -0.1, 0]);
    add(thigh, capsule(0.075 * bulk, 0.33), skin, [0, -0.22, 0]);
    add(shin, capsule(0.056 * bulk, 0.34), skin, [0, -0.2, 0]);
    add(foot, box(), skin, [0, -0.035, 0.055], [0.085, 0.06, 0.22]);
  }

  const merged = mergeGeometries(parts, false);
  for (const p of parts) p.dispose();
  if (!merged) throw new Error('Failed to merge fighter geometry');
  merged.computeBoundingSphere();

  const mesh = new THREE.SkinnedMesh(merged, material);
  mesh.castShadow = true;
  mesh.receiveShadow = true;
  mesh.frustumCulled = false; // always on screen; avoids skinned bounds recomputation
  root.remove(hips);
  mesh.add(hips);
  root.add(mesh);
  mesh.updateMatrixWorld(true);
  const skeleton = new THREE.Skeleton(bones);
  mesh.bind(skeleton);

  return {
    root,
    mesh,
    bones,
    restPositions,
    dispose() {
      merged.dispose();
      skeleton.dispose();
    },
  };
}
