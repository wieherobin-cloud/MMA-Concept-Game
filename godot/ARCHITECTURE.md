# MMA Concept Game — Godot 4.8 architecture (contract)

Native Windows app built with Godot 4.8 (Forward+). It replaces the TypeScript/Three.js
browser prototype in the repository root, which stays as the reference implementation:
every gameplay rule and number below comes from `../src/**` (Phase 1 + 2) unless stated.

Editor binary: `C:\Users\robin\Tools\godot-4.8\Godot_v4.8-stable_win64.exe` (GUI) and
`..._console.exe` (headless, prints to stdout). Project root: `godot/` (this folder).

## Conventions

- GDScript with static typing everywhere (`var x: float`, typed arrays, `-> void`).
  Every script declares `class_name`. Tabs for indentation (Godot default). snake_case.
- **Simulation frame** (same as the prototype): metres; Y up; a fighter's `yaw = 0` faces +Z;
  forward = `(sin yaw, 0, cos yaw)`; fighter-local +X = the fighter's LEFT; right =
  `(-cos yaw, 0, sin yaw)`. Node3D `rotation.y = yaw` gives exactly this facing, and imported
  glTF characters face +Z. Fighters fight orthodox: the LEFT hand/leg leads.
- **Fixed-step simulation**: `Game._physics_process(delta)` runs at 60 Hz
  (`physics/common/physics_ticks_per_second=60`). All gameplay state lives in pure
  `RefCounted` classes (no Nodes, no scene tree access, deterministic, no `randf()`),
  so it is testable headless. Rendering interpolates with
  `Engine.get_physics_interpolation_fraction()` in `_process`. Do NOT enable Godot's
  built-in physics interpolation for fighters (we interpolate manually).
- Hot paths (per step / per frame) avoid creating Arrays, Dictionaries, Callables or
  Objects. Vector3/Transform3D are value types and fine.
- Data that the prototype keeps as `Record<...>` becomes `const` Dictionaries with
  StringName keys (`&"jab"`), snake_case field names (`punch_power`, `move_speed_mul`, …).

## Directory layout and ownership

| Path | Owner | Content |
| --- | --- | --- |
| `project.godot`, `scenes/main.tscn`, `scripts/core/game.gd`, `scripts/fighter/fighter.gd` | lead | composition root, fighter node, integration |
| `scripts/fighter/fighter_attributes.gd`, `fighter_movement.gd`, `octagon_bounds.gd`, `move_types.gd` | logic | port of `src/fighter/*` (not FighterModel) |
| `scripts/combat/*.gd` | logic | port of `src/combat/*` |
| `tests/*` | logic (+ others add their own `test_*.gd`) | headless test runner + ported unit tests |
| `scripts/world/*.gd`, `scripts/core/game_settings.gd`, `assets/textures/**`, `assets/hdri/**` | world | arena, lighting, environment, camera, quality presets |
| `scripts/ui/*.gd`, `scripts/core/input_setup.gd` | hud | HUD, perf overlay, settings bar, input actions |
| `scripts/fighter/fighter_visual.gd`, `scripts/animation/*`, `assets/characters/**`, `assets/animations/**` | characters | character model, animation (incl. grapple poses, UAL1 clip tools) |
| `scripts/combat/grapple_data.gd`, `grapple_system.gd`, `docs/phase5_grappling.md` | logic | Phase 5 grappling (contract in the doc) |
| `scripts/ai/*.gd` | logic | Phase 4 AI + Phase 5 grapple AI |
| `scripts/core/pad_input.gd` | hud | PS4 / DualShock 4 pad per device |
| `scripts/ui/menu/*.gd`, `scenes/menu_preview.tscn` | hud | Phase 6 menus |
| `scripts/audio/*.gd`, `assets/audio/**` | audio | procedural fight audio (Phase 7) |
| `docs/*.md` | lead (+ topic owners) | contracts and plans: `phase5_grappling.md`, `animation_specialist.md` (standing brief for animation work), `ual1_clips.md`, `ual1_hybrid_plan.md` |

