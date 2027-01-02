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
| `scripts/combat/fight_manager.gd`, `scorecard.gd` | logic | rounds, clock, bell, breaks, judges (master specification part 11) |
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
#   static keep_apart(a, b, bounds: OctagonBounds) -> void   # separation + cage, twice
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
#   step(dt, a, b, bounds, rounds: FightManager = null) -> void   # one whole fight step: pre_step,
#                                # movement, keep_apart, post_step. Game, tests and tools call this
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
#   Knockout: a clean head hit of >= KO_MIN_DAMAGE whose ko_power(damage, counter, flush)
#   reaches ko_limit(state, head health); BIG_SHOT of it is a knockdown. `flush` (0..1, how
#   squarely it lands) comes from HitDetection.head_flush, kept in last_hit_flush. No dice and
#   no idea who controls a fighter. State: getup_guard (no new knockdown after getting up),
#   head_out, and the referee's counts unanswered (on the feet) and ground_hurt (on the ground).
#   Balance assumptions and measurements: docs/ko_auswertung.md, tests/ko_report.gd.
# StaminaSystem: every penalty is a curve(values at 50, 25, 10, 0 stamina). spend() pays for an own
#   action, drain() takes stamina from a fighter who was hit (light hits stop at LIGHT_FLOOR).
#   A strike's power is fixed at its start (state.power). docs/ausdauer_auswertung.md,
#   tests/stamina_report.gd.
#   Body-shot stun ("wind knocked out", standing strikes only): a clean body hit that caused
#   no body hurt / knockdown may stun for STUN_TIME_MIN..MAX s (0.4-0.6, by damage). Chance
#   from STUN_CHANCE_KICK / _PUNCH x damage x counter / body_defense x fatigue, capped at
#   STUN_CHANCE_MAX; the roll is a hash of the fight state (deterministic). Stunned: no
#   strikes, no guard, move x STUN_MOVE_MUL, the strike in progress is lost. Some liver shots
#   become a body hurt instead (LIVER_SHARE). No new stun for STUN_COOLDOWN s afterwards or
#   while doubled over. `DamageSystem.stun_enabled = false` turns it off (A/B balance runs).
#   CombatAnimState adds stun, stun_time and, for HitReactions, hit_strike, hit_counter,
#   hit_leg, hit_liver, hitstun and hit_seq (clean hits taken so far,
#   FighterCombatState.last_hit_seq). The reaction variant is
#   posmod(hit_seq + int(strength x 7) + (side < 0), 3), from simulation values only, so
#   HurtProxy can pick the same variant.
```

Grappling (Phase 5). The full contract (states, inputs, rules, layout, animation fields,
events) is [`docs/phase5_grappling.md`](docs/phase5_grappling.md); every number is in
`grapple_data.gd`.

```gdscript
CombatCommands.grapple: StringName      # edge: &"clinch" / &"takedown" / &"advance" (&"" = none);
#   GrappleSystem consumes it. Meaning depends on the grapple state and role.
#   grapple_dir (side of an advance / escape) and deny (direction held with block to stop the
#   opponent's transition): &"left" / &"right" / &"up" / &"down" as seen on the screen
class_name GrappleData                  # const tables; static map_strike(state, role, strike_id) -> StringName
class_name GrappleSystem extends RefCounted   # owned by CombatSystem as `combat.grapple`
#   state: &"" / &"clinch" / &"takedown" / &"guard" / &"half_guard" / &"side_control" /
#   &"mount" / &"back" / &"standup"; top (-1 when free), anchor_x/z/yaw, state_time,
#   prev_state, choke, choke_active
#   reset(seed); pre_step / post_step (called from CombatSystem); active(), on_ground(),
#   role_of(i), action_of(i), action_time_of(i), action_len_of(i), action_ok_of(i)
#   position duel (transitions with a direction, blocks, counters): dir_of(i), deny_of(i),
#   counter_of(i), recover_of(i); static transition_time(...) and *_chance(...)
#   debug_enter(state, top, a, b), force_roll, last_chance: hooks for tests and tools
#   seeded RandomNumberGenerator: same seed, same fight
CombatSystem.reset(a, b, seed := 0)     # also resets the grapple with that seed
CombatSystem.method                     # &"ko" / &"tko" / &"submission"
DamageSystem.on_clean_hit(..., grounded := false, strike := &"", flush := 0.5)
#   grounded: knockdown -> rocked; ground TKO
#   CombatAnimState adds grapple, grapple_role, grapple_time, grapple_prev, grapple_prev_role,
#   grapple_action, grapple_action_time, grapple_action_len, grapple_action_ok, choke, tapped,
#   standup_len (the winner takes longer to get up than two fighters separating),
#   grapple_landing (during &"takedown": the state it lands in, &"guard" / &"half_guard" /
#   &"side_control", else &""; from FighterCombatState.g_landing, so the takedown animation
#   ends in the right ground pose).
#   Render-side partner fields (Fighter.render_update fills them, opp_valid = true):
#   opp_pos, opp_yaw, opp_height, opp_guard, and opp_grapple_action / _time / _len / _ok (the
#   partner's running action). GrapplePoses uses them for partner reactions: the shooter is
#   flattened by a sprawl, the top is lifted by bridges / hip bumps, follows a back escape.
#   Clinch (ClinchPoses): grapple_dir, grapple_deny, clinch_cage (&"pressing" / &"pinned"), clinch_swing
#   (what is left of the swing off the fence, 1..0, + left), clinch_push, opp_grapple_dir, opp_clinch_push;
#   opp_body (the partner as drawn last) carries the grips.
#   CombatEvent.type adds &"clinch", &"clinch_break", &"takedown", &"sprawl", &"stuffed",
#   &"position", &"sweep", &"standup", &"choke", &"choke_escape", &"submission",
#   &"denied" (a transition was blocked; `counter` = timed) and &"held" (it failed by strength).
```

`FollowUpSystem` (`combat.follow`) runs between the standing and the grapple rules: strikes at a fighter
who falls or lies on the mat (docs/nachsetzen.md). While `fu_stance` is set it writes the attacker's
`movement` (his step to the spot, `_place`); a downed fighter is pinned against the separation. Its
results (fight_over, winner, method) are copied by CombatSystem like those of GrappleSystem. The dive
itself belongs to GrappleSystem (`_dive`), its punch lands through `follow.land`.

In every grapple state GrappleSystem writes `movement.x / z / yaw` itself (absolute), so the
separation and cage constraint have no effect there. On the ground the fighter's root is the
hips, not the feet.

Rounds and judges. `Game` and `AIDuel.run_rounds()` drive the same `FightManager`; without it
(AI league, most tests) a fight is one endless round, exactly as before.

```gdscript
class_name FightManager extends RefCounted  # phases &"round" -> &"bell" -> &"break" -> &"round" ... &"over"
#   per step: pre_step(a, b) before CombatSystem.pre_step, move(dt, a, b) instead of the two
#   movement steps (both inside CombatSystem.step), step(dt, combat, a, b) after it
#   event: &"bell" / &"break" / &"round" / &"decision" in the step it happens, else &""
#   rounds := 3, round_seconds := 180, break_seconds := 60 (set before reset())
#   phase, round_no, round_time, clock(), clock_text(s), live(), last_round(), fade(), skip(), saved
#   card: Scorecard; the decision sets CombatSystem.fight_over, winner and method &"decision"
CombatSystem.stop_play(a.combat, b.combat), resume_play(), in_play   # the bell and the next round
class_name Scorecard extends RefCounted     # three judges, 10-9 rounds
#   tallies[round]: points per category (STRIKING, GRAPPLING, KNOCKDOWNS, SUBMISSIONS) and corner
#   record(event, top), sample(dt, grapple) while the round runs; end_round(); decide()
#   round_score(round, judge), middle_score(round), total(judge) -> Vector2i(red, blue)
#   winner (-1: a draw), verdict_text() -> "Unanimous decision", "Split draw", ...
```

- **The bell** (`stop_play`) ends what is running without a cut: a strike that has not come out
  yet is broken off, one that is landing still counts, a choke is let go, a clinch opens, the pair
  on the ground gets up, a downed fighter gets up in peace. Nobody takes commands
  (`FightManager._hold`). Each walks off as soon as he is free; when both are, the break follows.
- **The break** cuts to the corners behind a short fade. `FighterCombatState.new_round()` clears
  what wears off (daze, stun, knockdown state) and keeps damage and knockdown count. Stamina
  rises by `RECOVERY` of what is missing, scaled by the `recovery` attribute; skipping the break
  does not change that.
- **At ease:** `resting` is set from the bell to the next round and after the last bell (render
  only, `CombatAnimState.at_ease`, also for a beaten fighter): they turn (`TURN_RATE`), stroll and
  stand with their hands down (see Characters, layer 4).
- **Scoring** is in units of damage, never by the number of strikes. Every weight is in the
  header constants of `scorecard.gd`.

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
#   run(max_seconds): one endless round; run_rounds(rounds, seconds): the whole fight with a decision
```

