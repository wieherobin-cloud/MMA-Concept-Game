# UAL1 clips + procedural animation — hybrid integration plan

Status: proposal + working proof of concept in new files only. Nothing in FighterAnimator,
FighterRig, FighterVisual or Fighter is changed. Clip inventory: `docs/ual1_clips.md`.

## Brief rule 2: before an architecture change

1. **Problem.** The owner finds the motion "robotic". Every pose is built from hand-set goal
   poses plus sine / spring layers; there is no captured or keyframed motion with natural
   overlap, weight shift and asymmetry.
2. **Why the existing system is not enough on its own.** It does strikes, guard, contact
   and gameplay sync well (measured: 1 cm strike accuracy, 9 % planted-foot slide), but idle
   breathing, hit recoils, falls and celebrations are where hand-tuned curves look stiff.
3. **What changes.** A clip layer that produces a FighterPose (the existing currency) which
   replaces the static base pose for selected channels; all procedural layers stay.
4. **Affected systems.** FighterAnimator (one new base-layer call + masks), FighterVisual
   (owns a UalClipSampler). FighterRig, PoseLibrary, DownPoses, GrapplePoses, combat and the
   simulation are untouched. No gameplay number or hit timing changes.
5. **Backwards compatibility.** `clip_layer_enabled := false` by default: with it off the
   animator runs exactly today's code path. Clip weights per channel start at 0 and are
   raised one situation at a time, each with before / after loops (`build/loops`).

## How a clip gets into the pose

Options considered:

| Option | Verdict |
| --- | --- |
| AnimationTree / AnimationMixer on the character | Not recommended as the driver. The mixer writes bones in its own process callback; FighterRig.apply() overwrites the same bones each frame, so the two would fight unless the mixer runs in `callback_mode_process = MANUAL` with `advance()` called before the rig. Even then the output is bone rotations, not goals, so strikes / guard / contact (all goal based) cannot be layered on top without a second IK pass. Usable later for a pure cut-scene (walk-out). |
| Manual sampling, bones (`Animation.rotation_track_interpolate` per track → `set_bone_pose_rotation`) | Implemented (`UalClipSampler`). Cheap, deterministic, synced to simulation time, headless-testable. Good for full-body clips (fall, celebration) and for the IK override demo. |
| **Manual sampling → FighterPose goals** (sample bones, FK, extract pelvis / spine / neck / clavicle rotations, fist / ankle goals, elbow / knee poles, foot rotation, toes) | **Recommended.** Implemented (`UalHybridPoc.extract_goals`). Clips become one more pose source in the same space as PoseLibrary, so every existing layer, the blend helpers (`lerp_poses`, `add_delta`), the springs, the IK and the floor clamp keep working unchanged. Round trip measured: fists and ankles land within 2 cm of the clip (test `test_goal_extraction_round_trip`). |

### Frame order (per fighter, per render frame)

1. **Base clip(s)**: `UalClipSampler.sample(clip, t)` for the active base clip(s), weight
   blend between two clips in goal space (sample A → extract → sample B → extract →
   `lerp_poses`).