Only edit files you own. Shared contract changes go through the lead.

## Public APIs

### Logic (pure, RefCounted)

```gdscript
class_name FighterAttributes  # static data
const MAX_HEALTH := 100.0
const ARCHETYPES := { &"striker": {...}, &"wrestler": {...}, &"bjj": {...} }
#   each: { id, name, archetype, preferred_range, attributes: { punch_power, punch_speed,
#   kick_power, kick_speed, movement, stamina, recovery, head_defense, body_defense,
#   leg_defense, wrestling, takedown_defense, ground_control, submission_attack,
#   submission_defense }, appearance: { skin: Color, hair: Color, shorts: Color,
#   shorts_trim: Color, gloves: Color, shoulder_width, bulk, height } }
static func attribute_modifier(v: float) -> float
static func movement_speed_modifier(v: float) -> float

class_name MoveIntent extends RefCounted     # x, z (world dir, |v|<=1), fast: bool
class_name MoveModifiers extends RefCounted  # speed_mul, accel_mul, can_rotate; reset()
class_name FighterMovement extends RefCounted
#   x, z, vx, vz, yaw, prev_x, prev_z, prev_yaw, attribute_speed_mul
#   reset(x, z, yaw), step(dt, intent: MoveIntent, target_x, target_z, mods: MoveModifiers)
#   local_forward_speed() -> float, local_right_speed() -> float, speed() -> float
#   static separate_fighters(a: FighterMovement, b: FighterMovement) -> void
class_name OctagonBounds extends RefCounted
#   _init(inradius: float); circumradius() -> float
#   constrain(m: FighterMovement, radius := FighterMovement.BODY_RADIUS) -> void
#   distance_to_fence(x, z) -> float
```

Combat (port of `src/combat/*`, same rules and numbers, same tests):

```gdscript
class_name CombatCommands extends RefCounted  # strike: StringName (&"" = none), body_level: bool, block: bool
class_name CombatAnimState extends RefCounted # strike: StringName, level: StringName (&"head"/&"body"),
#   strike_time, strike_time_scale, block, hit_zone: StringName (&"" none), hit_age,
#   hit_strength, hit_side, hit_blocked
class_name CombatEvent extends RefCounted     # type (&"hit"/&"blocked"), attacker (0/1), strike, zone,
#   damage, stamina_damage, counter: bool, position: Vector3
class_name HealthZones extends RefCounted     # head, body, leg_l, leg_r; reset()
class_name StrikeData                          # const STRIKES := { &"jab": {...}, ... }, phase helpers
class_name FighterCombatState extends RefCounted
#   _init(attributes: Dictionary); stamina, max_stamina, reset(), block_weight() -> float,
#   busy() -> bool, get_anim_state(out: CombatAnimState, alpha: float) -> void
class_name CombatSystem extends RefCounted
#   events: Array[CombatEvent] (pooled, valid until the next pre_step)
#   pre_step(dt, a, b) -> void   # before movement; writes a.modifiers / b.modifiers
#   post_step(dt, a, b) -> void  # after movement + separation + cage constraint
#   reset(a, b) -> void
#   fight_over: bool, winner: int (0 = a, 1 = b), method: StringName (&"ko"/&"tko"), fight_time
class_name DamageSystem  # Phase 3 (static): daze, rocked, body hurt, limp, knockdowns, KO/TKO
#   rules and numbers in the file header; state lives in FighterCombatState
#   (daze, knockdowns, down_state, ko, won, ...). CombatEvent.type adds &"rocked",
#   &"body_hurt", &"knockdown", &"ko", &"tko" (state changes of the defender).
#   CombatAnimState adds rocked, body_hurt, limp, limp_leg, down_state, down_time, ko,
#   fall_kind, fall_side, celebrate.
```

Grappling (Phase 5). The full contract (states, inputs, rules, layout, animation fields,
events) is [`docs/phase5_grappling.md`](docs/phase5_grappling.md); every number is in
`grapple_data.gd`.

