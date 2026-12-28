# Quaternius Universal Animation Library 1 — clip inventory

Source: Quaternius "Universal Animation Library [Standard]" (UAL1), CC0 1.0 (public domain),
`assets/animations/ual1/` (`License.txt` copied next to the files).

| File | Import | What it gives |
| --- | --- | --- |
| `UAL1_Standard.glb` | `scene` (PackedScene) | "Mannequin" skeleton (rest poses used for retargeting) + AnimationPlayer whose default library holds the 43 in-place clips |
| `UAL1_Standard_RM.glb` | `animation_library` (AnimationLibrary) | the same 43 clips with root motion on the `root` bone |

Import options (both): `animation/import=true`, `animation/fps=30`,
`animation/remove_immutable_tracks=false` (a constant track that differs from the rest must
stay), no LODs / shadow meshes / tangents (the mannequin mesh is never shown).

**No BoneMap / SkeletonProfileHumanoid retarget.** The library skeleton and
`Superhero_Male_FullBody.gltf` use the same 65 UE5-mannequin bone names (`root`, `pelvis`,
`spine_01..03`, `neck_01`, `Head`, `clavicle_l`, `upperarm_l`, …, `ball_leaf_r`), so every
track maps 1:1 (checked by `tests/test_ual_clips.gd`). The humanoid retarget of
Godot_Setup.png would RENAME the library bones to profile names (`Hips`, `Spine`,
`LeftUpperArm`…) and then they would no longer match the character, whose import must not
change (FighterRig looks bones up by the UE names). The rests differ (the character's pelvis
is 3.5 % higher, arms 2–3 cm shorter, clavicles / head / feet a few degrees off), so
`UalClipSampler` transfers rotations as model-space deltas from the rest pose and scales
the pelvis / root translation by the hip-height ratio 1.035 instead.

Godot's importer strips the `_Loop` suffix of the glTF names and sets the loop mode instead
(`Idle_Loop` → `Idle`). Every clip has 195 tracks (65 bones × position / rotation / scale).

## All clips

Root motion = displacement of the `root` bone over the clip in the `_RM` file (metres,
mannequin scale; +z = forward). "In place" clips are identical in both files.

| Clip (Godot name) | Length (s) | Loop | Root motion | MMA use |
| --- | --- | --- | --- | --- |
| A_TPose | 2.500 | no | none | reference only (bind pose) |
| Crouch_Fwd | 2.000 | yes | 1.50 m fwd (0.75 m/s) | low; crouched walk, maybe shot-setup level change |
| Crouch_Idle | 2.933 | yes | none | low; crouched wait |
| Dance | 1.000 | yes | none | **celebration** (short, cartoony) |
| Death01 | 2.400 | no | 0.65 m back | **KO fall (backwards)**; slow (2.4 s, sags first) |
| Driving | 1.667 | yes | none | none |
| Fixing_Kneeling | 5.200 | no | none | low; kneeling, could seed a "down on one knee" pose |
| Hit_Chest | 0.333 | no | none | **body hit reaction** (one variant) |
| Hit_Head | 0.433 | no | none | **head hit reaction** (one variant) |
| Idle | 2.500 | yes | none | **idle base layer** (relaxed, arms down: needs the procedural guard) |
| Idle_Talking | 2.933 | yes | none | low; corner / pre-fight gesturing |
| Idle_Torch | 1.267 | yes | none | none |
| Interact | 2.000 | no | none | none |
| Jog_Fwd | 0.933 | yes | 5.00 m fwd (5.36 m/s) | footwork reference only (no fighting stance) |
| Jump | 2.500 | yes | none | none |
| Jump_Land | 1.267 | no | none | partial **recovery** (landing absorb, knees bend → stand) |
| Jump_Start | 1.333 | no | none | none |
| PickUp_Table | 0.833 | no | none | none |
| Pistol_Aim_Down / _Neutral / _Up | 0.167 | no | none | none |
| Pistol_Idle | 1.667 | yes | none | none |
| Pistol_Reload | 1.667 | no | none | none |
| Pistol_Shoot | 0.633 | no | none | none |
| Punch_Cross | 1.000 | no | none | **cross** reference (wide, slow wind-up) |
| Punch_Jab | 0.867 | no | none | **jab** reference |
| Push | 2.667 | yes | 0.80 m fwd | low; cage pressure / clinch push reference |
| Roll | 1.467 | no | 4.99 m fwd | low; forward roll (no MMA use besides a scramble) |
| Sitting_Enter | 1.300 | no | none | low; sit down (stool between rounds) |
| Sitting_Exit | 1.033 | no | none | partial **getup** (from a chair, not from the mat) |
| Sitting_Idle | 1.667 | yes | none | low; stool between rounds |
| Sitting_Talking | 2.933 | yes | none | low; corner talk |
| Spell_Simple_Enter / _Exit / _Idle / _Shoot | 0.43–2.1 | no / yes | none | none |
| Sprint | 0.667 | yes | 5.50 m fwd (8.25 m/s) | none (no sprinting in a cage) |
| Swim_Fwd / Swim_Idle | 1.333 / 3.333 | yes | 2.90 m / none | none |
| Sword_Attack | 1.533 | no | 1.50 m fwd | none |
| Sword_Idle | 1.667 | yes | none | none |
| Walk | 1.333 | yes | 1.30 m fwd (0.97 m/s) | **footwork base** (forward only; game walks at 2.0 m/s) |
| Walk_Formal | 1.333 | yes | 1.30 m fwd (0.97 m/s) | low; ring walk-out |

## What is missing for MMA (UAL1)

- No fighting stance / guard idle, no strafe, back-step, pivot or turn clips (only forward
  walk / jog / sprint).
- No kicks, hooks, uppercuts, blocks or clinch.
- Only one head and one body hit reaction, no leg reaction, no stagger.
- One fall (Death01), no front fall, no getup from the mat.
- Celebration = one short dance loop.

The UAL2 pack (not downloaded, contents not checked here) may cover more; treat that as
unknown until it is inspected.

Generate the table again: `Godot_v4.8-stable_win64_console.exe --headless --path .
res://scenes/clip_viewer.tscn -- --clip-info`.