Grapple AI (Phase 5, `docs/phase5_grappling.md` section 8): the AI reads the grapple state
from the per-fighter view `FighterCombatState.g_*`, so it needs no reference to the
CombatSystem. `AIStyles.LEVELS` adds sprawl chance, choke_presses (hand-fighting presses per
second: 3 / 5 / 7), ground_think (seconds between grapple decisions), deny / deny_wrong /
chain / pace / ground_iq (blocking, follow-ups and tempo in the position duel), a grapple-rate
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
height, look height, FOV) is a critically damped spring, no cuts. Standing, a fighter fills a
good half of the picture height; the camera backs off beyond 2.9 m of separation and when one
fighter is nearer to it. `tools/qa/qa_camera.tscn` measures all this on whole fights. Grapple shots: clinch
tighter and lower, takedown drops to the ground framing, guard / half guard / side control /
mount a low 3/4 shot from the bottom fighter's head side, back and choke a front 3/4 shot.
`play_finish` is a push-in and orbit in real time that opens again for the winner's raised arms (update_camera divides by
`Engine.time_scale`, so the slow motion does not slow the camera); after a submission the
seated shot opens to a standing one while the winner gets up. `ground_basis()` is frozen
while the fighters are grounded and during the finish, then blends back, so the movement
input never flips. The camera body never enters the fence band.