```gdscript
CombatCommands.grapple: StringName      # edge: &"clinch" / &"takedown" / &"advance" (&"" = none);
#   GrappleSystem consumes it. Meaning depends on the grapple state and role.
class_name GrappleData                  # const tables; static map_strike(state, role, strike_id) -> StringName
class_name GrappleSystem extends RefCounted   # owned by CombatSystem as `combat.grapple`
#   state: &"" / &"clinch" / &"takedown" / &"guard" / &"half_guard" / &"side_control" /
#   &"mount" / &"back" / &"standup"; top (-1 when free), anchor_x/z/yaw, state_time,
#   prev_state, choke, choke_active
#   reset(seed); pre_step / post_step (called from CombatSystem); active(), on_ground(),
#   role_of(i), action_of(i), action_time_of(i), action_len_of(i), action_ok_of(i)
#   seeded RandomNumberGenerator: same seed, same fight
CombatSystem.reset(a, b, seed := 0)     # also resets the grapple with that seed
CombatSystem.method                     # &"ko" / &"tko" / &"submission"
DamageSystem.on_clean_hit(..., grounded := false)   # grounded: knockdown -> rocked; ground TKO
#   CombatAnimState adds grapple, grapple_role, grapple_time, grapple_prev, grapple_prev_role,
#   grapple_action, grapple_action_time, grapple_action_len, grapple_action_ok, choke, tapped.
#   CombatEvent.type adds &"clinch", &"clinch_break", &"takedown", &"sprawl", &"stuffed",
#   &"position", &"sweep", &"standup", &"choke", &"choke_escape", &"submission".
```

In every grapple state GrappleSystem writes `movement.x / z / yaw` itself (absolute), so the
separation and cage constraint have no effect there. On the ground the fighter's root is the
hips, not the feet.

A "combatant" is any object with: `movement: FighterMovement`, `attributes: Dictionary`,
`health: HealthZones`, `modifiers: MoveModifiers`, `commands: CombatCommands`,
`height_scale: float`, `combat: FighterCombatState`. `Fighter` (node) provides these; tests
use a small `TestCombatant extends RefCounted`.

### AI (Phase 4, pure, RefCounted)

```gdscript
class_name AIStyles      # LEVELS (Easy/Normal/Hard), STYLES per archetype, REACH table
class_name AIController extends RefCounted
#   _init(archetype, level, seed); configure(archetype, level); reset(seed)
#   step(dt, me, opp, bounds: OctagonBounds, intent: MoveIntent, fight_over) -> void
#   writes me.commands (strike, body_level, block, grapple) and intent, like player input
#   grapple_plan: StringName  # &"" / &"shoot" / &"clinch" / &"dive" (standing grapple plan)
class_name AIDuel extends RefCounted  # headless AI-vs-AI fight (tests, tests/ai_league.gd)
```

Grapple AI (Phase 5, `docs/phase5_grappling.md` section 8): the AI reads the grapple state
from the per-fighter view `FighterCombatState.g_*`, so it needs no reference to the
CombatSystem. `AIStyles.LEVELS` adds sprawl chance, choke_presses (hand-fighting presses per
second: 3 / 5 / 7), ground_think (seconds between grapple decisions), a grapple-rate
multiplier and cover_hurt. `AIStyles.STYLES` adds per archetype shoot_rate, shoot_follow,
shoot_after_hit, clinch_rate, dive / dive_hard, sprawl_mul and the tables `clinch` (break,
trip, strikes, knees), `top` (advance weight per position, ground and pound, elbow, body,
standup, choke_min) and `bottom` (escape, getup, sweep, up-punch, decision speed, reserve,
cover). It never starts a
grapple action while one of its own is still running.

### World