2. **Goal extraction** → `clip_pose: FighterPose`.
3. **Base pose** = `lib.stance` with the clip's channels blended in by a per-channel mask
   (replaces today's `p.assign(lib.stance)` in step 1 of `FighterAnimator.update`).
4. **Procedural deltas exactly as today**: lean, strike layer (`_strike_out`), block
   (`add_delta(lib.stance, lib.block, bw)`), locomotion, idle, hit reaction, damage states,
   celebration, secondary springs. Deltas that are computed relative to `lib.stance` stay
   relative to it.
5. **Overrides as today**: down states (DownPoses), grappling (GrapplePoses).
6. **IK**: `rig.apply(p)` (two-bone arms / legs, pole vectors, clavicles, gaze).
7. **Floor clamp**: `_keep_goals_above_floor(p)` before, `rig.floor_on` toe clamp inside
   apply, `_lift_root()` after — unchanged.

### Which layer each usable clip replaces

| Clip | Replaces | Channels (mask) | Notes |
| --- | --- | --- | --- |
| Idle | layer 5 `_idle` sway / breathing | ADD_SPINE_ROT, ADD_HIP_ROT, NECK_ROT, ADD_HIP_POS.y as an **additive** (clip pose minus its own first frame), weight ~0.5 | The clip is a relaxed arms-down, square stance. At full weight it is not a fighter; only its torso micro-motion is worth taking. Arms and feet stay procedural (guard, bladed stance). |
| Walk | part of layer 4 `_locomotion` | HIP_ROT, ADD_HIP_POS.y (bob / sway) and the knee-lift profile, forward walking only | Legs at full weight lose the orthodox bladed stance and only exist for forward motion. Keep the procedural foot placement (it is slide-free and handles all directions); borrow the pelvis / knee curves. |
| Hit_Head, Hit_Chest | layer 6 `_hit` | torso, neck, ADD_HIP_POS as an additive (clip − its LAST frame, which is neutral), scaled by `hit_strength`, mirrored for `hit_side`; arms masked to the guard | Both clips START at the peak recoil (head 7 cm back for Hit_Head, 22 cm for Hit_Chest) and only show the recovery (0.43 / 0.33 s), so they must be entered through the existing `HIT_ATTACK` 0.05 s ramp, never cut in. One variant each; needs procedural variation (side, strength, blocked) on top. |
| Death01 | layer 8 `&"falling"` for KO (`fall_kind = &"back"`, `ko`) | full body + root motion (0.65 m back) | Measured pelvis height: knees sag 0–0.6 s (0.91 → 0.69 m), collapse 0.6–1.0 s (→ 0.08 m), settled at 1.3 s, then held to 2.4 s. Start at ≈ 0.45 s (end of the sag, the KO already "grew out" of the rocked state) and play 0.45–1.3 s in `DamageSystem.FALL_TIME` (0.6 s, rate ≈ 1.4); hand over to DownPoses' lying pose with a 0.15 s goal blend. |
| Dance | layer 7 `_celebrate` | full body, arms free | Cartoony; acceptable for the winner only. |
| Punch_Jab / Punch_Cross | **nothing** | — | Strike timing and contact points are gameplay (StrikeData, 1 cm test). Measured: clip jab 0.87 s, fist reaches z = 0.82 m at 0.2 s and holds; game jab 0.34 s (0.10 / 0.06 / 0.18) to z = 1.05 m. Clip cross 1.0 s to z = 0.73 m; game cross 0.44 s to z = 1.10 m. The clips are 2.3–2.5x slower with 23–37 cm less reach. Use only as a reference for shoulder / hip rotation curves. |
| Getup | **nothing** | — | UAL1 has no getup from the mat (Sitting_Exit / Jump_Land are standing-up from a chair / a landing). Keep DownPoses. |

### Blend times (brief section 8; current project values take precedence)

| Transition | Time | How |
| --- | --- | --- |
| idle → move / move → idle | 0.12 / 0.16 s | weight follow (`_follow`-style critically damped) on the clip channel mask |
| change of direction | 0.12–0.16 s | procedural (unchanged) |
| idle → jab, strike → guard | 0.08 / 0.12 s | unchanged (`STRIKE_XFADE`); the clip layer is under the strike delta, so no extra fade |
| hit reaction onset | 0.05 s | `HIT_ATTACK` (unchanged); carry the previous reaction like `_hit_carry` |
| standing → KO fall clip | 0.10 s | inertial / dead blend from the current pose (same pattern as `_start_fix`, GRAPPLE_FIX_TIME) |
| fall clip → lying (DownPoses) | 0.15 s | goal-space `lerp_poses` |
| any → celebration | 0.3 s | weight follow |

All blends happen in goal space (FighterPose), never between bone quaternions of two IK
solutions: no elbow flips, no candy-wrapper twist, IK targets stay valid during the fade.

### Foot locking

- At load, per locomotion clip, mark foot contacts: ankle height < rest + 1.5 cm and clip
  ankle speed (in clip root space) < 0.25 m/s; store as intervals per foot.
- While a contact interval is active, hold the **world** ankle goal fixed (convert to model
  space each frame from `FighterMovement` x / z / yaw); at lift-off release it over 0.1 s.
- Match the clip to the simulation speed: playback rate = v_sim / v_clip, clamped to
  0.75–1.4; outside that range warp the stride (scale the swing foot displacement along
  the velocity). Measured clip speeds: Walk 1.0 m/s (character scale), the game walks at
  2.0 m/s forward and 3.2 m/s fast — Walk alone would need rate 2.0, i.e. cartoon cadence,
  so locomotion stays procedural (see table above).
- Acceptance: `test_anim_quality.gd::test_planted_feet_do_not_slide` must stay ≤ its
  current 9 % with the clip layer on.

### Southpaw / mirroring

Mirror in goal space: swap L/R channels and negate x of positions and the y / z of euler
channels. No mirrored clip assets needed.

### Cost

Per fighter and frame: 65 rotation + 2 position track interpolations, one FK pass over 65
bones and the extraction (~30 basis ops). Bindings (track → bone, rest correction
quaternions) are built once per clip; the per-frame path allocates nothing.

## Proof of concept (new files)

| File | Role |
| --- | --- |
| `scripts/animation/ual_clip_sampler.gd` | `UalClipSampler`: loads the library and the mannequin rests, binds tracks to the fighter skeleton with rest correction, `sample(clip, t, weight)` |
| `scripts/animation/ual_hybrid_poc.gd` | `UalHybridPoc`: `ik_override_hand()` (route A: clip bones + FighterRig two-bone IK for one hand) and `extract_goals()` (route B: clip → FighterPose) |
| `scripts/animation/clip_viewer.gd`, `scenes/clip_viewer.tscn` | viewer: clip (left) vs the current procedural animator in the same situation (right), arena lighting, contact sheet + Movie Maker loop |
| `tests/test_ual_clips.gd` | library / clip / bone mapping tests, round trip, IK accuracy |

Modes of the viewer (`-- --mode=`): `raw` (clip only), `ik` (Idle + left fist driven
guard ↔ jab by IK, `build/loops/ual_ik_Idle.avi`), `goals` (clip → FighterPose, guard hands
from PoseLibrary at 85 %, FighterRig solves; `ual_goals_Walk.avi`, `ual_goals_Idle.avi`,
`ual_goals_Punch_Jab.avi`).

```
Godot_v4.8-stable_win64.exe --path . --resolution 1280x720 --fixed-fps 60 ^
    --write-movie build/loops/ual_goals_Walk.avi res://scenes/clip_viewer.tscn ^
    -- --clip=Walk --mode=goals
```

## Suggested order

1. Death01 as the KO fall (largest visible gain, full-body, no gameplay coupling).
2. Hit_Head / Hit_Chest as additive torso recoil under the existing hit layer.
3. Idle torso micro-motion as an additive at low weight.
4. Dance for the winner.
5. Look for MMA-specific clips (stance idle, strafe, kicks, getups, stagger) — UAL1 does not
   have them; UAL2 is unchecked. Without them the clip layer stays an accent, not a base.

## Quality comparison: UAL1 clips vs the current procedural animation

Recordings: `build/loops/ual_<clip>.avi` + `ual_<clip>_sheet.png` (left: clip on our striker,
right: the current FighterAnimator in the matching situation, same lighting and camera);
`ual_ik_Idle`, `ual_goals_Idle`, `ual_goals_Walk`, `ual_goals_Punch_Jab` for the proof of
concept. Specialist's procedural loops for reference: `build/loops/before_*_sheet.png`.

Measured (tests / headless sampling):
- Retarget: all 195 tracks of every clip map onto the character; sampled Idle keeps both
  ankles 3–16 cm above the mat and the pelvis at 0.85–1.05 m.
- Goal round trip (clip → FighterPose → FighterRig): fists and ankles within 2 cm.
- IK override on a clip pose: fist within 1 cm of the target.
- Clip timing vs game: jab 0.87 s vs 0.34 s, cross 1.0 s vs 0.44 s, reach 23–37 cm
  shorter; Walk 1.0 m/s vs game walk 2.0 m/s; Hit_Head 0.43 s / Hit_Chest 0.33 s and both
  start at peak recoil; Death01 collapse 0.6–1.0 s after a 0.6 s sag.

Subjective (from the contact sheets and loops; not measured):

| Situation | UAL1 clip | Current procedural | Verdict |
| --- | --- | --- | --- |
| Idle | Organic weight shift and asymmetric drift, but a relaxed civilian stance: square feet, arms hanging. | Correct bladed stance, guard up, but the motion is a small regular bob: this is the "robotic" part. | Take only the clip's torso micro-motion (additive). |
| Walk | Natural heel-toe roll, knee lift, counter-rotation; casual stroll with swinging arms. | Guard and stance kept, slide-free feet, less weight transfer. `goals` mode (clip legs + procedural guard) looks the most alive of all tests but the stance turns square. | Keep procedural footwork; borrow pelvis / knee curves. |
| Jog / Sprint | Athletic but irrelevant in a cage (5.4 / 8.3 m/s). | — | No use. |
| Hit head / body | Small, already at peak on frame 0, one variant each. | Comparable amplitude, follows strength / side / blocked. | Small gain at most (additive recoil detail). |
| KO fall | Believable buckling knees, then collapse with weight; too long as is. | Quick and readable but stiffer (body goes down more like one piece). | Best candidate: retimed Death01 as the KO fall. |
| Getup | None (chair exit / jump landing only). | Knee-and-hand getup, reads well. | Keep procedural. |
| Jab / Cross | Slow, short, boxing-square, no lunge. | Snappy, accurate (1 cm), distinct profiles. | Keep procedural. |
| Celebration | Cartoon dance shuffle. | Arms-up turn to the crowd. | Procedural fits MMA better; Dance only as a variant. |

Overall: UAL1 is a general-purpose library with no fighting content. It cannot replace the
procedural MMA animation; it can add organic detail to the KO fall and the idle torso. For
the "robotic" impression the larger levers are MMA-specific motion data (stance idle,
footwork, hit reactions, getups — license to be checked per source) or, inside the existing
system, irregular (noise-based, non-repeating) idle and weight-shift layers.