### HUD

```gdscript
class_name InputSetup  # static func register_actions() -> void (called once by Game._ready)
#   actions: move_up/down/left/right, move_fast, block, body_level, strike_jab, strike_cross,
#   strike_lead_hook, strike_rear_hook, strike_uppercut, strike_leg_kick, strike_body_kick,
#   strike_head_kick, grapple_clinch (E), grapple_takedown (F), grapple_advance (G),
#   evade (C; P2: Num +), p2_* equivalents (arrows / numpad, Num / * -), reset_fight, toggle_perf, toggle_help (F1)
#   keys use physical_keycode (layout independent); gamepads are NOT in the InputMap
class_name PadInput extends RefCounted  # one DualShock 4 per device; Game owns pad1 (red), pad2 (blue if manual)
#   poll() once per physics step; poll_raw(lx, ly, rx, ry, l2, r2, buttons) holds the logic (tests)
#   outputs: move: Vector2, fast (R1), block (R2), body (L2), strike (edge), grapple (edge),
#   reset_pressed (Options), help_pressed (Touchpad), demo_pressed (Share); rumble(weak, strong, s)
#   mapping: □ jab, △ cross, ✕ leg kick, ○ body kick; L1 + □/△/✕/○ = lead hook / rear hook /
#   uppercut / head kick; right-stick flick ↑ clinch, ↓ takedown, ←/→ advance (`grapple_dir`)
#   (fires at 0.7, re-arms below 0.4; rolled on to the other side it fires again); R2 held +
#   stick: `deny` (held direction, from 0.5); ←/→, or any direction with R2 held, also sets `evade`
#   (screen direction) and `evade_grapple` (the grapple meaning of the same flick); stick deadzone 0.2, trigger threshold 0.35
#   Game: the pad adds to the keyboard (stick wins when pushed, buttons OR-ed); Options =
#   pause when the menu exists, else rematch; hits / slams rumble the victim's pad
class_name Hud extends CanvasLayer
#   set_fighters(red: Dictionary, blue: Dictionary)  # archetype dicts (name, archetype)
#   update_combat(red, blue, now_ms: float)          # objects with health: HealthZones, stamina, max_stamina, block_weight()
#   show_combat_event(e: CombatEvent, attacker_corner: StringName)
#   update_grapple(state, top_corner: StringName, choke: float)  # every frame: position label + choke meter
#   update_round(rounds: FightManager)               # every frame: round, clock, dark around the cuts
#   show_break(rounds, red, blue, names), update_break(rounds, red, blue, players, delta), hide_break(),
#   cover_break() (pause screen on top)              # RoundPanel: round score, condition of both, totals
#   update_ground_duel(on, centre, red, blue, players, delta)  # every frame: GroundDuelView, the arrows,
#   shields and counter ring of the position duel (centre: screen position between the fighters)
#   set_fight_setup(red_id, blue_id, ai_level), set_pad_connected(p1, p2), set_help_visible(on), is_help_visible()
#   signals: quality_selected(q: int), perf_toggled, auto_block_toggled(on: bool), p2_control_toggled(on: bool), reset_requested,
#   fighter_selected(corner, id), ai_level_selected(level)
class_name FightBanner extends Control  # ROCKED / KNOCKDOWN / ROUND callouts, KO / TKO / SUBMISSION /
#   DECISION / DRAW result panel. show_callout(title, sub, color), clear(),
#   show_result(method, winner_name, color, finish, seconds, round_no)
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
class_name MenuSettings extends RefCounted  # fullscreen, vsync, master_volume, round_minutes (3 or 5) in
#   user://menu_settings.cfg; full screen is MODE_EXCLUSIVE_FULLSCREEN
#   (graphics quality stays in GameSettings / user://settings.cfg)
class_name FightStats extends RefCounted    # reset(), sample(red.combat, blue.combat), record(e),
#   to_dict(winner, method, finish, time, red_id, blue_id) -> results Dictionary
#   per corner: thrown, landed, blocked, takedowns, knockdowns, submissions, control (s on top);
#   after a decision also verdict and judges (scores per judge and round, drawn by JudgesRow)
class_name MenuStyle, MenuOption, AttributeChart, MenuPreview  # look, option rows, attribute chart, test bed
```