```gdscript
class_name GameSettings extends Node  # autoload "GameSettings"
#   enum Quality { LOW, MEDIUM, HIGH, ULTRA }; var quality: Quality; signal quality_changed(q)
#   set_quality(q), preset() -> Dictionary (msaa, fxaa/taa, scaling_3d_scale, shadow sizes,
#   ssao, ssil, sdfgi, volumetric_fog, glow, crowd_count, …); persisted in user://settings.cfg
class_name Arena extends Node3D       # builds cage, mat, posts, fence, stands, crowd, lights
#   const CAGE_INRADIUS := 4.6, FENCE_HEIGHT := 1.75; var bounds: OctagonBounds
#   apply_quality(preset: Dictionary) -> void; update_visual(time: float) -> void
class_name ArenaEnvironment extends WorldEnvironment  # sky/HDRI, tonemap, SSAO, SSIL, SDFGI,
#   glow, volumetric fog; apply_quality(preset)
class_name CameraController extends Camera3D  # broadcast camera, port of src/world/CameraController.ts
#   reset(), update_camera(delta, pos_a: Vector3, pos_b: Vector3), ground_basis() -> PackedFloat32Array [rx, rz, fx, fz]
#   set_grapple(state, top_world_pos, bottom_world_pos, bottom_yaw := NAN)  # every frame, before update_camera
#   grapple_state(); play_finish(kind, winner_pos, loser_pos); finish_active(); finish_time()
#   shake(strength); focus_point(); focus_half_width(); base_position(); base_look()
```

Camera rules (header of `camera_controller.gd`): every shot parameter (angle, distance,
height, look height, FOV) is a critically damped spring, no cuts. Grapple shots: clinch
tighter and lower, takedown drops to the ground framing, guard / half guard / side control /
mount a low 3/4 shot from the bottom fighter's head side, back and choke a front 3/4 shot.
`play_finish` is a push-in and orbit in real time (update_camera divides by
`Engine.time_scale`, so the slow motion does not slow the camera). `ground_basis()` is frozen
while the fighters are grounded and during the finish, then blends back, so the movement
input never flips. The camera body never enters the fence band.

### HUD

```gdscript
class_name InputSetup  # static func register_actions() -> void (called once by Game._ready)
#   actions: move_up/down/left/right, move_fast, block, body_level, strike_jab, strike_cross,
#   strike_lead_hook, strike_rear_hook, strike_uppercut, strike_leg_kick, strike_body_kick,
#   strike_head_kick, grapple_clinch (E), grapple_takedown (F), grapple_advance (G),
#   p2_* equivalents (arrows / numpad, Num / * -), reset_fight, toggle_perf, toggle_help (F1)
#   keys use physical_keycode (layout independent); gamepads are NOT in the InputMap
class_name PadInput extends RefCounted  # one DualShock 4 per device; Game owns pad1 (red), pad2 (blue if manual)
#   poll() once per physics step; poll_raw(lx, ly, rx, ry, l2, r2, buttons) holds the logic (tests)
#   outputs: move: Vector2, fast (R1), block (R2), body (L2), strike (edge), grapple (edge),
#   reset_pressed (Options), help_pressed (Touchpad), demo_pressed (Share); rumble(weak, strong, s)
#   mapping: □ jab, △ cross, ✕ leg kick, ○ body kick; L1 + □/△/✕/○ = lead hook / rear hook /
#   uppercut / head kick; right-stick flick ↑ clinch, ↓ takedown, ←/→ advance
#   (fires at 0.7, re-arms below 0.4); stick deadzone 0.2, trigger threshold 0.35
#   Game: the pad adds to the keyboard (stick wins when pushed, buttons OR-ed); Options =
#   pause when the menu exists, else rematch; hits / slams rumble the victim's pad
class_name Hud extends CanvasLayer
#   set_fighters(red: Dictionary, blue: Dictionary)  # archetype dicts (name, archetype)
#   update_combat(red, blue, now_ms: float)          # objects with health: HealthZones, stamina, max_stamina, block_weight()
#   show_combat_event(e: CombatEvent, attacker_corner: StringName)
#   update_grapple(state, top_corner: StringName, choke: float)  # every frame: position label + choke meter
#   set_fight_setup(red_id, blue_id, ai_level), set_pad_connected(p1, p2), set_help_visible(on), is_help_visible()
#   signals: quality_selected(q: int), perf_toggled, auto_block_toggled(on: bool), p2_control_toggled(on: bool), reset_requested,
#   fighter_selected(corner, id), ai_level_selected(level)
class_name FightBanner extends Control  # ROCKED / KNOCKDOWN callouts, KO / TKO / SUBMISSION result panel
#   show_callout(title, sub, color), show_result(method, winner_name, color, finish, seconds), clear()
class_name PerfOverlay extends Control  # FPS, avg, 1% low, frame ms, draw calls, primitives, VRAM
```

