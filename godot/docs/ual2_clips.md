# Quaternius Universal Animation Library 2 — clip inventory and verdict

Source: Quaternius "Universal Animation Library 2 [Standard]" (UAL2), CC0 1.0,
`assets/animations/ual2/` (`License.txt` alongside; credited in `assets/CREDITS.md`).
Method and tools are the same as for UAL1 (`docs/ual1_clips.md`, `docs/ual1_hybrid_plan.md`).

| File | Import | What it gives |
| --- | --- | --- |
| `UAL2_Standard.glb` | `scene` | mannequin skeleton + 43 in-place clips |
| `UAL2_Standard_RM.glb` | `animation_library` | the same 43 clips with root motion on `root` |

Import options are identical to UAL1 (`.import` files copied, paths changed). The female
mannequin of the pack is not imported (not needed: the clips carry no mesh dependency).

**Bones / retarget:** the same 65 UE5-mannequin bone names as the character and UAL1, and
the same rests as UAL1 (every joint within 1 mm, test
`test_ual2_bones_match_character_and_ual1_rests`). So the UAL1 retarget applies unchanged:
no BoneMap, rotations transferred as model-space deltas, hip ratio 1.035.
`UalClipSampler.new(UalClipSampler.UAL2_SCENE_PATH)` samples UAL2; `UalClipSampler.new()`
is still UAL1 (ClipLayer is unaffected).

Regenerate the table: `Godot_v4.8-stable_win64_console.exe --headless --path .
res://scenes/clip_viewer.tscn -- --clip-info --lib=ual2`.

## All clips

Pelvis = in-place file, model space at mannequin scale (standing pelvis height 0.92 m): the
lowest pelvis height and when, and the pelvis' horizontal offset at the end. Root motion =
`root` travel in the RM file (+z forward).

| Clip | Length (s) | Loop | Pelvis: min height @ s; end dx, dz | Root motion (m) | MMA use |
| --- | --- | --- | --- | --- | --- |
| A_TPose | 2.500 | no | 0.92 @ 0.00 | — | none |
| Chest_Open | 1.367 | no | 0.82 @ 0.67 | — | none |
| ClimbUp_1m | 0.667 | no | 0.83 @ 0.00 | up 1.0, fwd 1.68 | none |
| Consume | 1.333 | no | 0.88 @ 0.90 | — | low (drink between rounds) |
| Farm_Harvest / Farm_PlantSeed / Farm_Watering | 2.5 / 2.77 / 3.8 | no | 0.71 / 0.38 / 0.87 | — | none |
| **Hit_Knockback** | 0.833 | no | 0.04 @ 0.37; 0.00, −0.05 | **back 3.0** | knockdown reference; cartoon launch (see below) |
| Idle_FoldArms | 2.500 | yes | 0.87 @ 0.63 | — | low (waiting for the decision) |
| Idle_Lantern | 2.500 | yes | 0.87 | — | none |
| Idle_No | 2.500 | yes | 0.87 | — | low (head shake) |
| Idle_Rail / Idle_Rail_Call | 2.5 / 2.5 | yes / no | 0.92 | — | low (leaning on the cage, calling) |
| Idle_Shield | 2.500 | yes | 0.87 | — | none |
| **Idle_Shield_Break** | 1.067 | no | 0.82 @ 0.20 | — | **heavy-hit stagger** |
| Idle_TalkingPhone | 2.933 | yes | 0.87 | — | none |
| **LayToIdle** | 1.533 | no | 0.02 @ 0.37; 0.00, +0.15 | — | **getup from the back** |
| **Melee_Hook** | 0.467 | no | 0.46 @ 0.27; −0.06, +0.29 | fwd 0.35 | hook reference only |
| **Melee_Hook_Rec** | 0.600 | no | 0.55 @ 0.00; +0.01, −0.33 | — | recovery to a fighting guard (reference) |
| NinjaJump_Idle / _Land / _Start | 2.0 / 1.27 / 0.97 | yes / no / no | 0.87 / 0.43 / 0.52 | — | none |
| OverhandThrow | 1.333 | no | 0.63 @ 0.43 | — | overhand arm path reference |
| Shield_Dash | 1.100 | no | 0.49 @ 0.00 | fwd 1.0 | none |
| Shield_OneShot | 0.833 | no | 0.83 @ 0.23 | — | none (left-arm shield bash) |
| Slide / Slide_Start / Slide_Exit | 2.0 / 0.83 / 0.5 | yes / no / no | 0.04 / 0.05 / 0.05 | fwd 9 / 4 / 2 | none |
| Sword_Block | 1.233 | no | 0.64 @ 0.37 | — | none (two-handed sword parry, not a glove guard) |
| Sword_Dash | 1.567 | no | 0.48 @ 0.27 | fwd 3.69 | none |
| Sword_Heavy_Combo | 4.333 | no | 0.50 @ 1.70 | fwd 5.32 | none |
| Sword_Regular_A / _A_Rec / B / B_Rec / C / Combo | 0.43–3.0 | no | 0.48–0.57 | 0–2.34 | none |
| TreeChopping | 0.967 | yes | 0.77 | — | none |
| Walk_Carry | 2.000 | yes | 0.78 | fwd 1.30 | none |
| Yes | 2.500 | no | 0.87 | — | low (nod: post-fight acknowledgement) |
| Zombie_Idle / Zombie_Scratch / Zombie_Walk_Fwd | 1.33 / 1.8 / 1.33 | yes / no / yes | 0.74 / 0.58 / 0.77 | — / — / fwd 1.40 | none (too cartoon for rocked) |