Wiring (in `Game`): the menu never touches the tree's pause state; Game sets
`get_tree().paused = true` on `pause_requested` and `false` on resume, rematch, fight and main
menu. The fight nodes keep PROCESS_MODE_INHERIT, so they stop while paused. The game starts on
the title over an AI-vs-AI demo; `fight_requested` replaces the demo with the chosen fight.
That demo is one long round without a bell (`TITLE_ROUND`). `reset_fight()` knows it by the
hidden HUD, so set `hud.visible` before calling it.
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
#   setup(def: Dictionary, corner := &"") -> void    # build/instance the character; shorts and glove straps
#     get the colour of the corner (gear.gdshader), def.second_look = the second outfit of a mirror match
#   update_visual(delta: float, loco_forward: float, loco_right: float, anim: CombatAnimState) -> void
#   show_marks(marks: FightMarks) -> void            # sends them to the skin shader, only when one changed visibly
class_name FightMarks extends RefCounted  # redness, bruises, swelling, sweat; owned by Fighter (`marks`)
#   on_hit(e, state) from Game._on_combat_event ("hit", "blocked"); update(dt, stamina); reset() at a new fight
#   red(region), bruise(region), sweat: 0..1. Presentation only, nothing in the simulation reads it
class_name GrapplePoses extends RefCounted  # Phase 5 key poses (clinch, takedowns, ground, strikes, RNC)
#   driven only by the Phase 5 CombatAnimState fields; owned by FighterAnimator (`grapples`)
#   evaluate() -> root transform; `live` = how much of the standing layers stays on (1 standing, 0 ground)
#   ground_layers(): small hit reactions, cover-up, rocked, KO, choke reactions. No allocations.
#   ground strikes: trunk and shoulder wind up and drive, the glove / elbow / knee stops on the
#   partner's body; the head of a lying fighter rests on the mat
class_name HitReactions extends RefCounted  # owned by FighterAnimator (`hit_reactions`)
#   setup(lib); evaluate(dt, cs: CombatAnimState, guard_w) -> FighterPose (additive delta)
class_name BodyCollision extends RefCounted # owned by Game (`body_collision`)
#   resolve(va: FighterVisual, vb: FighterVisual, dt := 1/60) (vb null: self only); measure(va, vb); pair_name()
#   enabled, measure_after, transition_limbs; worst_self, worst_inter, worst_head (+ *_pair), guards, resolves, last_shift
```

**Animation layer stack** (`FighterAnimator.update`, render frequency, no allocations; the
file header lists every layer). Goals are in model space (FighterPose), FighterRig solves
two-bone IK. Standing, in order:

1. Base stance plus a lean into the movement.
2. Strike layer: key curves evaluated from the simulation's strike time (full extension
   exactly at the start of the active phase).
3. Block layer, weighted by `anim.block` and damped while striking.
4. Locomotion, MMA **step-drag** (`_locomotion`, `_plan_steps`). The foot on the side of travel
   steps first (forward: lead foot, back: rear foot, sideways: the outside foot), the other one
   closes the stance after it.
   - *Rhythm* (`_gait`): 0.15–0.21 s per step, 4 steps per second at a slow walk, 7 at normal
     speed, 8 at a run. Faster means longer steps, with the second foot closer behind.
   - *Plan* (`_ahead`, `_landing`): a step goes to where the body will be when the foot lands
     (speed, acceleration, turning). It stays within the leg's reach, keeps the feet `FEET_GAP`
     apart along the way and `MIN_WIDTH` across, and ends in the stance when he stops. What is
     left over then is set right by one short step.
   - *Planted feet* are pinned to the world and move exactly against the way the body really made
     since the last frame, so they do not slide when he is pushed or held either. When the two are set
     apart in one step (a broken clinch, faster than `SET_SPEED`) the feet stay and he steps after.
     A foot further than `REACH_STEP` from its spot must step.
   - *Roll* (`_roll_foot`, `_keep_feet_in_reach`): push-off over the ball of the foot, toes up before
     the landing. The rear heel rises by just as much as the leg needs; only then the hips sink. In
     punches the foot turns on its ball.
   - *Body* (`_ride`): the hips tip over the standing leg, the chest turns against them, trunk and
     guard give at every landing (a damped spring).
   - *Takedown shot* (`_shot_step`): one deep step of the lead foot that lands where the shot ends;
     the rear foot is pulled along on its toes. In every other hold the poses own the feet.
   - Punches can ask a reach-assist step that lands by contact, and the second foot drags in after it.
   - *At ease* (`EasePose`, `_at_ease`, `_loose`): when the fight is not on, the base pose goes from the
     guard to an upright stand with hanging arms, and the same planner walks one foot past the other
     (`STROLL_*`) with the arms swinging against the legs. After a moment of standing the hands go to
     the hips. The stance spots change at once, the feet step there; what the body would jump by
     fades out (`_moved`). With the weight at 0 nothing of the fight changes. `tests/test_at_ease.gd`.
   - `tests/test_footwork.gd` holds all of it to numbers (slide of planted feet, steps per second, swing
     time, distance between the feet, hip height, stopping).
5. Idle life (bounce, breathing, guard sway; `idle_enabled = false` in tests).
6. Hit reactions: `HitReactions.evaluate` (scripts/animation/hit_reactions.gd), driven only
   by CombatAnimState. They are strike-specific and passive: no anticipation, the onset
   comes on the frame of the hit, then follow-through in the order head, torso, hips, guard.
   - Straight shots snap the head back; hooks rotate it away from the punching hand;
     uppercuts lift the chin.
   - Body punches fold the body; body kicks and liver shots fold it with a delayed pain onset.
   - Leg kicks buckle the knee; a hard kick sweeps the foot and sets it down in place.
   - Blocked shots drive the arms back into the head or ribs.
   - Counters scale everything by `COUNTER_MUL`. A new hit carries a running reaction over
     `CARRY` s.
   - Sustained layers: the doubled-over body hurt and the body-shot stun (sunk posture, the
     guard drifts down, the knees wobble).
   - The weight is `1 - 0.7 x strike envelope`, so a strike thrown out of a reaction still
     lands its keys.
7. Damage states (rocked wobble, body hurt, limp) and the celebration; the weights ease in
   and out through critically damped follows.
8. Secondary motion (`secondary_enabled`): spring-filtered torso and head channels. Hands and
   feet stay exact IK goals; the main torso rotation is filtered only outside strikes.

Then down states and grappling replace the pose:

- **Down states** (DownPoses): falls, lying, KO and get-up, with `root_xf` and goals kept
  above the mat.
  - `clip_ko_enabled` (default on) uses the UAL1 Death01 clip for a backward KO fall.
  - **KO secondary motion** (`DownPoses.ko_secondary`, back and face-down KO variants): the
    fists, ankles and head follow the keyed fall on damped springs. The result is lag, then
    overshoot and bounce when the body meets the mat (a stiff damped contact with friction),
    then rest; the head point's lag becomes a nod or whip about the neck.
  - The springs are integrated at a fixed step (`SEC_H` = 1/120 s) along the fall timeline
    from its start, so a given fall time gives the same pose at any frame rate. They fade
    out over `SEC_FADE` at the end of the settle window `SEC_TAIL`. `sec_mask` selects the
    points (debug).
- **Grappling** (GrapplePoses): the grapple key pose replaces the pose; the standing layers
  are added back by `live`, the ground layers by `1 - live`. Changes get a short dead blend
  from the last rendered pose.

**BodyCollision** (`scripts/animation/body_collision.gd`) is a render-only correction with
no gameplay effect. `Game._process` calls `body_collision.resolve(red.visual, blue.visual,
delta)` after both `render_update` calls.

- **Body model:** 17 capsules per fighter (head, neck, chest, abdomen, pelvis, upper arms,
  forearms, gloves, thighs, shins, feet). They are sized to the character mesh at p70 of the
  vertex distance by `tools/body/body_fit.gd`.
- **What it checks:**
  - self-penetration: gloves, forearms or elbows in the own head, torso or legs; legs
    through each other; one arm through the other;
  - inter-fighter penetration: any part of one fighter in any part of the other.
- **Solver:** candidate pairs come from bounding tests. Then a Gauss-Seidel loop (`SWEEPS` per IK
  solve) runs over 9 nodes (hands, elbows, knees, feet, head) with mobility weights (`MOB_*`,
  floor `MIN_WEIGHT`). Contact at the surface stays allowed (a landed glove, grips, the
  choking arm round the neck); only the depth inside the surface is removed.
- **Writing back:** the solver output becomes:
  - hand goals and the foot goals of lifted feet (planted feet never move);
  - elbow and knee pole turns (at most `MAX_POLE_TURN`, smoothstep fade);
  - a head turn about the neck (`FighterRig.head_push`);
  - a pelvis shift between the torsos (`ADD_HIP_POS`, at most `MAX_SHIFT`).
  FighterRig then re-solves the IK (`reapply`).
- **Smoothness:**
  - The change of the correction is rate-limited to `MAX_RATE` 2.4 m/s (4 cm per frame).
    The limit is lifted when the raw joint itself moves faster than `FAST_RATE`. An arm
    whose raw elbow moves faster than `WILD_RATE` is left alone.
  - Elbow guard (`ELBOW_JUMP`, `GUARD_T`, `GUARD_DECAY`, `GUARD_POLE_TURN`): when the
    solution would flip an elbow by more than 8 cm in one frame, the guard keeps the best of
    three candidates (last frame's goals; those goals decayed toward the raw arm; the raw
    arm). A body keeps being corrected after its contacts end, until the leftover correction
    has faded.
  - `SECOND_ROUND` is off.
- **Close range** (pelvis distance < `CLOSE_DIST` 0.75 m: clinch, ground, choke): between
  the fighters only head pairs are corrected, so heads do not pass through each other in the
  choke; the own body is corrected as usual. `CLOSE_FULL` (grips, stuck tracking, torso
  shift at close range) is experimental and off.
- **Switches:**
  - `transition_limbs` (default false): the limb pass during grapple actions, skipping
    gripping gloves;
  - `enabled` (off: resolve() only measures, for before / after numbers);
    `--no-body-collision` starts the game with it off;
  - `measure_after` (default true, off in the game): fill the worst-penetration fields after
    correcting (tests, tools).
- **Cost:** about 0.3-0.5 ms per frame for both fighters (perf_bench `--only=layers`).
- **Tests:** `tests/test_body_collision.gd` runs real fighter pairs through the AnimLoops
  sequences and the grapple layouts. It checks absolute penetration limits per group
  (held, strike, grapple, layout), correction pops per frame (≤ 0.10 m, layouts ≤ 0.12 m)
  and head/head ≤ 1 cm in choke, back and clinch. Options: `--bc-seq=a,b`,
  `--bc-trace=<m>`, `--bc-trans`.

Animation tools (not used by the game loop):
- `AnimLoops` (`anim_loops.gd`): scripted fights through the real simulation (commands and
  intents only, plus a few state presets for the hurt sequences), filmed for before / after
  comparison:
  `res://scenes/character_preview.tscn -- --loops --seq=<name> --tag=<before|after>`
  (with `--write-movie`). `-- --loops-compare --seq=<name> [--a=<tag> --b=<tag>]` builds the
  comparison sheet. Output goes to `build/loops/<tag>_<seq>_fNN.png` and `<tag>_<seq>_sheet.png`.
  - Sequences (`SEQS`):
    - `footwork`, `combo`, `kicks`, `hits`, `knockdown`, `ko`, `grapple`;
    - `legs`: leg kicks fresh, hurt, then dead legs ending in a leg knockdown;
    - `bodydown`: a body knockdown with get-up, then a body-shot TKO;
    - `react_head`, `react_body`, `react_misc`: the HitReactions catalogue;
    - `facedown`: a forward KO, face down;
    - `sidecurl`: curled on the side, then the get-up.
  - `--cam=side`: a low camera from the other side (fall reviews).
  - `--clips` / `--noclips`: the whole UAL1 clip layer on / off. `--ual2` / `--noual2`: UAL2
    get-up and stagger on / off.