### Menus (Phase 6, `scripts/ui/menu/`)

```gdscript
class_name MainMenu extends CanvasLayer  # PROCESS_MODE_ALWAYS; built in code once in _ready()
#   screens: &"title", &"select", &"settings", &"controls", &"pause", &"results"
#   (sub-screens pushed on a stack, back pops). show_title(), show_select(), show_pause(info),
#   show_results(stats: Dictionary), hide_all(), is_open(); in_fight: Esc / Options open pause
#   signals: fight_requested(red_id, blue_id, blue_control, ai_level), demo_requested,
#   rematch_requested, resume_requested, quit_requested, pause_requested, main_menu_requested,
#   quality_selected(q)
#   input: mouse, keyboard (arrows, Enter / Space, Esc) or pad (D-pad / left stick, ✕, ○)
class_name MenuSettings extends RefCounted  # fullscreen, vsync, master_volume in user://menu_settings.cfg
#   (graphics quality stays in GameSettings / user://settings.cfg)
class_name FightStats extends RefCounted    # reset(), sample(red.combat, blue.combat), record(e),
#   to_dict(winner, method, finish, time, red_id, blue_id) -> results Dictionary
#   per corner: thrown, landed, blocked, takedowns, knockdowns
class_name MenuStyle, MenuOption, AttributeChart, MenuPreview  # look, option rows, attribute chart, test bed
```

Wiring (in `Game`): the menu never touches the tree's pause state; Game sets
`get_tree().paused = true` on `pause_requested` and `false` on resume, rematch, fight and main
menu. The fight nodes keep PROCESS_MODE_INHERIT, so they stop while paused. The game starts on
the title over an AI-vs-AI demo; `fight_requested` replaces the demo with the chosen fight.
The results screen opens 3.5 s after the result panel. The menu is not created with
`--nomenu`, `--smoke`, `--benchmark` or `--demo`.

### Audio (Phase 7, `scripts/audio/`)

```gdscript
class_name FightAudio extends Node   # owned by Game
#   setup(rng_seed := 0, async := false) (Game: async, background thread); is_ready()
#   on_combat_event(e, positions: PackedVector3Array)  # [fighter a floor pos, fighter b floor pos]
#   set_crowd_hype(h) every frame; bell(count); whoosh(pos, kick, near_miss); roar(i); reset()
#   grunts_enabled := false, exhale_enabled := true
class_name AudioBank extends RefCounted   # build() synthesizes every variant of every sound once (seeded)
class_name AudioSynth extends RefCounted  # DSP building blocks (noise, filters, envelopes)
# scripts/audio/render_audio.gd (extends SceneTree): writes res://build/audio/<name>_<variant>.wav
#   and fight_demo.wav (17 s offline mix) for listening outside the game
```

No sample files: everything is synthesized deterministically. Impacts play on a fixed pool
of 16 AudioStreamPlayer3D (oldest voice stolen), so events allocate nothing. Buses are made at
runtime: Master (compressor + limiter), SFX (light reverb), Crowd. Candidate CC0 sample
sources (not downloaded) are in `assets/audio/CC0_SOURCES.md`.

### Characters

```gdscript
class_name FighterVisual extends Node3D
#   setup(def: Dictionary) -> void    # build/instance the character, tint shorts/gloves/skin per appearance
#   update_visual(delta: float, loco_forward: float, loco_right: float, anim: CombatAnimState) -> void
class_name GrapplePoses extends RefCounted  # Phase 5 key poses (clinch, takedowns, ground, strikes, RNC)
#   driven only by the Phase 5 CombatAnimState fields; owned by FighterAnimator (`grapples`)
#   evaluate() -> root transform; `live` = how much of the standing layers stays on (1 standing, 0 ground)
#   ground_layers(): small hit reactions, cover-up, rocked, KO, choke reactions. No allocations.
```