**Still missing for MMA (UAL1 + UAL2):** kicks, jab / cross / uppercut in a fighting
stance, blocks with gloves, leg-hit reactions, front fall and getup from the front, clinch,
takedowns, ground fighting. The research summary was right about MELEE_HOOK, KNOCKBACK and
"lay face up" (`LayToIdle`); there are no kicks, combos (only sword combos), separate
stagger or hit-reaction clips besides those listed.

## Measured key clips (headless sampling on our character, model space, metres)

- **LayToIdle** (1.53 s): lying on the back 0–0.4 s (pelvis 0.03–0.05 m, head lifts
  0.08 → 0.47 m = sit-up starts at ≈ 0.1 s); left hand posts on the mat 0.5–0.9 s while the
  right arm swings forward; pelvis rises 0.09 m (0.5 s) → 0.41 (1.0 s) → 0.90 (1.5 s); both
  feet stay on the mat the whole time (ankles ≤ 0.16 m). Ends in a square, arms-down stand.
  Its first frame equals the last frame of Hit_Knockback (head within 5 cm): the pair is
  designed to chain.
- **Hit_Knockback** (0.83 s): frame 0 is a doubled-over crouch (pelvis 0.63 m, head 0.78 m),
  then the body is LAUNCHED: both feet leave the mat (ankles 1.08 / 0.57 m at 0.15 s), back
  lands at 0.30–0.35 s, one bounce 0.45–0.55 s, still from 0.65 s; RM travel 3.0 m back.
  That is an action-game launch, against the brief ("no exaggerated ragdoll").
- **Idle_Shield_Break** (1.07 s): starts AND ends neutral (unlike UAL1's hit clips, which
  start at the peak): head thrown back 0.43 m at 0.1 s, held to 0.3 s, back by 0.8 s; arms
  fly out wide (left fist 0.62 m to the side); pelvis drops only 6 cm; both feet planted
  (ankles ≤ 0.11 m). A guard-break / heavy-hit stagger without stepping.
- **Melee_Hook + Melee_Hook_Rec** (0.47 + 0.60 s, right hand): starts and ends in a crouched
  fighting guard (pelvis 0.78–0.85 m, fists at 1.29–1.49 m); big wind-up (right fist pulled
  back to z = −0.46 at 0.15 s), contact ≈ 0.30 s with a deep lunge (pelvis down to 0.48 m,
  head forward 0.89 m), fist ends low (y ≈ 0.7 m) = a body hook / haymaker. Game rear hook:
  0.19 / 0.07 / 0.32 s (0.58 s total); the clip is 1.07 s and telegraphed.
- **OverhandThrow** (1.33 s, right arm): fist over the head (1.68 m) at 0.3 s, then forward
  and down to 0.33 m with a deep torso lunge — a throw, not a punch; only the arm arc is a
  reference for an overhand right.

## Recordings

`build/loops/ual2_<clip>.avi` + `ual2_<clip>_sheet.png`: clip on the left, the current
animator (FighterAnimator in the matching state) on the right, arena lighting.
`ual2_Hit_Knockback_then_LayToIdle` plays the pair back to back next to the procedural
back knockdown → down → getup (`--clip=Hit_Knockback+LayToIdle`).

## Verdict: what the clip layer (ClipLayer) would gain

Honest summary: UAL2 adds the two things UAL1 lacked that matter for MMA — a **getup from
the back** and a **heavy-hit stagger that includes the impact** — and nothing for striking.

Proposals for the animation agent (owner of `clip_layer.gd` / `fighter_animator.gd`; I did
not edit them). ClipLayer can bake UAL2 clips with
`UalClipSampler.new(UalClipSampler.UAL2_SCENE_PATH)` exactly like the UAL1 ones.