- UAL1 clips (Quaternius, CC0, `assets/animations/ual1/`): `UalClipSampler` samples clips
  onto the fighter skeleton by hand (same UE5 bone names, model-space rest deltas, no
  retarget); `UalHybridPoc` turns a clip pose into FighterPose goals; `ClipViewer`
  (`scenes/clip_viewer.tscn -- --clip=<name> [--mode=raw|ik|goals]`) shows a clip next to
  the procedural animator. Plan and status: `docs/ual1_hybrid_plan.md`; clip list:
  `docs/ual1_clips.md`.
  - In the game, FighterAnimator uses only the Death01 KO fall (`clip_ko_enabled`, on).
  - `clip_layer_enabled` (hit recoil and idle detail) is off.
  - The UAL2 switches `clip_getup_enabled` and `clip_stagger_enabled` are off.
- Body collision tools (`tools/body/`, headless unless noted):
  - `body_fit.gd`: capsule radii from the mesh.
  - `bc_bench.gd`: cost per `resolve()` and per part.
  - `clip_shots.gd` (GUI exe): before / after screenshots and penetrations of the worst cases,
    written to `build/qa/clip_*.png` and `clip_report.txt`.
  - `bc_dbg.gd`: dumps the worst contacts of one case:
    - a grapple layout: `--layout=<clinch|guard|...>`;
    - a technique: `--action=<id> --actor=<0|1> --u=<0..1> [--len=]`;
    - a takedown landing: `--takedown=<state> --u=`;
    - a standing strike: `--strike=<id> --frac=`;
    - `--same`: both fighters the same archetype.
