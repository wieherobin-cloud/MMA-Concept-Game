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
| `scripts/fighter/fighter_visual.gd`, `scripts/animation/*`, `assets/characters/**`, `assets/animations/**` | characters | character model, animation |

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
#   writes me.commands (strike, body_level, block) and intent, like player input
class_name AIDuel extends RefCounted  # headless AI-vs-AI fight (tests, tests/ai_league.gd)
```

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
```

### HUD

```gdscript
class_name InputSetup  # static func register_actions() -> void (called once by Game._ready)
#   actions: move_up/down/left/right, move_fast, block, body_level, strike_jab, strike_cross,
#   strike_lead_hook, strike_rear_hook, strike_uppercut, strike_leg_kick, strike_body_kick,
#   strike_head_kick, p2_* equivalents (arrows / numpad), reset_fight, toggle_perf
class_name Hud extends CanvasLayer
#   set_fighters(red: Dictionary, blue: Dictionary)  # archetype dicts (name, archetype)
#   update_combat(red, blue, now_ms: float)          # objects with health: HealthZones, stamina, max_stamina, block_weight()
#   show_combat_event(e: CombatEvent, attacker_corner: StringName)
#   signals: quality_selected(q: int), perf_toggled, auto_block_toggled(on: bool), p2_control_toggled(on: bool), reset_requested
class_name FightBanner extends Control  # ROCKED / KNOCKDOWN callouts, KO / TKO result panel
#   show_callout(title, sub, color), show_result(method, winner_name, color, finish, seconds), clear()
class_name PerfOverlay extends Control  # FPS, avg, 1% low, frame ms, draw calls, primitives, VRAM
```

### Characters

```gdscript
class_name FighterVisual extends Node3D
#   setup(def: Dictionary) -> void    # build/instance the character, tint shorts/gloves/skin per appearance
#   update_visual(delta: float, loco_forward: float, loco_right: float, anim: CombatAnimState) -> void
```

## Testing

- `tests/test_runner.gd` (extends SceneTree): finds `tests/test_*.gd`, runs every `test_*`
  method, prints `PASS/FAIL name`, a summary, and quits with exit code 0/1.
  Run: `Godot_v4.8-stable_win64_console.exe --headless --path godot --import` once, then
  `... --headless --path godot --script res://tests/test_runner.gd`.
- In-game measurement: run the main scene with `-- --benchmark` to cycle quality presets and
  write FPS stats to `user://benchmark.json` (lead implements in game.gd).