1. **Getup from the back — LayToIdle 0.00–1.533 s → `getting_up` (DamageSystem.GETUP_TIME
   1.1 s, rate 1.39), `fall_kind == &"back"`, not KO.** Highest value.
   - Enter: goal blend from the current lying pose to LayToIdle frame 0 over the LAST 0.3 s
     of `down` (or the first 0.15 s of `getting_up`), so the sit-up starts from a matching
     pose.
   - Root: at getup start, take the planar offset between the current lying pelvis and the
     clip's pelvis (clip: x 0.00, z −0.24 behind the root) and fade it to zero over the
     getup; the clip ends with the pelvis over the root (z −0.08 = standing rest), i.e. on
     the simulation position: no slide, no teleport.
   - Arms: clip arms until u = 0.7 (left hand posts on the mat 0.5–0.9 s clip time = u
     0.33–0.59), then blend hands / elbows / clavicles to the guard (lib.stance) by u = 1.0.
   - Exit: clip ends square with arms down; blend all channels to `lib.stance` over the
     last 0.15 s (u 0.86–1.0) so the stance is bladed when control returns.
   - Floor: keep `_keep_goals_above_floor` + `rig.floor_on` while u < 0.6 (hand on the mat;
     the goal round trip is 3.4 cm off for that arm at clip time ~1 s, see test note).
2. **Heavy head hit / rocked onset — Idle_Shield_Break 0.00–0.60 s as an additive delta
   (clip minus frame 0) on HIP_POS / HIP_ROT / SPINE_ROT / NECK_ROT**, for unblocked head
   hits with `hit_strength >= 0.75` and on the `&"rocked"` event. Time window 0–0.6 s maps
   onto `hit_age` 0 → HIT_END (0.5 s, rate 1.2); weight `(hit_strength - 0.6) / 0.4`,
   mirrored with `hit_side`. Arms: only on the rocked event and at 0.4 weight (guard
   flinches open), otherwise masked to the guard. Feet stay procedural (the clip keeps them
   planted anyway). This replaces the UAL1 Hit_Head recoil for heavy hits only; light hits
   keep Hit_Head.
3. **Back knockdown landing accent — Hit_Knockback 0.30–0.65 s (impact on the back + one
   bounce)** as an additive pelvis / spine / neck delta (clip minus its 0.65 s frame) at
   weight 0.5 during the last 0.35 s of a non-KO back fall. Do NOT use 0.0–0.30 s: the
   feet leave the mat by up to 1.08 m and RM travel is 3 m. Optional; small gain.
4. **References, no clip layer use:** Melee_Hook(+_Rec) — the guard at its start / end
   (pelvis 0.78–0.85 m, fists 1.29–1.49 m high) is a useful check for a lower, more
   crouched "pressure" guard variant; its hook is 1.8x slower than the game's rear hook and
   telegraphed. OverhandThrow — arm arc for a future overhand right. Yes / Idle_FoldArms —
   post-fight filler if a decision screen ever needs idle bodies.
5. **Not usable:** Sword_* (weapon poses), Shield_*, Slide_*, NinjaJump_*, Zombie_* (too
   cartoon even for rocked walking), farm / props / phone / lantern.

Biggest remaining gaps after UAL1 + UAL2: kicks, front fall + front getup, leg-hit
reactions, clinch / takedown / ground transitions. Those need another source (see
`docs/mocap_sources.md`) or stay procedural.

## Visual comparison (subjective, from the contact sheets)

| Clip | UAL2 on our fighter | Current animator (right side) |
| --- | --- | --- |
| LayToIdle | Sit-up, hand posts, feet come under the hips, stands: natural weight transfer, no pops. Ends square with arms down. | Turns to the front and rises over hands and knees: readable, a bit mechanical. The clip is the better getup from the back. |
| Hit_Knockback (+ LayToIdle) | First frame doubled over, then thrown backwards with the legs in the air, lands flat, one bounce: action-movie, not MMA. The getup that follows chains without a pop. | Procedural back knockdown is calmer and more believable. |
| Idle_Shield_Break | Head snaps back, arms fly open, feet stay put, settles in ~0.8 s: reads as "rocked by a big shot". | Rocked state wobbles but has no single big impact moment. Good additive candidate. |
| Melee_Hook + _Rec | Crouched high guard (looks like a fighter), then a huge telegraphed wind-up and lunge into a low hook. | Game rear hook is short, tight and on time. Keep procedural; the clip's guard is a nice reference. |
| OverhandThrow, Sword_Block, Zombie_Walk_Fwd, Yes, Idle_FoldArms | Throw / weapon parry / zombie shuffle / nod / folded arms: no fighting use. | — |