- Visual QA (`tools/qa/`, GUI exe):
  - `qa_rounds.tscn -- --qa=<flow|decision|draw|finish|menu|bells|walk> [--only=<situation>]` with
    `--fixed-fps 60`: pictures of rounds, bell, break and decision in `build/qa/rounds/`. `bells`
    rings it in every situation (strike, clinch, each ground position, choke, knockdown, fence).
    `walk` follows each fighter from close by: to the corner, in the break, up to the verdict.
  - `qa_fight.tscn -- --demo [--qa-len=60]` runs a whole AI-vs-AI fight and writes to
    `build/qa/fight/`:
    - broadcast shots every 2 s;
    - side-on close-up bursts (2 s at 10 fps, every 10 s);
    - `fight_log.txt`, with the sim state per close-up frame.
  - `qa_shots.tscn -- --nomenu --qa-grapple` and `-- --qa-menu`: framing shots and reports.
  - `qa_fightstart.tscn`: shots right after FIGHT is pressed.
  - `contact_sheet.gd` (headless): tiles PNGs into one sheet.
- Performance (`tools/perf/`):
  - `perf_bench.gd` (headless) runs CPU micro-benchmarks: `-- --only=combat|grapple|audio|anim|layers [--steps=N]`.
    - `layers`: the newer layers per frame in a real AI-vs-AI loop, standing and in every
      grapple state. It measures the sim tick, `HurtProxy.evaluate`, `Fighter.render_update`,
      `HitReactions.evaluate` and `BodyCollision.resolve`, plus objects and static memory
      over the run (leak check).
  - `frame_probe.gd` (windowed, `[-- --quality=N]`): frame times of the real game at
    startup, with the menu open and in the demo.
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
godot --headless --path . --script res://tools/qa/type_check.gd     # declarations without a type (also a unit test)
godot --headless --path . -- --smoke                                # end-to-end run through key events
godot --headless --path . --script res://tests/ai_league.gd -- fights=N   # AI-vs-AI report (also only=<filter>)
godot --headless --path . --script res://tests/ko_report.gd -- fights=N   # what ends AI-vs-AI fights (options in the file)
godot --headless --path . --script res://scripts/audio/render_audio.gd    # sounds -> build/audio/
```

Run modes and switches of the main scene (user args after `--`, read in `Game._ready` unless
noted). Only a start without `--nomenu`, `--demo`, `--smoke` and `--benchmark` creates the
menu.

| Flag | Effect |
| --- | --- |
| `--nomenu` | straight into a fight, no menus |
| `--demo` | AI vs AI, no menus (F2 / Share toggles it in game) |
| `--smoke` | `SmokeTest`: plays the game through key events, exit code 0/1 |
| `--benchmark` | `Benchmark`: AI vs AI, cycles the quality presets, writes FPS stats (`--vsync` keeps vsync on) |
| `--hitboxes` | starts with the hurt-volume view on (`HurtVolumeView`; F4 toggles it) |
| `--no-body-collision` | `BodyCollision.enabled = false` (raw animation, for before / after) |
| `--round-seconds=N` | short rounds for testing, instead of the length set in the menu |
| `--rounds=N` | 1 to 5 rounds for testing, instead of the number set in the menu |

Tool scenes add their own flags: `--qa-len=`, `--qa-grapple`, `--qa-menu` (QA),
`--loops`, `--seq=`, `--cam=side` (AnimLoops) and `--quality=` (frame_probe).

### Head movement, momentum and hit-stop

- **Head movement** (`EvadeSystem`): `CombatCommands.evade` = slip_l / slip_r / duck / lean.
  `HurtProxy.apply_evade` moves the hurt volumes, `FighterAnimator._evade` the drawn body, both
  by `EvadeSystem.weight(t)`; `test_evade` keeps the drawn head within 6 cm of the volume. When
  you change `HEAD_SHIFT`, tune `EVADE_HIP` / `EVADE_SPINE` to match. Strikes aim at the head
  without its evade (`HurtVolumes.evade_head`). A strike that would have landed emits
  `&"evaded"` and opens `counter_window`: the next strike is faster and counts as a counter.
  Being hit while evading also counts as a counter. In a grapple or against a shot the press
  becomes `evade_grapple` (`CombatSystem._route_evade`).
- **Momentum** (`StrikeSystem.momentum_for`): the forward speed at the start of a strike changes
  its damage, stamina cost, knockback and how far the feet carry on.
- **Hit-stop** (`Game._start_hitstop`): pauses the simulation steps, not their results, so tests
  and the AI league are unaffected; button edges are still read. Off in the benchmark. The
  fighter who was hit trembles meanwhile (`Game.tremble`): sideways in the picture, first away
  from the striker, more in a long freeze (a hard hit) and dying away. `tools/qa/qa_hitstop.tscn`
  measures it in pixels on whole fights and takes pictures of a freeze.
- **Marks of the fight** (`FightMarks`, `skin.gdshader`): a clean hit marks the region it landed on
  (eyes, nose, mouth, sides of the head, jaw, ribs, belly, chest, thighs), a blocked one the
  forearms. Fresh redness fades, the damage of a region stays and becomes a bruise, on the head also
  a swelling. No blood and no open cuts. The regions are painted per fighter in his own texture
  layout, four per sheet (`<id>_<head|body>_marks_<a|b>.png`); `<id>_head_swell_<a|b>.png` holds
  how high the face swells there (around the eyes the cheekbone and the fold over the eye, hardly
  the lids). After a change of the regions, the mesh or its UVs run
  `godot --headless --path . --script res://tools/marks/bake_marks.gd -- <id>`
  and then `--import`. `tools/qa/qa_marks.tscn` takes pictures of a whole AI fight at given seconds
  (`--clean`: without marks, `--numbers`: only the values, works headless).