Animation tools (not used by the game loop):
- `AnimLoops` (`anim_loops.gd`): scripted fights through the real simulation, filmed for
  before / after comparison. `res://scenes/character_preview.tscn -- --loops --seq=<footwork|combo|kicks|hits|knockdown|grapple> --tag=<before|after>`
  (with `--write-movie`), `-- --loops-compare --seq=<name>` builds the comparison sheet.
  Output in `build/loops/`.
- UAL1 clips (Quaternius, CC0, `assets/animations/ual1/`): `UalClipSampler` samples clips
  onto the fighter skeleton by hand (same UE5 bone names, model-space rest deltas, no
  retarget); `UalHybridPoc` turns a clip pose into FighterPose goals; `ClipViewer`
  (`scenes/clip_viewer.tscn -- --clip=<name> [--mode=raw|ik|goals]`) shows a clip next to
  the procedural animator. Plan and status: `docs/ual1_hybrid_plan.md`; clip list:
  `docs/ual1_clips.md`. FighterAnimator does not use clips yet.
- Rules for anyone changing animation: `docs/animation_specialist.md`.

## Testing

- `tests/test_runner.gd` (extends SceneTree): finds `tests/test_*.gd`, runs every `test_*`
  method, prints `PASS/FAIL name`, a summary, and quits with exit code 0/1.
  Run: `Godot_v4.8-stable_win64_console.exe --headless --path godot --import` once, then
  `... --headless --path godot --script res://tests/test_runner.gd`.
- In-game measurement: run the main scene with `-- --benchmark` to cycle quality presets and
  write FPS stats to `user://benchmark.json` (lead implements in game.gd).

Commands (from inside `godot/`; `godot` = `Godot_v4.8-stable_win64_console.exe`):

```bash
godot --headless --path . --import                                  # once, and after adding assets
godot --headless --path . --script res://tests/test_runner.gd       # unit tests
godot --headless --path . -- --smoke                                # end-to-end run through key events
godot --headless --path . --script res://tests/ai_league.gd -- fights=N   # AI-vs-AI report (also only=<filter>)
godot --headless --path . --script res://scripts/audio/render_audio.gd    # sounds -> build/audio/
```

Run modes of the main scene (user args after `--`): `--nomenu` (straight into a fight),
`--demo` (AI vs AI), `--smoke`, `--benchmark`. Only the plain start creates the menu.

### Hit volumes (hurt pose bank)

The damage volumes (`HurtVolumes`, tested by `HitDetection.test_strike`) follow the rendered
body through `HurtProxy`, which looks key poses up in `scripts/combat/data/hurt_poses.res`
from simulation state only (rendering never feeds back into the sim). That file is generated
from the real animator and skeleton. **Re-bake it after any change to the animation**
(FighterAnimator, PoseLibrary, GrapplePoses, DownPoses, HitReactions, character models):

```bash
godot --headless --path . --script res://tools/hitbox/hurt_bake.gd          # ~70-90 s, deterministic
godot --headless --path . --script res://tests/test_runner.gd -- --filter=test_hurt_volumes
```

- After a change of the bank layout (`HurtProxy.T_*` / `TRACKS`) bake **twice**: the first
  run warns "hurt pose bank missing or stale" because its reaction scenarios still run on
  the old bank. The bake prints holes ("not baked") separately; there should be none.
- `test_hurt_volumes` fails with "re-bake with tools/hitbox/hurt_bake.gd?" when the bank no
  longer matches the render (p95 limits per state, cm).
- Diagnostics: `tools/hitbox/hurt_measure.gd -- --noidle [--seqs=stand,strikes,damage,grapple,clinch]`
  (error table per state), `hurt_ab.gd -- fights=12` (legacy vs body volumes A/B),
  `hurt_close_range.gd` (punch outcomes at 0.6-1.0 m), `hitbox_shots.gd` (screenshots,
  GUI exe). In game: F4 or `--hitboxes` shows the volumes.