- **Anti-spam** (`StrikeSystem` REPEAT_* / STALE_*): the third identical strike in a row and
  every further one is weaker, slower, dearer and stuns less. Quick clean hits stun shorter each
  time (`CombatSystem.CHAIN_STUN`), except heavy hits and rocked fighters. The AI reads
  repeated strikes (`AIStyles` `read`) and answers inside its counter window.
- **Rhythm** (`StrikeSystem` BURST_* / FLOW_* / STUCK_*): alternating sides chains faster, the
  same side twice is slower and weaker (not the jab). Long bursts tire and weaken until a short
  rest. A missed strike (not the jab) recovers longer.
- **Special strikes**: `superman`, `elbow`, `front_kick`, `spin_kick` in `StrikeData`. A leap
  (`lunge`) gets shorter with fatigue (`StaminaSystem.BURST`) and repetition (`CombatSystem.LUNGE_STALE`).
- **Fight length**: `CombatSystem.HEAD_WEAR` (and `GrappleData.HEAD_WEAR` in the clinch and on the
  ground) lowers the lasting head damage of strikes; measured in `docs/kampfdauer.md`;
  stun and daze still come from the full damage.
- **Reactions under a strike** (`HurtProxy._hit_rot`): the baked wobble and hit deltas turn with
  the whole torso (yaw and lean) of the strike pose, as the animator's joint rotations do.
- **Camera punch-in** (`CameraController.punch`): a short zoom on heavy hits, drawing only.
- **Slipped striker**: `off_balance` until OFF_BALANCE s after the strike (no strike, guard or
  evade); the counter does EVADE_COUNTER_MUL damage.
- **Beginner rules** (`AIStyles` `grapple_delay`, `tell`, `let_up`): `AIController.tell_left` > 0 while
  a shoot is announced; a hit cancels it. `GrappleHints` picks the hint for `Hud.set_hint` (texts in
  `Hud.HINTS`) and keeps a sprawl pressed during the announcement until the shoot starts.
- **Player tactics**: `tests/ai_tactics.gd` plays simple tactics against the AI. Run it after
  every combat or AI change: one-button play must lose, "smart" must beat "mash" on Normal.
  AI-vs-AI leagues do not show such holes.
- Visual check: `tools/qa/qa_evade.tscn` (writes `build/qa/evade.png`).

### Hit volumes (hurt pose bank)

The damage volumes (`HurtVolumes`, tested by `HitDetection.test_strike`) follow the rendered
body through `HurtProxy`, which looks key poses up in `scripts/combat/data/hurt_poses.res`
from simulation state only (rendering never feeds back into the sim). That file is generated
from the real animator and skeleton. **Re-bake it after any change to the animation**
(FighterAnimator, PoseLibrary, GrapplePoses, DownPoses, HitReactions, character models):

- **Wiring:** `CombatSystem._resolve` calls `HurtVolumes.update_combatant(defender, attacker)`
  only while a strike is resolved; `HurtVolumeView` calls it for the debug view.
  `update_combatant` uses `HurtProxy.evaluate(c, opp)` and falls back to the legacy volumes
  when that returns false or `HurtVolumes.legacy` is set (A/B).
- **Determinism:** the proxy reads simulation state only (`FighterCombatState`, no
  CombatAnimState, no render time, no springs or noise). The bank (`HurtPoseBank`, a
  Resource of flattened points per track: `pts`, `offset`, `count`, `rate`, `ext`, `info`)
  is const data, so the same seed still gives the same fight.
- **Tracks** (`HurtProxy.T_*`, per archetype; `select_track` picks them):
  - stance, guard, the strikes (phase-normalised time, `strike_phase_time`);
  - walking deltas;
  - the older hit and body-hurt tracks (`body_hurt_time`);
  - downs and the face-down KO (`T_FACE_KO`);
  - `T_MAT`: fall and lying per variant (back left / right, side, knee, all fours) over the time since
    the fall began, for FollowUpSystem (`on_the_mat`);
  - grapple holds per state and role, takedowns, stand-up and the standing actions;
  - `T_FLAT`: the sprawled shooter, the GrapplePoses RX_FLATTEN partner reaction;
  - `T_HITS`: strike-specific HitReactions per strike, zone (or blocked) and variant. The
    variant is the same as in the animator, from `last_hit_seq`, strength and side
    (`HIT_VARS` = 3).
  - `T_BH_VAR`: the body hurt with its hit (liver, hurt side right or left);
  - `T_STUN`: the body-shot stun as a delta over time since its onset, for the baked lengths
    `STUN_LENS` 0.4 / 0.5 / 0.6 s, with the two nearest blended.
- **Size of a reaction** (`HurtProxy.hit_weight`): a light hit still moves the drawn body by more
  than half (`HitReactions._amp`), so the tracks are scaled by the same line, not by the bare
  strength. `HIT_AMP` repeats the numbers of `HitReactions`: change both.
- **A strike that is cut off** (by a hit, by the next strike) stays in `FighterCombatState.cut_*` and
  fades out over the animator's time; a strike that has landed keeps the spot where the opponent
  stood; two who strike at once are fitted to each other (`SEE_DEPTH`).
- **Contact stop:** `strike_contact` stops the attacker's glove or foot on the defender's
  surface, as the renderer does.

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
  `hurt_close_range.gd` (`HurtCloseRange`: a table of each punch by the striker against every
  archetype, open and guarding, at 0.6-1.0 m, with legacy and body volumes; h = hit + zone,
  b = blocked, - = miss), `hitbox_shots.gd` (screenshots,
  GUI exe). In game: F4 or `--hitboxes` shows the volumes.
