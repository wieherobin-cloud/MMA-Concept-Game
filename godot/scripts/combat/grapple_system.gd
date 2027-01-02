class_name GrappleSystem
extends RefCounted
## Phase 5 grappling: clinch, takedowns, ground positions, ground strikes, the rear-naked
## choke, referee stand-ups. Contract and numbers: docs/phase5_grappling.md and GrappleData.
## Owned by CombatSystem as `combat.grapple`; CombatSystem calls
##   pre_step(dt, a, b)   before the strike machines: timers, consumes commands.grapple and
##                        (in grapple states) the strike keys, starts timed actions
##   post_step(dt, a, b)  after movement + separation + cage: resolves actions, ground strikes,
##                        the choke, pair timers, writes the layout and the per-fighter view
## and asks it for movement modifiers (apply_modifiers), the guard (guard_override) and
## whether standing strikes are locked (locks_strikes).
##
## Each fighter has one timed action slot (contract section 5); a finished action stays visible
## for that one step. Strikes land when their time crosses `windup`.
##
## The position duel: a transition (advance, escape, sweep, getup) goes in a direction. The
## opponent stops it by holding the same direction in time (_deny), a timed block opens a
## counter window for him; a wrong direction helps the transition. Unblocked, it is decided at
## DENY_UNTIL of its length from a number drawn at its start; the rest of it cannot be stopped.
## The outcome is shown at the end (`action_ok_of`). A press during the own transition follows
## up when it goes through.
##
## The clinch: the held direction of both (CombatCommands.push) moves and turns the pair
## (_move_clinch). Whoever is pushed with his back against the fence is pinned there (`cage`)
## until he turns the other one round (&"turn", a transition), pushes his way out or gets away.
##
## Deterministic: every roll comes from the seeded RandomNumberGenerator (reset(seed)).
## Test hook: force_roll >= 0 replaces the random number (0 = always succeeds, 0.99 = always
## fails, since chances are clamped to [0.05, 0.95]). No allocations per step.

## Pair state: &"", &"clinch", &"takedown", &"guard", &"half_guard", &"side_control",
## &"mount", &"back", &"standup".
var state: StringName = &""
## Top fighter on the ground / shooter in a takedown / `control` in the clinch; -1 when free.
var top: int = -1
var prev_state: StringName = &""
var prev_top: int = -1
## Seconds since the current state began (and its value one step earlier).
var state_time: float = 0.0
var prev_state_time: float = 0.0
## Layout anchor: the bottom (clinch: held) fighter's hips and facing.
var anchor_x: float = 0.0
var anchor_z: float = 0.0
var anchor_yaw: float = 0.0
## Progress 0..1 of the submission of this position (GrappleData.SUBS) and whether it is locked.
var choke: float = 0.0
var prev_choke: float = 0.0
var choke_active: bool = false
## Seconds since it locked.
var choke_time: float = 0.0
## The submission that was locked last (GrappleData.SUBS id) and who applied it (-1 none).
var sub: StringName = &""
var sub_by: int = -1
## The one each fighter reaches for (&"choke_sink").
var _reach: Array[StringName] = [&"", &""]
## The takedown state is a standing guillotine: the bottom fighter pulls the shooter into his guard.
var _pull := false
## Seconds until the next submission attempt.
var choke_cooldown: float = 0.0
## Seconds on the ground without a landed strike or position change.
var stall_time: float = 0.0
## Clinch: the fighter pinned against the fence, -1 none, and the fence panel (0..7) he is on.
var cage: int = -1
var _panel: int = -1
## Velocity of the pair, what is left of a turn (rad, signed), how long it has been going (s) and the
## push of each fighter in this step.
var _vel := Vector2.ZERO
var _swing: float = 0.0
var _swing_t: float = 0.0
## How far the pair is rocked to the side by a turn that is being set up (rad, signed).
var _rock: float = 0.0
var _push: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
## Index of the fighter who tapped, -1 none.
var tapped: int = -1
var cage_inradius: float = GrappleData.CAGE_INRADIUS
## False from the bell until the next round: the pair comes apart (stop_play, _step_pair).
var in_play: bool = true
## Test hook, see the header.
var force_roll: float = -1.0
## Clamped chance of the most recent roll (tests, debugging).
var last_chance: float = 0.0
## Striking a downed fighter (set by CombatSystem).
var follow: FollowUpSystem = null

## Fight result. CombatSystem mirrors its own result into these before each call and copies
## a finish decided here (submission, ground-and-pound) back.
var fight_over: bool = false
var winner: int = -1
var method: StringName = &""

var _rng := RandomNumberGenerator.new()
var _events: Array[CombatEvent] = []
var _pool: Array[CombatEvent] = []
var _c: Array = [null, null]
var _dt: float = 1.0 / 60.0
var _flip: bool = false
## Takedown state: length, the state it lands in, and whether it slams (shoot / trip).
var _takedown_len: float = GrappleData.TAKEDOWN_TIME
var _landing: StringName = &""
## The one who dives throws a punch on the way down (FollowUpData.MOVES.fu_dive); it lands at DIVE_HIT.
var _dive_punch := false
var _slam: bool = false
## The takedown began at the fence: the pair slides off it evenly to have room to fall.
var _slide: bool = false
## The takedown state comes from a leg attack at the fence: the side the legs are pulled to, seen from
## the one who does it (1 left, -1 right), 0 otherwise.
var _legs := 0
var _post_fight: float = 0.0
## Loser frozen in its last grapple pose after a finish on the ground (-1 none).
var _frozen: int = -1

# Per fighter.
var _act: Array[StringName] = [&"", &""]
var _act_time := PackedFloat64Array([0.0, 0.0])
var _act_prev := PackedFloat64Array([0.0, 0.0])
var _act_len := PackedFloat64Array([0.0, 0.0])
var _act_ok: Array[bool] = [false, false]
var _act_done: Array[bool] = [false, false]
## Transitions: direction, the number drawn at the start (compared with the chance when it is
## decided), decided and through, and what happened meanwhile (see _transition_chance).
var _act_dir: Array[StringName] = [&"", &""]
var _act_roll := PackedFloat64Array([0.0, 0.0])
var _act_through: Array[bool] = [false, false]
var _act_wrong: Array[bool] = [false, false]
var _act_busy: Array[bool] = [false, false]
var _act_counter: Array[bool] = [false, false]
## Direction each fighter blocks right now and for how long, seconds off balance, seconds left
## of the counter window.
var _deny: Array[StringName] = [&"", &""]
var _deny_time := PackedFloat64Array([0.0, 0.0])
var _recover := PackedFloat64Array([0.0, 0.0])
var _counter := PackedFloat64Array([0.0, 0.0])
## Press kept for later (follow-up of the own transition, or PRESS_BUFFER).
var _buf: Array[StringName] = [&"", &""]
var _buf_dir: Array[StringName] = [&"", &""]
var _buf_left := PackedFloat64Array([0.0, 0.0])
## shoot / trip: the opponent sprawled; choke_sink: the bottom blocked; strikes: landed.
var _act_flag: Array[bool] = [false, false]
var _break_cd := PackedFloat64Array([0.0, 0.0])
var _sweep_cd := PackedFloat64Array([0.0, 0.0])
## Since when he has let go of the one he knocked down out of the clinch while he still holds the direction
## he pushed him in (s; -1: free), and that direction. Until then he does not walk into the falling man.
var _gone: Array[float] = [-1.0, -1.0]
var _gone_way: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
## Start-of-step snapshot: the fighter was shooting (free) / tripping (clinch). Sprawls are
## decided from it, so the order in which the two commands are read does not matter.
var _was_shooting: Array[bool] = [false, false]
var _was_tripping: Array[bool] = [false, false]
## Where the body of a downed fighter is.
var _proxy := HurtProxy.new()
# Layout poses and stand-up targets.
var _px := PackedFloat64Array([0.0, 0.0])
var _pz := PackedFloat64Array([0.0, 0.0])
var _pyaw := PackedFloat64Array([0.0, 0.0])
## Velocity of each fighter in the clinch, for his feet.
var _walk: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _sx := PackedFloat64Array([0.0, 0.0])
var _sz := PackedFloat64Array([0.0, 0.0])
var _syaw := PackedFloat64Array([0.0, 0.0])
var _tgx: float = 0.0
var _tgz: float = 0.0
var _tgyaw: float = 0.0
var _nx := PackedFloat64Array()
var _nz := PackedFloat64Array()


func _init() -> void:
	_nx.resize(8)
	_nz.resize(8)
	for k in 8:
		_nx[k] = sin(float(k) * PI / 4.0)
		_nz[k] = cos(float(k) * PI / 4.0)


## Share CombatSystem's event list and pool (events are appended as pool[events.size()]).
func bind_events(events: Array[CombatEvent], pool: Array[CombatEvent]) -> void:
	_events = events
	_pool = pool


func reset(seed: int) -> void:
	_rng.seed = seed
	state = &""
	top = -1
	prev_state = &""
	prev_top = -1
	state_time = 0.0
	prev_state_time = 0.0
	anchor_x = 0.0
	anchor_z = 0.0
	anchor_yaw = 0.0
	choke = 0.0
	prev_choke = 0.0
	choke_active = false
	sub = &""
	sub_by = -1
	_reach[0] = &""
	_reach[1] = &""
	_pull = false
	choke_cooldown = 0.0
	stall_time = 0.0
	_leave_clinch()
	_slide = false
	tapped = -1
	in_play = true
	last_chance = 0.0
	force_roll = -1.0
	fight_over = false
	winner = -1
	method = &""
	_flip = false
	_takedown_len = GrappleData.TAKEDOWN_TIME
	_landing = &""
	_dive_punch = false
	_slam = false
	_post_fight = 0.0
	_frozen = -1
	for i in 2:
		_clear_action(i)
		_break_cd[i] = 0.0
		_sweep_cd[i] = 0.0
		_gone[i] = -1.0
		_reset_duel(i)


# ------------------------------------------------------------------------------
# Queries

func active() -> bool:
	return state != &""


## Any grapple state except the standing clinch.
func on_ground() -> bool:
	return state != &"" and state != &"clinch"


## Clinch at the fence, seen by fighter i: &"pressing", &"pinned" or &"".
func cage_of(i: int) -> StringName:
	if cage < 0:
		return &""
	return &"pinned" if i == cage else &"pressing"


func role_of(i: int) -> StringName:
	return _role_in(state, top, i)


func action_of(i: int) -> StringName:
	return _act[i]


func action_time_of(i: int) -> float:
	return _act_time[i]


## Total length of the current action; 0 for the open-ended &"choking".
func action_len_of(i: int) -> float:
	return _act_len[i]


## Outcome of the action, known at its end (false until then).
func action_ok_of(i: int) -> bool:
	return _act_ok[i]


## Direction of fighter i's running transition, &"" for none.
func dir_of(i: int) -> StringName:
	return _act_dir[i] if not _act_done[i] else &""


## Direction fighter i blocks right now, &"" for none.
func deny_of(i: int) -> StringName:
	return _deny[i]


## Seconds left of fighter i's counter window / off balance.
func counter_of(i: int) -> float:
	return _counter[i]


func recover_of(i: int) -> float:
	return _recover[i]


## Fighter i runs a shoot right now (a clean standing hit stuffs it).
func is_shooting(i: int) -> bool:
	return _act[i] == &"shoot" and not _act_done[i]


## Standing strikes are off for fighter i (grapple state, or a free-state grapple action).
func locks_strikes(i: int) -> bool:
	return state != &"" or i == _frozen or (_act[i] != &"" and not _act_done[i])


## Finished on the ground: he stays there as the winner gets up.
func finished(i: int) -> bool:
	return i == _frozen


## Guard override for CombatSystem: -1 = normal guard machine, 0 = no guard, 1 = guard held
## (the ground bottom covering up / hand fighting).
func guard_override(i: int, block_held: bool) -> int:
	if i == _frozen:
		return 0
	var id := _act[i] if not _act_done[i] else &""
	if state == &"":
		if id == &"shoot" or id == &"sprawl" or id == &"stuffed":
			return 0
		return -1
	if state == &"clinch":
		return 0 if id != &"" or _deny[i] != &"" else -1
	if not GrappleData.is_ground_state(state) or i == top or id == &"choke_sink" or id == &"choking":
		return 0
	if GrappleData.is_transition(id) or id == &"g_up_punch":
		return 0
	if not choke_active and (_recover[i] > 0.0 or _deny[i] != &""):
		return 0  # off balance, or the hands are busy holding him
	return 1 if block_held else 0


## Upper limit for fighter i's guard weight this step (CombatSystem clamps after the ramp).
func guard_cap(i: int) -> float:
	if state == &"" and _act[i] == &"clinch_reach" and not _act_done[i]:
		return GrappleData.CLINCH_REACH_GUARD
	return 1.0


## Movement: frozen in every grapple state (the layout places the fighters) and during the
## shoot, the sprawl and a stuffed shot.
func apply_modifiers(i: int, m: MoveModifiers) -> void:
	var id := _act[i] if not _act_done[i] else &""
	if state != &"" or i == _frozen or id == &"shoot" or id == &"sprawl" or id == &"stuffed":
		m.speed_mul = 0.0
		m.accel_mul = 1.0
		m.can_rotate = false
	elif _gone[i] >= 0.0:
		m.speed_mul = 0.0


## A clean standing hit landed on fighter i (CombatSystem). It stuffs a running shoot.
func on_clean_standing_hit(i: int) -> void:
	if state == &"" and is_shooting(i):
		_clear_action(i)
		_stuff(i, GrappleData.STUFFED_TIME, GrappleData.STUFFED_STAMINA)


## The bell (CombatSystem.stop_play): both let go of what they are doing. _step_pair then breaks
## the clinch and, on the ground, stands them up after BELL_STANDUP_DELAY s. A takedown in the
## air comes down first, without the slam or the punch of a dive.
func stop_play() -> void:
	in_play = false
	stall_time = 0.0
	if choke_active:
		choke_active = false
		choke = 0.0
	for i in 2:
		_reset_duel(i)
		if state != &"takedown" and _act[i] != &"" and not _act_done[i]:
			_clear_action(i)


## Test / debug helper: put the pair straight into `new_state` with `new_top` on top
## (clinch: control), anchored at the current positions like a real entry.
func debug_enter(new_state: StringName, new_top: int, a: Variant, b: Variant) -> void:
	_c[0] = a
	_c[1] = b
	_enter_grapple(new_state, new_top, 1 - new_top)


# ------------------------------------------------------------------------------
# Chances (clamped by _roll)

static func att(attrs: Dictionary, key: StringName) -> float:
	return float(attrs[key]) / 100.0


## Fighter a wins a simultaneous press (both tie up / shoot / trip in the same step).
static func scramble_chance(a_attrs: Dictionary, b_attrs: Dictionary) -> float:
	return GrappleData.SCRAMBLE_BASE \
			+ (att(a_attrs, &"wrestling") - att(b_attrs, &"wrestling")) * GrappleData.SCRAMBLE_MUL


static func clinch_chance(me: Dictionary, opp: Dictionary) -> float:
	return GrappleData.CLINCH_BASE + (att(me, &"wrestling") - att(opp, &"wrestling")) * GrappleData.CLINCH_MUL


static func break_chance(me: Dictionary, opp: Dictionary, held: bool) -> float:
	var c := GrappleData.BREAK_BASE + (att(me, &"wrestling") - att(opp, &"wrestling")) * GrappleData.BREAK_MUL
	return c - GrappleData.BREAK_HELD_PENALTY if held else c


## Skill 0..1 in the fight for position in the clinch.
static func clinch_skill(attrs: Dictionary) -> float:
	return 0.5 * (att(attrs, &"wrestling") + att(attrs, &"takedown_defense"))


static func turn_chance(me: Dictionary, opp: Dictionary, pressed: bool) -> float:
	var c := GrappleData.TURN_BASE + (clinch_skill(me) - clinch_skill(opp)) * GrappleData.TURN_MUL
	return c - GrappleData.TURN_PRESSED if pressed else c


## How hard a fighter can push in the clinch.
static func push_strength(attrs: Dictionary, stamina: float, control: bool) -> float:
	return (GrappleData.PUSH_BASE + GrappleData.PUSH_MUL * att(attrs, &"wrestling")) \
			* (GrappleData.PUSH_CONTROL if control else 1.0) * StaminaSystem.curve(StaminaSystem.MOVE, stamina)


## Shoot / trip chance before the sprawl multiplier and the trip's control bonus.
static func takedown_chance(me: Dictionary, opp: Dictionary, opp_hurt: bool, opp_stamina_frac: float,
		own_stamina_frac: float) -> float:
	var c := GrappleData.TAKEDOWN_BASE \
			+ (att(me, &"wrestling") - att(opp, &"takedown_defense")) * GrappleData.TAKEDOWN_MUL
	if opp_hurt:
		c += GrappleData.TAKEDOWN_HURT_BONUS
	c += GrappleData.TAKEDOWN_OPP_FATIGUE * (1.0 - opp_stamina_frac)
	c -= GrappleData.TAKEDOWN_OWN_FATIGUE * (1.0 - own_stamina_frac)
	return c


## Skill 0..1 in the position duel: control on top, guard work and scrambling on the bottom.
static func top_skill(attrs: Dictionary) -> float:
	return att(attrs, &"ground_control")


static func bottom_skill(attrs: Dictionary) -> float:
	return 0.5 * (att(attrs, &"ground_control") + att(attrs, &"submission_attack"))


## Length of a transition at full pace: skilled fighters are quicker, tired ones slower.
static func transition_time(id: StringName, attrs: Dictionary, stamina: float) -> float:
	var skill := bottom_skill(attrs)
	if id == &"advance":
		skill = top_skill(attrs)
	elif id == &"getup":
		skill = att(attrs, &"takedown_defense")
	elif id == &"turn":
		skill = clinch_skill(attrs)
	return float(GrappleData.TRANSITIONS[id]) \
			* (GrappleData.SKILL_TIME_BASE - GrappleData.SKILL_TIME_MUL * skill) \
			* (1.0 + GrappleData.FATIGUE_TIME * StaminaSystem.fatigue_level(stamina))


static func advance_chance(me: Dictionary, opp: Dictionary, bottom_covers: bool, in_guard: bool,
		to_back: bool = false) -> float:
	var c := GrappleData.ADVANCE_BASE \
			+ (top_skill(me) - bottom_skill(opp)) * GrappleData.ADVANCE_MUL
	if to_back:
		c += (att(me, &"submission_attack") - GrappleData.SINK_SKILL_REF) * GrappleData.BACK_TAKE_SUB_MUL
	if bottom_covers:
		c += GrappleData.ADVANCE_COVER_BONUS
	if in_guard:
		c -= GrappleData.ADVANCE_GUARD_PENALTY
	return c


static func escape_chance(me: Dictionary, opp: Dictionary, st: StringName) -> float:
	var hold: float = GrappleData.POSITION_HOLD.get(st, 0.0)
	if st == &"back":
		hold += GrappleData.BACK_HOLD_SUB_MUL * att(opp, &"submission_attack")
	return maxf(GrappleData.ESCAPE_BASE \
			+ (bottom_skill(me) - top_skill(opp)) * GrappleData.ESCAPE_MUL - hold,
			GrappleData.ESCAPE_MIN)


static func sweep_chance(me: Dictionary, opp: Dictionary, in_guard: bool) -> float:
	var c := GrappleData.SWEEP_BASE \
			+ (bottom_skill(me) - top_skill(opp)) * GrappleData.SWEEP_MUL
	return c + GrappleData.SWEEP_GUARD_BONUS if in_guard else c


static func getup_chance(me: Dictionary, opp: Dictionary) -> float:
	return GrappleData.GETUP_BASE \
			+ (att(me, &"takedown_defense") - att(opp, &"ground_control")) * GrappleData.GETUP_MUL \
			- (att(opp, &"submission_attack") - GrappleData.SINK_SKILL_REF) * GrappleData.GETUP_SUB_MUL


static func sink_chance(me: Dictionary, opp: Dictionary, bottom_blocked: bool) -> float:
	var c := GrappleData.SINK_BASE \
			+ (att(me, &"submission_attack") - att(opp, &"submission_defense")) * GrappleData.SINK_MUL \
			+ (att(me, &"submission_attack") - GrappleData.SINK_SKILL_REF) * GrappleData.SINK_SKILL_MUL
	return c - GrappleData.SINK_BLOCK_PENALTY if bottom_blocked else c


## The submission that is on (its position's first one when it was put on by hand: tests).
func _sub() -> Dictionary:
	var d := GrappleData.sub_by_id(sub)
	return d if not d.is_empty() and (not d.has("state") or d.state == state) else GrappleData.SUBS[state]


## Index of the fighter who has the submission on or reaches for one, else of the one the first
## submission of the position belongs to; -1 for none.
func choker() -> int:
	if choke_active and sub_by >= 0 and _act[sub_by] == &"choking":
		return sub_by
	for i in 2:
		if _act[i] == &"choke_sink" and not _act_done[i]:
			return i
	var r := GrappleData.sub_role(state)
	if r == &"" or top < 0:
		return -1
	return top if r == &"top" else 1 - top


## Ground-and-pound multiplier against fighter `bottom` in guard / half guard (<= 1).
static func guard_strike_factor(bottom: Dictionary) -> float:
	return minf(1.0, GrappleData.GUARD_DEF_BASE - GrappleData.GUARD_DEF_MUL * att(bottom, &"submission_defense"))


## Seconds to sink the choke in: submission specialists are quicker.
static func sink_time(me: Dictionary) -> float:
	return GrappleData.CHOKE_SINK_TIME \
			* (GrappleData.SINK_TIME_BASE - GrappleData.SINK_TIME_MUL * att(me, &"submission_attack"))


## How quick the duel is `t` seconds after the lock (GrappleData.SUB_PACE_*).
static func sub_pace(t: float) -> float:
	return clampf(1.0 + (t - GrappleData.SUB_PACE_HOLD) * GrappleData.SUB_PACE_RISE, 1.0, GrappleData.SUB_PACE_MAX)


## Choke progress per second.
static func choke_rate(me: Dictionary, opp_stamina_frac: float, bottom_blocks: bool) -> float:
	var r := GrappleData.CHOKE_RATE \
			* (GrappleData.CHOKE_ATTACK_BASE + att(me, &"submission_attack") * GrappleData.CHOKE_ATTACK_MUL) \
			* (GrappleData.CHOKE_STAMINA_BASE - GrappleData.CHOKE_STAMINA_MUL * opp_stamina_frac)
	return r * GrappleData.CHOKE_BLOCK_MUL if bottom_blocks else r


# ------------------------------------------------------------------------------
# pre_step

func pre_step(dt: float, a: Variant, b: Variant) -> void:
	_c[0] = a
	_c[1] = b
	_dt = dt
	_flip = not _flip
	prev_state_time = state_time
	if state != &"":
		state_time += dt
	prev_choke = choke
	if choke_cooldown > 0.0:
		choke_cooldown = maxf(0.0, choke_cooldown - dt)
	for i in 2:
		if _act_done[i]:
			_clear_action(i)
		elif _act[i] != &"":
			_act_prev[i] = _act_time[i]
			_act_time[i] += dt
		if _break_cd[i] > 0.0:
			_break_cd[i] = maxf(0.0, _break_cd[i] - dt)
		if _sweep_cd[i] > 0.0:
			_sweep_cd[i] = maxf(0.0, _sweep_cd[i] - dt)
		if _gone[i] >= 0.0:
			_step_gone(i, dt)
		_recover[i] = maxf(0.0, _recover[i] - dt)
		_counter[i] = maxf(0.0, _counter[i] - dt)
		_buf_left[i] = maxf(0.0, _buf_left[i] - dt)
	# The other one blocking at any time during the sink makes it harder.
	for ck in 2:
		if _act[ck] == &"choke_sink" and _c[1 - ck].commands.block:
			_act_flag[ck] = true
	# Read both commands first; decide from the state at the start of the step.
	var ca: CombatCommands = a.commands
	var cb: CombatCommands = b.commands
	var g0 := ca.grapple
	var g1 := cb.grapple
	ca.grapple = &""
	cb.grapple = &""
	var d0 := ca.grapple_dir
	var d1 := cb.grapple_dir
	ca.grapple_dir = &""
	cb.grapple_dir = &""
	for i in 2:
		_was_shooting[i] = is_shooting(i)
		_was_tripping[i] = _act[i] == &"trip" and not _act_done[i]
	# The same press by both in the same step (both tie up, both shoot, both trip): a seeded
	# scramble decides who gets it, weighted by wrestling; the other press is dropped.
	if g0 != &"" and g0 == g1 and not fight_over and _act[0] == &"" and _act[1] == &"" \
			and ((state == &"" and (g0 == &"clinch" or g0 == &"takedown")) \
			or (state == &"clinch" and g0 == &"takedown")):
		if _roll(scramble_chance(a.attributes, b.attributes)):
			g1 = &""
		else:
			g0 = &""
	_commands(0, g0, d0)
	_commands(1, g1, d1)
	for i in 2:
		_update_deny(i, dt)


## Blocked direction of this step. Only a fighter with free hands and some stamina can block.
func _update_deny(i: int, dt: float) -> void:
	var d: StringName = &""
	var s: FighterCombatState = _c[i].combat
	var cmd: CombatCommands = _c[i].commands
	var side := cmd.deny == GrappleData.LEFT or cmd.deny == GrappleData.RIGHT
	if cmd.deny != &"" and (GrappleData.is_ground_state(state) or (state == &"clinch" and side)) and not fight_over and not choke_active \
			and (_act[i] == &"" or _act_done[i]) and _recover[i] <= 0.0 \
			and s.stamina >= GrappleData.DENY_MIN_STAMINA and not DamageSystem.incapacitated(s):
		d = cmd.deny
	_deny_time[i] = _deny_time[i] + dt if d != &"" and d == _deny[i] else dt
	_deny[i] = d
	if d != &"":
		_spend(s, GrappleData.DENY_DRAIN * dt)


func _commands(i: int, g: StringName, dir: StringName) -> void:
	var me: Variant = _c[i]
	var cmd: CombatCommands = me.commands
	var s: FighterCombatState = me.combat
	if state == &"":
		if i == _frozen:
			cmd.strike = &""
			return
		if g == &"" and _buf[i] == &"advance" and _buf_left[i] > 0.0 and _act[1 - i] == &"stuffed":
			g = &"advance"  # pressed during the sprawl
		if g == &"advance" and _grab_neck(i):
			cmd.strike = &""
			s.queued = &""
			return
		if _act[i] != &"":
			# Busy with a standing grapple action: no strikes, no new actions.
			cmd.strike = &""
			return
		if g == &"" and cmd.strike == &"" or fight_over:
			return
		if g == &"" and cmd.strike != &"":
			if FollowUpData.STANDING.get(cmd.strike, &"") == &"fu_dive" and _dive(i, true):
				cmd.strike = &""
				s.queued = &""
			return
		if _free_command(i, g):
			cmd.strike = &""
			s.queued = &""
		return
	# Grapple state: strike keys are mapped (or dropped), the strike machine stays idle.
	var strike := cmd.strike
	cmd.strike = &""
	s.queued = &""
	if fight_over or s.ko:
		return
	# Doubled over: no actions, except fighting the hands of a locked choke.
	if s.body_hurt > 0.0 and not (choke_active and i != choker()):
		_buf[i] = &""
		return
	var follow_up := false
	if g == &"" and _buf[i] != &"" and _act[i] == &"" and _recover[i] <= 0.0:
		# The kept press starts now: the follow-up of a transition, or one pressed too early.
		if _buf_left[i] > 0.0:
			g = _buf[i]
			dir = _buf_dir[i]
			follow_up = is_inf(_buf_left[i])
		_buf[i] = &""
	if g == &"" and strike == &"":
		return
	if state == &"clinch":
		_clinch_command(i, g, strike, dir, follow_up)
	elif GrappleData.is_ground_state(state):
		_ground_command(i, g, strike, cmd.body_level, dir, follow_up)


## Standing (free) commands. Returns true if an action started.
func _free_command(i: int, g: StringName) -> bool:
	var me: Variant = _c[i]
	var opp: Variant = _c[1 - i]
	var s: FighterCombatState = me.combat
	var os: FighterCombatState = opp.combat
	var dist := _dist()
	if g == &"clinch":
		if not _can_start_standing(s, os) or dist > GrappleData.CLINCH_RANGE:
			return false
		_start(i, &"clinch_reach", GrappleData.CLINCH_REACH_TIME, _dt)
		_spend(s, GrappleData.CLINCH_COST)
		return true
	if g == &"takedown":
		if _was_shooting[1 - i] and is_shooting(1 - i):
			if DamageSystem.incapacitated(s):
				return false
			StrikeSystem.interrupt_strike(s)
			_start(i, &"sprawl", GrappleData.SPRAWL_TIME, _dt)
			_act_flag[1 - i] = true
			_emit(&"sprawl", 1 - i, &"")
			return true
		if not _can_start_standing(s, os) or dist > GrappleData.SHOOT_RANGE:
			return false
		_start(i, &"shoot", GrappleData.SHOOT_TIME, _dt)
		_spend(s, GrappleData.SHOOT_COST)
		s.guard = 0.0  # no guard during the shoot, from its first frame
		return true
	if g == &"advance":
		return _dive(i, false)
	return false


## The dive on a downed opponent, also while he is still falling: into side control, with a punch
## (superman key) from his feet into his guard, from behind one on his knees onto his back.
func _dive(i: int, punch: bool) -> bool:
	var s: FighterCombatState = _c[i].combat
	var os: FighterCombatState = _c[1 - i].combat
	var falling := os.down_state == &"falling" and os.down_timer >= GrappleData.DIVE_FALL_AFTER
	if (os.down_state != &"down" and not falling) or os.ko or DamageSystem.incapacitated(s) \
			or s.hitstun > 0.0 or _dist() > GrappleData.DIVE_RANGE:
		return false
	if s.strike != &"" and not s.has_hit and s.phase != &"recovery":
		return false
	if follow != null and follow.winding_up(i):
		return false
	var lie := FollowUpSystem.lie_of(os)
	var m: FighterMovement = _c[i].movement
	var om: FighterMovement = _c[1 - i].movement
	var spot := _lying_at(1 - i, m)
	var land: StringName = &"side_control"
	var front := (m.x - om.x) * sin(om.yaw) + (m.z - om.z) * cos(om.yaw)
	if lie == &"knees" and front < -0.25 * _dist():
		land = &"back"
		spot = Vector3(om.x, om.z, om.yaw)
	elif punch:
		var way := Vector2(m.x - spot.x, m.z - spot.y)
		if way.dot(Vector2(sin(spot.z), cos(spot.z))) > 0.7 * way.length():
			land = &"guard"
	if follow != null:
		follow.clear(i)
		follow.wind(i, s)
	# The downed fighter is now in the grapple and no longer counts as down.
	os.down_state = &""
	os.down_timer = 0.0
	os.prev_down_timer = 0.0
	os.down_duration = 0.0
	_enter_grapple(&"takedown", i, 1 - i)
	_anchor_on_the_mat(1 - i, spot)
	_landing = land
	_slam = false
	_dive_punch = punch
	_start(i, &"dive", GrappleData.DIVE_TIME, _dt)
	_target(i)
	_takedown_len = maxf(GrappleData.DIVE_TIME, Vector2(_tgx - _px[i], _tgz - _pz[i]).length() / GrappleData.DIVE_SPEED) \
			* (GrappleData.DIVE_PUNCH_LEN if punch else 1.0)
	_act_len[i] = _takedown_len
	if punch:
		_spend(s, FollowUpData.MOVES[&"fu_dive"].cost)
	_emit(&"takedown", i, land).on_downed = true
	return true


## The answer to a shot: arm round the neck of the shooter as he comes in (harder) or once he is
## stuffed, also out of the own sprawl. Returns true if the press was used.
func _grab_neck(i: int) -> bool:
	var j := 1 - i
	var s: FighterCombatState = _c[i].combat
	var os: FighterCombatState = _c[j].combat
	var coming := _was_shooting[j] and is_shooting(j)
	var stuffed := _act[j] == &"stuffed" and not _act_done[j]
	var sprawling := _act[i] == &"sprawl"
	if not (coming or stuffed) or not in_play or fight_over or choke_cooldown > 0.0 or (_act[i] != &"" and not sprawling) \
			or s.hitstun > 0.0 or DamageSystem.incapacitated(s) or os.down_state != &"" or s.stamina < GrappleData.NECK_COST:
		return false
	if coming and sprawling:
		_buf[i] = &"advance"
		_buf_left[i] = GrappleData.NECK_WAIT
		return true
	if _dist() > GrappleData.NECK_RANGE:
		return false
	_buf[i] = &""
	StrikeSystem.interrupt_strike(s)
	_spend(s, GrappleData.NECK_COST)
	var c := sink_chance(_c[i].attributes, _c[j].attributes, false) + float(GrappleData.SUBS[&"guard"].sink) \
			+ (GrappleData.NECK_BONUS if stuffed else -GrappleData.NECK_EARLY)
	if not _roll(c):
		choke_cooldown = GrappleData.SINK_FAIL_COOLDOWN
		_start(i, &"whiff", GrappleData.NECK_MISS_TIME, _dt)
		return true
	_enter_grapple(&"takedown", j, i)
	_takedown_len = GrappleData.PULL_TIME
	_landing = &"guard"
	_slam = false
	_dive_punch = false
	_pull = true
	_start(i, &"pull", GrappleData.PULL_TIME, 0.0)
	_emit(&"neck", i, &"guillotine")
	return true


func _can_start_standing(s: FighterCombatState, os: FighterCombatState) -> bool:
	return s.strike == &"" and s.hitstun <= 0.0 and s.blockstun <= 0.0 \
			and not DamageSystem.incapacitated(s) and os.down_state == &""


func _clinch_command(i: int, g: StringName, strike: StringName, dir: StringName, follow_up: bool) -> void:
	if _act[i] != &"" or _recover[i] > 0.0 or _swing != 0.0:
		_keep_press(i, g, dir)
		return
	var s: FighterCombatState = _c[i].combat
	if g != &"" and _on_the_legs(1 - i):
		# Held by both legs he can only block or hit him.
		_keep_press(i, g, dir)
		return
	if g == &"clinch":
		if _break_cd[i] > 0.0:
			return
		_start(i, &"break", GrappleData.BREAK_TIME, _dt)
		_spend(s, GrappleData.BREAK_COST)
	elif g == &"takedown":
		if _was_tripping[1 - i] and _act[1 - i] == &"trip" and not _act_done[1 - i]:
			_start(i, &"sprawl", GrappleData.SPRAWL_TIME, _dt)
			_act_flag[1 - i] = true
			_emit(&"sprawl", 1 - i, &"")
			return
		if _leans_in(i) and (_act[1 - i] == &"" or GrappleData.STRIKES.has(_act[1 - i])):
			_start_transition(i, &"legs", dir, follow_up)
			_spend(s, GrappleData.LEGS_COST)
			return
		_start(i, &"trip", GrappleData.TRIP_TIME, _dt)
		_spend(s, GrappleData.TRIP_COST)
	elif g == &"advance":
		# (With the better grip and away from the fence there is nothing to gain.)
		if i == cage or i != top:
			_start_transition(i, &"turn", dir, follow_up)
	elif g == &"" and strike != &"":
		var id := GrappleData.map_strike(state, role_of(i), strike)
		# (His legs are held: no knee.)
		_start_strike(i, &"short_punch" if id == &"knee" and _on_the_legs(1 - i) else id)


## Fighter i has the other one by the legs at the fence.
func _on_the_legs(i: int) -> bool:
	return state == &"clinch" and _act[i] == &"legs" and not _act_done[i]


func _ground_command(i: int, g: StringName, strike: StringName, body_level: bool, dir: StringName,
		follow_up: bool) -> void:
	var me: Variant = _c[i]
	var opp: Variant = _c[1 - i]
	var s: FighterCombatState = me.combat
	var os: FighterCombatState = opp.combat
	var is_top := i == top
	if choke_active:
		if g == &"advance" and i != choker():
			# Hand fighting: tired hands pull less, for a player and an AI alike.
			var pace := sub_pace(choke_time)
			choke = maxf(0.0, choke - GrappleData.HAND_FIGHT_RELIEF * float(_sub().rate) * pace
					* StaminaSystem.curve(StaminaSystem.GRIP, s.stamina)
					* (GrappleData.HAND_FIGHT_BASE + att(me.attributes, &"submission_defense")))
			_spend(s, GrappleData.HAND_FIGHT_COST * pace)
			_start(i, &"hand_fight", GrappleData.HAND_FIGHT_TIME, _dt)
		return
	if _act[i] != &"" or _recover[i] > 0.0:
		_keep_press(i, g, dir)
		return
	if is_top:
		if g == &"clinch":
			_start_position(i, &"standup", GrappleData.DISENGAGE_TIME)
		elif g == &"takedown" or (g == &"advance" and state == &"back"):
			_start_submission(i, dir)
		elif g == &"advance":
			_start_transition(i, &"advance", dir, follow_up)
		elif g == &"" and strike != &"":
			var id := GrappleData.map_strike(state, &"top", strike)
			if id != &"" and body_level and StrikeData.STRIKES[strike].kind == &"punch":
				id = &"g_body"
			_start_strike(i, id)
		return
	# Bottom.
	if g == &"clinch":
		if state == &"guard":
			_start_transition(i, &"getup", GrappleData.UP, follow_up)
	elif g == &"takedown":
		if (state == &"guard" or state == &"half_guard") and _sweep_cd[i] <= 0.0:
			_start_transition(i, &"sweep", GrappleData.DOWN, follow_up)
	elif g == &"advance":
		if GrappleData.ESCAPE_TO.has(state):
			_start_transition(i, &"escape", dir, follow_up)
		elif not follow_up:  # (hammering the escape into the guard does not reach for the neck)
			_start_submission(i, dir)
	elif strike != &"":
		_start_strike(i, GrappleData.map_strike(state, &"bottom", strike))


## Reaches for the submission of this position and direction, if fighter i has one.
func _start_submission(i: int, dir: StringName) -> void:
	var d := GrappleData.sub_of(state, &"top" if i == top else &"bottom", dir)
	if choke_cooldown > 0.0 or d.is_empty():
		return
	_reach[i] = d.id
	_start_position(i, &"choke_sink", sink_time(_c[i].attributes) * float(d.time))
	var oc: CombatCommands = _c[1 - i].commands
	_act_flag[i] = oc.block


## Stand up from the top, or a submission attempt (no direction, not part of the position duel).
func _start_position(i: int, id: StringName, length: float) -> void:
	_start(i, id, length, _dt)
	_spend(_c[i].combat, GrappleData.ACTION_COST)
	_scramble(1 - i)


## Starts a transition in direction `dir` (&"": the system picks left or right).
func _start_transition(i: int, id: StringName, dir: StringName, follow_up: bool) -> void:
	var s: FighterCombatState = _c[i].combat
	var cmd: CombatCommands = _c[i].commands
	var counter := _counter[i] > 0.0
	var length := transition_time(id, _c[i].attributes, s.stamina) / clampf(cmd.grapple_pace, 0.5, 1.0)
	if counter:
		length *= GrappleData.COUNTER_TIME_MUL
	elif follow_up:
		length *= GrappleData.CHAIN_TIME_MUL
	_start(i, id, length, _dt)
	if dir == &"":
		dir = GrappleData.LEFT if _rng.randf() < 0.5 else GrappleData.RIGHT
	_act_dir[i] = dir
	_act_roll[i] = force_roll if force_roll >= 0.0 else _rng.randf()
	_act_counter[i] = counter
	_counter[i] = 0.0
	if not counter:
		_spend(s, GrappleData.ACTION_COST + (GrappleData.CHAIN_COST if follow_up else 0.0))
	_scramble(1 - i)


func _scramble(i: int) -> void:
	var s: FighterCombatState = _c[i].combat
	s.stamina = maxf(0.0, s.stamina - GrappleData.SCRAMBLE_COST)


## A press that cannot start now: during the own transition it is the follow-up (kept until
## the transition is over), otherwise it is kept for a moment.
func _keep_press(i: int, g: StringName, dir: StringName) -> void:
	if g == &"":
		return
	var own := GrappleData.is_transition(_act[i]) and not _act_done[i]
	_buf_left[i] = INF if own else GrappleData.PRESS_BUFFER
	_buf[i] = g
	_buf_dir[i] = dir


## Chance that fighter i's running transition gets through if nobody blocks it.
func _transition_chance(i: int) -> float:
	var me: Dictionary = _c[i].attributes
	var opp: Dictionary = _c[1 - i].attributes
	var c := 0.0
	match _act[i]:
		&"advance":
			var os: FighterCombatState = _c[1 - i].combat
			c = advance_chance(me, opp, os.guard >= GrappleData.COVER_THRESHOLD, state == &"guard", state == &"mount")
		&"escape":
			c = escape_chance(me, opp, state)
		&"sweep":
			c = sweep_chance(me, opp, state == &"guard")
		&"getup":
			c = getup_chance(me, opp)
		&"turn":
			c = turn_chance(me, opp, i == cage and _leans_in(1 - i))
		&"legs":
			c = _raw_takedown_chance(i) + GrappleData.LEGS_BONUS
	if _act_wrong[i]:
		c += GrappleData.WRONG_SIDE_BONUS
	if _act_busy[i]:
		c += GrappleData.BUSY_BONUS
	if _act_counter[i]:
		c += GrappleData.COUNTER_BONUS
	c *= StaminaSystem.curve(StaminaSystem.BURST, _c[i].combat.stamina)
	return clampf(c, GrappleData.CHANCE_MIN, GrappleData.CHANCE_MAX)


## One step of the position duel for fighter i's transition: blocked, held, or through.
func _step_transition(i: int) -> void:
	if not GrappleData.is_transition(_act[i]) or _act_done[i] or _act_through[i]:
		return
	var j := 1 - i
	var t := _act_time[i]
	if GrappleData.STRIKES.has(_act[j]) and not _act_done[j]:
		_act_busy[i] = true
	if _deny[j] != &"" and _deny_time[j] >= GrappleData.DENY_HOLD - 1e-9 and t >= GrappleData.DENY_FROM - 1e-9:
		if _deny[j] == _act_dir[i]:
			_stop_transition(i, true)
			return
		_act_wrong[i] = true
	if t < GrappleData.DENY_UNTIL * _act_len[i] - 1e-9:
		return
	last_chance = _transition_chance(i)
	if _act_roll[i] < last_chance:
		_act_through[i] = true
	else:
		_stop_transition(i, false)


## The transition ends without effect: blocked by the opponent, or held by strength.
func _stop_transition(i: int, denied: bool) -> void:
	var j := 1 - i
	var timed := denied and _deny_time[j] <= _act_time[i] + 1e-9
	var id := _act[i]
	_finish(i, false)
	_buf[i] = &""
	_recover[i] = GrappleData.HELD_TIME
	if not denied:
		_emit(&"held", j, id)
		return
	_recover[i] = GrappleData.COUNTERED_TIME if timed else GrappleData.DENIED_TIME
	_spend(_c[i].combat, GrappleData.DENIED_COST)
	if timed:
		_counter[j] = GrappleData.COUNTER_WINDOW
	else:
		_spend(_c[j].combat, GrappleData.DENY_COST)
	_emit(&"denied", j, id).counter = timed


func _reset_duel(i: int) -> void:
	_deny[i] = &""
	_deny_time[i] = 0.0
	_recover[i] = 0.0
	_counter[i] = 0.0
	_buf[i] = &""
	_buf_dir[i] = &""
	_buf_left[i] = 0.0


func _start_strike(i: int, id: StringName) -> void:
	if id == &"":
		return
	var d: Dictionary = GrappleData.STRIKES[id]
	_start(i, id, float(d.windup) + float(d.recovery), _dt)
	var s: FighterCombatState = _c[i].combat
	var stale := 0
	if state == &"clinch":
		# The same one over and over gets weaker and costs more, like on the feet.
		s.repeat_count = s.repeat_count + 1 if id == s.repeat_id else 1
		s.repeat_id = id
		s.repeat_age = 0.0
		stale = clampi(s.repeat_count - StrikeSystem.REPEAT_FREE, 0, StrikeSystem.STALE_MAX)
	s.stale = stale
	_spend(s, GrappleData.STRIKE_COST * (1.0 + StrikeSystem.STALE_COST * stale))


# ------------------------------------------------------------------------------
# post_step

func post_step(dt: float, a: Variant, b: Variant) -> void:
	_c[0] = a
	_c[1] = b
	_dt = dt
	var sa: FighterCombatState = a.combat
	var sb: FighterCombatState = b.combat
	if state == &"":
		for i in 2:
			var s: FighterCombatState = _c[i].combat
			if _act[i] != &"" and not _act_done[i] and (fight_over or DamageSystem.is_down(s)):
				_clear_action(i)
			if is_shooting(i):
				_lunge(i, dt)
	elif state == &"clinch" and (DamageSystem.is_down(sa) or DamageSystem.is_down(sb)):
		_set_state(&"", -1)
	_step_transition(0)
	_step_transition(1)
	if _flip:
		_resolve_action(1)
		_resolve_action(0)
	else:
		_resolve_action(0)
		_resolve_action(1)
	_step_clinch(dt)
	_step_pair(dt)
	if fight_over and _frozen < 0 and (GrappleData.is_ground_state(state) or state == &"takedown"):
		_post_fight += dt
		if _post_fight >= _rise_delay() - 1e-9:
			_winner_stands_up()
	_write_layout(dt)
	_sync(0, sa, dt)
	_sync(1, sb, dt)


func _resolve_action(i: int) -> void:
	var id := _act[i]
	if id == &"" or _act_done[i] or id == &"choking":
		return
	if GrappleData.STRIKES.has(id):
		_resolve_strike(i, id)
		return
	if _act_time[i] < _act_len[i] - 1e-9:
		return
	var me: Variant = _c[i]
	var opp: Variant = _c[1 - i]
	var s: FighterCombatState = me.combat
	var os: FighterCombatState = opp.combat
	match id:
		&"clinch_reach":
			var ok := not fight_over and os.down_state == &"" and not DamageSystem.incapacitated(s) \
					and _dist() <= GrappleData.CLINCH_RANGE \
					and _roll(clinch_chance(me.attributes, opp.attributes))
			_finish(i, ok)
			if ok:
				_enter_grapple(&"clinch", i, 1 - i)
				_emit(&"clinch", i, &"")
			else:
				_start(i, &"whiff", GrappleData.WHIFF_TIME, 0.0)
		&"shoot":
			var ok := false
			if not fight_over and os.down_state == &"" and _dist() <= GrappleData.SHOOT_FINISH_RANGE:
				var c := _takedown_chance(i)
				if _act_flag[i]:
					c *= GrappleData.SPRAWL_MUL
				ok = _roll(c)
			_finish(i, ok)
			if ok:
				_begin_takedown(i)
			else:
				_stuff(i, GrappleData.STUFFED_TIME, GrappleData.STUFFED_STAMINA)
		&"trip":
			var c2 := _takedown_chance(i)
			if i == top:
				c2 += GrappleData.TRIP_CONTROL_BONUS
			if cage >= 0:
				c2 += -GrappleData.PINNED_TRIP_PENALTY if i == cage else GrappleData.PRESS_TRIP_BONUS
			if _act_flag[i]:
				c2 *= GrappleData.SPRAWL_MUL
			var ok2 := _roll(c2)
			_finish(i, ok2)
			if ok2:
				_begin_takedown(i)
			else:
				_stuff(i, GrappleData.TRIP_STUFFED_TIME, 0.0)
		&"break":
			var ok3 := _roll(break_chance(me.attributes, opp.attributes, i != top) \
					- (GrappleData.PINNED_BREAK_PENALTY if i == cage else 0.0))
			_break_cd[i] = GrappleData.BREAK_COOLDOWN
			_finish(i, ok3)
			if ok3:
				_emit(&"clinch_break", i, &"")
				_separate()
		&"advance":
			var ok4 := _act_through[i]
			_finish(i, ok4)
			if ok4 and GrappleData.ADVANCE_TO.has(state):
				_set_state(GrappleData.ADVANCE_TO[state], top)
				_emit(&"position", i, state)
		&"escape":
			var ok5 := _act_through[i] and not choke_active
			_finish(i, ok5)
			if ok5 and GrappleData.ESCAPE_TO.has(state):
				s.ground_hurt = 0
				_set_state(GrappleData.ESCAPE_TO[state], top)
				_emit(&"position", i, state)
		&"sweep":
			var ok6 := _act_through[i] and not choke_active
			_finish(i, ok6)
			if ok6:
				s.ground_hurt = 0
				# Roles swap; re-anchor on the new bottom (the old top) to keep the motion short.
				var nb := 1 - i
				anchor_yaw = FighterMovement.wrap_angle(_pyaw[nb])
				_set_anchor((_px[0] + _px[1]) * 0.5, (_pz[0] + _pz[1]) * 0.5)
				_sweep_cd[0] = GrappleData.SWEEP_COOLDOWN
				_sweep_cd[1] = GrappleData.SWEEP_COOLDOWN
				_set_state(GrappleData.SWEEP_TO[state], i)
				_emit(&"sweep", i, state)
		&"getup":
			var ok7 := _act_through[i] and not choke_active
			_finish(i, ok7)
			if ok7:
				s.ground_hurt = 0
				_emit(&"standup", i, &"")
				_begin_standup()
		&"turn":
			var ok9 := _act_through[i]
			_finish(i, ok9)
			if ok9:
				_turn(i)
		&"legs":
			var ok10 := _act_through[i]
			_finish(i, ok10)
			if ok10:
				_buf[i] = &""
				_begin_takedown(i, 1 if _act_dir[i] == GrappleData.LEFT else -1)
		&"standup":
			_finish(i, true)
			_emit(&"standup", i, &"")
			_begin_standup()
		&"choke_sink":
			var ok8 := not fight_over and _roll(sink_chance(me.attributes, opp.attributes, _act_flag[i]) + float(GrappleData.sub_by_id(_reach[i]).sink))
			_finish(i, ok8)
			if ok8:
				_lock(i, _reach[i])
			else:
				choke_cooldown = GrappleData.SINK_FAIL_COOLDOWN
				_recover[i] = GrappleData.sub_by_id(_reach[i]).recover
				_emit(&"held", 1 - i, &"submission")
		_:
			# dive, whiff, sprawl, stuffed, hand_fight: just end.
			_finish(i, true)


## How long the winner of a finished fight stays down.
func _rise_delay() -> float:
	return GrappleData.POST_FIGHT_STANDUP_DELAY + (GrappleData.POST_FIGHT_UNTANGLE if tapped >= 0 and GrappleData.MORE_SUBS.has(sub) else 0.0)


## Submission `id` of fighter i is on.
func _lock(i: int, id: StringName) -> void:
	# A position action the other one started during the sink is lost.
	var bi := 1 - i
	if _act[bi] != &"" and not _act_done[bi]:
		_clear_action(bi)
	choke_active = true
	choke = GrappleData.CHOKE_START
	choke_time = 0.0
	sub = id
	sub_by = i
	stall_time = 0.0
	_emit(&"choke", i, id)
	_start(i, &"choking", 0.0, 0.0)


func _takedown_chance(i: int) -> float:
	return _raw_takedown_chance(i) * StaminaSystem.curve(StaminaSystem.BURST, _c[i].combat.stamina)


func _raw_takedown_chance(i: int) -> float:
	var s: FighterCombatState = _c[i].combat
	var os: FighterCombatState = _c[1 - i].combat
	var opp_hurt := os.rocked or os.body_hurt > 0.0
	return takedown_chance(_c[i].attributes, _c[1 - i].attributes, opp_hurt,
			os.stamina / maxf(1.0, os.max_stamina), s.stamina / maxf(1.0, s.max_stamina))


func _resolve_strike(i: int, id: StringName) -> void:
	var d: Dictionary = GrappleData.STRIKES[id]
	var windup: float = d.windup
	if not _act_flag[i] and _act_time[i] >= windup - 1e-9:
		_act_flag[i] = true
		_land_strike(i, d)
		if _act[i] != id:
			return  # the hit changed the state (knockdown in the clinch) or ended the fight
	if _act_time[i] >= _act_len[i] - 1e-9:
		_finish(i, true)


func _land_strike(i: int, d: Dictionary) -> void:
	if fight_over:
		return
	var j := 1 - i
	var att_c: Variant = _c[i]
	var dfd: Variant = _c[j]
	var s: FighterCombatState = att_c.combat
	var ds: FighterCombatState = dfd.combat
	# A defender whose way out can no longer be stopped is already gone.
	var da := _act[j]
	if (da == &"escape" or da == &"sweep" or da == &"getup") and _act_through[j] and not choke_active:
		return
	var zone: StringName = d.zone
	var base: float = d.damage
	var damage := base * FighterAttributes.attribute_modifier(float(att_c.attributes.punch_power)) \
			* DefenseSystem.defence_factor(dfd.attributes, zone) * StaminaSystem.curve(StaminaSystem.POWER, s.stamina) \
			* float(GrappleData.POSITION_STRIKE_MUL.get(state, 1.0))
	if state == &"clinch":
		damage *= StrikeSystem.stale_damage_factor(s.stale)
	if cage >= 0:
		damage *= GrappleData.PINNED_STRIKE_MUL if i == cage else GrappleData.PRESS_STRIKE_MUL
	if j != top and (state == &"guard" or state == &"half_guard"):
		damage *= guard_strike_factor(dfd.attributes)
	var blocked := false
	var stamina_damage := 0.0
	var full_damage := damage
	if state == &"clinch":
		var striking := GrappleData.STRIKES.has(da) and not _act_done[j]
		if ds.guard >= GrappleData.COVER_THRESHOLD and not striking:
			blocked = true
			damage *= GrappleData.CLINCH_BLOCK_MUL
			stamina_damage = full_damage * DefenseSystem.BLOCK_STAMINA_MUL
	elif j != top and zone == &"head" and ds.guard >= GrappleData.COVER_THRESHOLD:
		blocked = true
		damage *= GrappleData.COVER_HEAD_MUL
	if not blocked and zone == &"body":
		stamina_damage = damage * StaminaSystem.BODY_HIT_DRAIN
	var h: HealthZones = dfd.health
	var body_before := h.body
	if zone == &"head":
		h.head = maxf(0.0, h.head - damage * GrappleData.HEAD_WEAR)
	else:
		h.body = maxf(0.0, h.body - damage)
	StaminaSystem.drain(ds, stamina_damage, full_damage)
	if blocked and StaminaSystem.is_hard(full_damage):
		ds.regen_delay = maxf(ds.regen_delay, StaminaSystem.REGEN_DELAY)
	if not blocked:
		stall_time = 0.0  # covered or blocked hits do not count: a turtled bottom gets stood up

	# Hit reaction (same fields as standing strikes).
	var am: FighterMovement = att_c.movement
	var dm: FighterMovement = dfd.movement
	var lateral := (am.x - dm.x) * cos(dm.yaw) - (am.z - dm.z) * sin(dm.yaw)
	var strength := minf(1.0, damage / CombatSystem.STRENGTH_REF)
	ds.last_hit_zone = zone
	ds.last_hit_age = 0.0
	ds.prev_last_hit_age = 0.0
	ds.last_hit_strength = strength
	ds.last_hit_side = clampf(lateral / CombatSystem.SIDE_REF, -1.0, 1.0)
	ds.last_hit_blocked = blocked
	if not blocked:
		ds.last_hit_seq += 1

	var e := _emit(&"blocked" if blocked else &"hit", i, d.id)
	e.zone = zone
	e.damage = damage
	e.stamina_damage = stamina_damage
	e.position = _impact_point(j, zone)
	var grounded := state != &"clinch"
	# Covered hits on the ground still go through DamageSystem with the reduced damage (daze).
	if blocked and not grounded:
		return
	# A clean hit interrupts the defender's own grapple strike before it lands.
	if not blocked and GrappleData.STRIKES.has(da) and not _act_flag[j] and not _act_done[j]:
		_clear_action(j)
	var result := DamageSystem.on_clean_hit(ds, h, zone, -1, damage, false, body_before, grounded)
	if result == &"":
		return
	if state == &"clinch" and DamageSystem.is_down(ds):
		# Knocked down out of the clinch: the Phase 3 fall takes over.
		ds.fall_side = ds.last_hit_side
		# On one knee at the other one's legs there is no way back over the heels: he goes down forward,
		# to the side his head is on.
		if _on_the_legs(j):
			ds.fall_kind = &"front"
			ds.fall_side = 0.6 if _act_dir[j] == GrappleData.LEFT else -0.6
		var pinned := i == cage
		_set_state(&"", -1)
		dm.vx = 0.0
		dm.vz = 0.0
		_let_go(am, ds, pinned)
		_gone[i] = 0.0
		_gone_way[i] = _wish(i)
	var e2 := _emit(result, i, d.id)
	e2.copy_from(e)
	e2.type = result
	if result == &"ko" or result == &"tko":
		_finish_fight(i, result)


## Whoever knocked the other one down out of the clinch lets go and gets clear of him: half a step
## back, and to the side when he goes down forward on his face (his head goes to the other side). With his
## back to the fence there is only the side.
func _let_go(m: FighterMovement, down: FighterCombatState, pinned: bool) -> void:
	var way := Vector2(0.0, 0.0 if pinned else -1.0)
	if down.fall_kind == &"front" and (pinned or down.ko):
		way.x = 1.0 if down.fall_side >= 0.0 else -1.0
	way = way.limit_length(1.0) * GrappleData.LET_GO
	m.vx = sin(m.yaw) * way.y + cos(m.yaw) * way.x
	m.vz = cos(m.yaw) * way.y - sin(m.yaw) * way.x


## Free again as soon as he lets go of the direction or takes another one; after a knockdown also after
## LET_GO_TIME. (Followed step by step: the camera turns with the finish, and a held key with it.)
func _step_gone(i: int, dt: float) -> void:
	_gone[i] += dt
	var way := _wish(i)
	if way.length() < 0.2 or way.normalized().dot(_gone_way[i].normalized()) < 0.5 \
			or (_gone[i] > GrappleData.LET_GO_TIME and not fight_over):
		_gone[i] = -1.0
	_gone_way[i] = way


## Where fighter i wants to walk.
func _wish(i: int) -> Vector2:
	var way: MoveIntent = _c[i].intent
	return Vector2(way.x, way.z)


func _impact_point(j: int, zone: StringName) -> Vector3:
	var m: FighterMovement = _c[j].movement
	var hs: float = _c[j].height_scale
	if state == &"clinch":
		return Vector3(m.x + sin(m.yaw) * 0.15, (1.6 if zone == &"head" else 1.1) * hs, m.z + cos(m.yaw) * 0.15)
	if zone == &"head" and j != top and state != &"back":
		# Lying: the head is about 0.75 m behind the hips.
		return Vector3(m.x - sin(m.yaw) * 0.75, 0.2, m.z - cos(m.yaw) * 0.75)
	return Vector3(m.x, 0.3 if zone == &"body" else 0.8, m.z)


func _step_pair(dt: float) -> void:
	if state == &"":
		return
	if state == &"clinch":
		var long := state_time >= GrappleData.CLINCH_MAX_TIME - 1e-9 and not _on_the_legs(0) and not _on_the_legs(1)
		if (long or not in_play) and not fight_over:
			_emit(&"clinch_break", -1, &"")
			_separate()
		return
	if state == &"takedown":
		if _dive_punch and top >= 0 and state_time >= _takedown_len * GrappleData.DIVE_HIT - 1e-9:
			_dive_punch = false
			if follow != null and in_play and not fight_over:
				follow.land(top, &"fu_dive", &"head", _impact_point(1 - top, &"head"), 1.0)
				if follow.fight_over:
					_finish_fight(top, follow.method)
					return
		if state_time >= _takedown_len - 1e-9:
			var pulled := _pull
			_set_state(_landing, top)
			if _slam and in_play:
				_apply_slam()
			if pulled and in_play and not fight_over:
				_lock(1 - top, &"guillotine")
		return
	if state == &"standup":
		if state_time >= (GrappleData.POST_FIGHT_STANDUP_TIME if _frozen >= 0 else GrappleData.STANDUP_TIME) - 1e-9:
			_end_standup()
		return
	# Ground.
	if fight_over:
		return
	if choke_active:
		var t := choker()
		var ts: FighterCombatState = _c[t].combat
		var bs2: FighterCombatState = _c[1 - t].combat
		var bc: CombatCommands = _c[1 - t].commands
		var pace := sub_pace(choke_time)
		choke_time += dt
		# Hand fighting (pre_step) may already have broken it this step.
		if choke > 0.0:
			choke += choke_rate(_c[t].attributes, bs2.stamina / maxf(1.0, bs2.max_stamina), bc.block) \
					* float(_sub().rate) * StaminaSystem.curve(StaminaSystem.GRIP, ts.stamina) * pace * dt
			ts.stamina = maxf(0.0, ts.stamina - GrappleData.CHOKE_TOP_DRAIN * pace * dt)
			ts.regen_delay = StaminaSystem.REGEN_DELAY
		if choke >= 1.0:
			choke = 1.0
			tapped = 1 - t
			_emit(&"submission", t, sub)
			_finish_fight(t, &"submission")
		elif choke <= 0.0 or ts.stamina <= 0.0:
			choke = 0.0
			choke_active = false
			choke_cooldown = GrappleData.CHOKE_BREAK_COOLDOWN
			_spend(ts, GrappleData.CHOKE_BREAK_COST)
			if _act[t] == &"choking":
				_clear_action(t)
			_recover[t] = maxf(_recover[t], float(_sub().recover))
			_emit(&"choke_escape", 1 - t, sub)
		return
	if _act[0] == &"choke_sink" or _act[1] == &"choke_sink":
		return
	stall_time += dt
	if stall_time >= (GrappleData.STALL_TIME if in_play else GrappleData.BELL_STANDUP_DELAY) - 1e-9:
		_emit(&"standup", -1, &"")
		_begin_standup()


## Landing of a shoot or trip: body damage through DamageSystem (grounded), stamina loss.
func _apply_slam() -> void:
	var t := top
	var bot: Variant = _c[1 - t]
	var h: HealthZones = bot.health
	var bs: FighterCombatState = bot.combat
	var body_before := h.body
	h.body = maxf(0.0, h.body - GrappleData.SLAM_DAMAGE)
	bs.stamina = maxf(0.0, bs.stamina - GrappleData.SLAM_STAMINA)
	if fight_over:
		return
	var result := DamageSystem.on_clean_hit(bs, h, &"body", -1, GrappleData.SLAM_DAMAGE, false, body_before, true)
	if result == &"":
		return
	var e := _emit(result, t, &"")
	e.zone = &"body"
	e.damage = GrappleData.SLAM_DAMAGE
	if result == &"ko" or result == &"tko":
		_finish_fight(t, result)


func _finish_fight(w: int, m: StringName) -> void:
	fight_over = true
	winner = w
	method = m
	var ws: FighterCombatState = _c[w].combat
	ws.won = true
	(_c[1 - w].combat as FighterCombatState).lost = true  # render only
	# On the ground the winner first stands up: the celebration (CELEBRATE_DELAY into this
	# timer) starts shortly after he is on his feet.
	ws.celebrate_timer = -(_rise_delay() + GrappleData.STANDUP_TIME) \
			if on_ground() else 0.0
	_post_fight = 0.0
	choke_active = false
	for i in 2:
		if _act[i] != &"" and not _act_done[i]:
			_clear_action(i)


## After a finish on the ground: the loser stays in their pose, the winner gets up beside them
## (behind them from back control, off to the side of their feet from between their legs).
func _winner_stands_up() -> void:
	if winner < 0 or winner > 1:
		return  # fight_over without a winner (tests): nobody stands up
	var w := winner
	var l := 1 - w
	_frozen = l
	var lx := _px[l]
	var lz := _pz[l]
	var left_x := cos(anchor_yaw)
	var left_z := -sin(anchor_yaw)
	var side := 1.0 if (_px[w] - lx) * left_x + (_pz[w] - lz) * left_z >= 0.0 else -1.0
	var ox := left_x * side
	var oz := left_z * side
	if w == top and (state == &"back" or state == &"guard" or state == &"half_guard"):
		var fwd := -0.94 if state == &"back" else 1.0
		var lat := 0.35 if state == &"back" else 0.6
		ox = left_x * lat + sin(anchor_yaw) * fwd
		oz = left_z * lat + cos(anchor_yaw) * fwd
	elif w != top and tapped == l and state == &"guard":
		# From under him: scoots back out from between his knees.
		ox = -sin(anchor_yaw)
		oz = -cos(anchor_yaw)
	var p := _clamp_in_cage(lx + ox * GrappleData.POST_FIGHT_DISTANCE,
			lz + oz * GrappleData.POST_FIGHT_DISTANCE, FighterMovement.BODY_RADIUS)
	_sx[w] = p.x
	_sz[w] = p.y
	_syaw[w] = atan2(lx - p.x, lz - p.y)
	_sx[l] = lx
	_sz[l] = lz
	_syaw[l] = _pyaw[l]
	_release_loser(l, p)
	var keep_choke := choke
	_set_state(&"standup", top)
	choke = keep_choke if tapped >= 0 else 0.0
	prev_choke = choke


## A knocked-out / stopped fighter (KO or TKO, not a tap) leaves the grapple when the winner
## gets up: he lies "down" for good, and g_prev_state / g_prev_role keep the position he was
## finished in. The bottom (DownPoses' grounded variant) covers, comes round and sits up; a
## top fighter knocked out from underneath slumps off onto his side, away from the winner
## (fall_side: + = his left). After the decision only: outcome, method and timing unchanged.
func _release_loser(l: int, winner_at: Vector2) -> void:
	var s: FighterCombatState = _c[l].combat
	if not s.ko:
		return
	s.g_prev_role = &"top" if l == top else &"bottom"
	if l == top:
		var left := Vector2(cos(_pyaw[l]), -sin(_pyaw[l]))
		var to_w := winner_at - Vector2(_px[l], _pz[l])
		s.fall_side = -0.6 if to_w.dot(left) >= 0.0 else 0.6
	s.g_prev_state = state
	s.g_state = &""
	s.g_role = &""
	s.g_time = 0.0
	s.prev_g_time = 0.0
	s.down_state = &"down"
	s.down_timer = 0.0
	s.prev_down_timer = 0.0
	s.down_duration = INF


## `legs`: after a leg attack at the fence, the side the legs are pulled to (see _legs).
func _begin_takedown(t: int, legs := 0) -> void:
	var wrestling: float = _c[t].attributes.wrestling
	var guard_skill: float = _c[1 - t].attributes.ground_control
	var landing := &"half_guard" if wrestling - guard_skill >= GrappleData.HALF_GUARD_MARGIN else &"guard"
	var tight := state == &"clinch" and _clamp_in_cage(anchor_x, anchor_z, GrappleData.ANCHOR_FENCE_MARGIN) \
			.distance_to(Vector2(anchor_x, anchor_z)) > 0.05
	_enter_grapple(&"takedown", t, 1 - t)
	_slide = tight
	_takedown_len = GrappleData.TAKEDOWN_TIME
	if legs != 0:
		# The feet go to that side, the head the other way along the fence.
		_legs = legs
		_slide = true
		_takedown_len = GrappleData.LEGS_FALL_TIME
		anchor_yaw = FighterMovement.wrap_angle(anchor_yaw - GrappleData.LEGS_ROUND * legs)
	_landing = landing
	_slam = true
	_emit(&"takedown", t, landing)


func _begin_standup() -> void:
	var t := top
	var bt := 1 - t
	var mx := (_px[0] + _px[1]) * 0.5
	var mz := (_pz[0] + _pz[1]) * 0.5
	var dx := _px[t] - _px[bt]
	var dz := _pz[t] - _pz[bt]
	var length := sqrt(dx * dx + dz * dz)
	if length < 0.05:
		dx = sin(anchor_yaw)
		dz = cos(anchor_yaw)
	else:
		dx /= length
		dz /= length
	var p := _clamp_in_cage(mx, mz, GrappleData.STANDUP_DISTANCE * 0.5 + FighterMovement.BODY_RADIUS)
	var half := GrappleData.STANDUP_DISTANCE * 0.5
	_sx[bt] = p.x - dx * half
	_sz[bt] = p.y - dz * half
	_syaw[bt] = atan2(dx, dz)
	_sx[t] = p.x + dx * half
	_sz[t] = p.y + dz * half
	_syaw[t] = FighterMovement.wrap_angle(_syaw[bt] + PI)
	_set_state(&"standup", t)


func _end_standup() -> void:
	for i in 2:
		if i == _frozen:
			continue
		_px[i] = _sx[i]
		_pz[i] = _sz[i]
		_pyaw[i] = _syaw[i]
		_write_pose(i)
	_set_state(&"", -1)


## Clinch break: separate to BREAK_DISTANCE (at the fence CAGE_BREAK_DISTANCE), facing each other, back to free.
func _separate() -> void:
	var held := 1 - top
	var ctl := top
	var mx := (_px[0] + _px[1]) * 0.5
	var mz := (_pz[0] + _pz[1]) * 0.5
	var dx := _px[ctl] - _px[held]
	var dz := _pz[ctl] - _pz[held]
	var length := sqrt(dx * dx + dz * dz)
	if length < 0.05:
		dx = -sin(anchor_yaw)
		dz = -cos(anchor_yaw)
	else:
		dx /= length
		dz /= length
	var half := (GrappleData.CAGE_BREAK_DISTANCE if cage >= 0 else GrappleData.BREAK_DISTANCE) * 0.5
	var p := _clamp_in_cage(mx, mz, half + FighterMovement.BODY_RADIUS)
	_px[held] = p.x - dx * half
	_pz[held] = p.y - dz * half
	_pyaw[held] = atan2(dx, dz)
	_px[ctl] = p.x + dx * half
	_pz[ctl] = p.y + dz * half
	_pyaw[ctl] = FighterMovement.wrap_angle(_pyaw[held] + PI)
	_write_pose(0)
	_write_pose(1)
	_set_state(&"", -1)


# ------------------------------------------------------------------------------
# The clinch in motion

func _leave_clinch() -> void:
	cage = -1
	_panel = -1
	_vel = Vector2.ZERO
	_swing = 0.0
	_rock = 0.0
	_push[0] = Vector2.ZERO
	_push[1] = Vector2.ZERO


## Fighter i got through with his turn: he has the better grip now, and off the fence the pair
## swings round so that the other one ends up on it.
func _turn(i: int) -> void:
	var at_cage := i == cage
	var dir := 1.0 if _act_dir[i] == GrappleData.LEFT else -1.0
	if i != top:
		# Same places, other roles: the anchor is the held fighter.
		var fwd := Vector2(sin(anchor_yaw), cos(anchor_yaw)) * GrappleData.CLINCH_DISTANCE
		anchor_x += fwd.x
		anchor_z += fwd.y
		anchor_yaw = FighterMovement.wrap_angle(anchor_yaw + PI)
		_set_state(&"clinch", i)
	stall_time = 0.0
	if at_cage:
		cage = -1
		_vel = Vector2.ZERO
		_swing = PI * dir
		_swing_t = 0.0
	_emit(&"turn", i, &"cage" if at_cage else &"clinch")


## The push fighter i puts into the pair in this step (his strength along the held direction).
func _push_of(i: int) -> Vector2:
	var cmd: CombatCommands = _c[i].commands
	var s: FighterCombatState = _c[i].combat
	var id := _act[i] if not _act_done[i] else &""
	if cmd.push == Vector2.ZERO or fight_over or _swing != 0.0 or _recover[i] > 0.0 or _deny[i] != &"" \
			or DamageSystem.incapacitated(s) or (id != &"" and not GrappleData.STRIKES.has(id)) or _on_the_legs(1 - i):
		return Vector2.ZERO
	return cmd.push.limit_length(1.0) * push_strength(_c[i].attributes, s.stamina, i == top) \
			* (GrappleData.PUSH_STRIKING if id != &"" else 1.0)


## Fighter i pushes the pinned opponent into the fence.
func _leans_in(i: int) -> bool:
	return cage == 1 - i and _push[i].dot(Vector2(_nx[_panel], _nz[_panel])) >= GrappleData.CAGE_PRESS


func _step_clinch(dt: float) -> void:
	if state != &"clinch":
		return
	stall_time = 0.0 if _on_the_legs(0) or _on_the_legs(1) else stall_time + dt
	_move_clinch(dt)
	if stall_time >= GrappleData.CLINCH_IDLE_TIME - 1e-9 and not fight_over:
		_emit(&"clinch_break", -1, &"")
		_separate()


## One step of the pair: pushes and turns it, keeps it inside the cage, pins and frees.
func _move_clinch(dt: float) -> void:
	var hx := anchor_x
	var hz := anchor_z
	var fwd := Vector2(sin(anchor_yaw), cos(anchor_yaw)) * GrappleData.CLINCH_DISTANCE
	var tx := anchor_x + fwd.x
	var tz := anchor_z + fwd.y
	var yaw0 := anchor_yaw
	var mid := Vector2(hx, hz) + fwd * 0.5
	for i in 2:
		_push[i] = _push_of(i)
		if _push[i] != Vector2.ZERO:
			_wear(_c[i].combat, GrappleData.PUSH_DRAIN * _push[i].length() * dt)
	var net := _push[0] + _push[1]
	# A turn announces itself: the pair is rocked to that side first.
	var rock := 0.0
	for i in 2:
		if _act[i] == &"turn" and not _act_done[i]:
			rock += (1.0 if _act_dir[i] == GrappleData.LEFT else -1.0) * GrappleData.TURN_ROCK \
					* minf(1.0, _act_time[i] / (GrappleData.DENY_UNTIL * _act_len[i]))
	rock = lerpf(_rock, rock, 1.0 - exp(-GrappleData.LAYOUT_RATE * dt))
	anchor_yaw += rock - _rock
	_rock = rock
	if _swing != 0.0:
		_swing_t += dt
		var left := PI * (1.0 - GrappleData.swing_way(_swing_t * GrappleData.SWING_RATE / PI)) * signf(_swing)
		anchor_yaw += _swing - left
		_swing = left if absf(left) > 1e-6 else 0.0
		_vel = Vector2.ZERO
	elif cage >= 0:
		var n := Vector2(_nx[_panel], _nz[_panel])
		if _leans_in(1 - cage):
			_wear(_c[cage].combat, GrappleData.PINNED_DRAIN * dt)
		# Along the fence it goes slowly, into it not at all.
		var out := net.dot(n)
		net = (net - n * out) * GrappleData.CAGE_SLIDE + n * minf(out, 0.0)
		var want := atan2(-n.x, -n.y) + (0.0 if cage != top else PI) + _rock
		anchor_yaw += FighterMovement.wrap_angle(want - anchor_yaw) * (1.0 - exp(-GrappleData.CAGE_SQUARE_RATE * dt))
	elif net.length() > 0.05:
		# Driven by the one who puts more into it; he turns to push straight ahead.
		var lead := 0 if _push[0].dot(net) >= _push[1].dot(net) else 1
		var face := anchor_yaw + (0.0 if lead != top else PI)
		var off := FighterMovement.wrap_angle(atan2(net.x, net.y) - face)
		if absf(off) > PI * 0.67:
			net *= GrappleData.PULL_MUL  # straight back: he drags the other one along
		else:
			var turn := GrappleData.PUSH_TURN * minf(1.0, net.length()) * dt
			anchor_yaw += clampf(off, -turn, turn)
	_vel += (net * GrappleData.PUSH_SPEED - _vel) * (1.0 - exp(-GrappleData.PUSH_RATE * dt))
	if _vel.length() < 0.01 and net == Vector2.ZERO:
		_vel = Vector2.ZERO
	mid += _vel * dt
	anchor_yaw = FighterMovement.wrap_angle(anchor_yaw)
	fwd = Vector2(sin(anchor_yaw), cos(anchor_yaw)) * GrappleData.CLINCH_DISTANCE
	anchor_x = mid.x - fwd.x * 0.5
	anchor_z = mid.y - fwd.y * 0.5
	_clamp_pair()
	_check_cage()
	# The bodies go along at once; only what is left of the entry eases in (_write_layout).
	var held := 1 - top
	var dyaw := FighterMovement.wrap_angle(anchor_yaw - yaw0)
	_carry(held, anchor_x - hx, anchor_z - hz, dyaw, dt)
	_carry(top, anchor_x + fwd.x - tx, anchor_z + fwd.y - tz, dyaw, dt)


func _carry(i: int, dx: float, dz: float, dyaw: float, dt: float) -> void:
	_px[i] += dx
	_pz[i] += dz
	_pyaw[i] = FighterMovement.wrap_angle(_pyaw[i] + dyaw)
	_walk[i] = Vector2(dx, dz) / maxf(dt, 1e-6)


## Stamina lost by leaning on each other: it wears him down, but empties nobody.
func _wear(s: FighterCombatState, amount: float) -> void:
	s.stamina = maxf(minf(s.stamina, StaminaSystem.LIGHT_FLOOR), s.stamina - amount)
	s.regen_delay = maxf(s.regen_delay, 2.0 * _dt)


## Shifts the anchor so that both fighters of the clinch stay inside the cage.
func _clamp_pair() -> void:
	var fwd := Vector2(sin(anchor_yaw), cos(anchor_yaw)) * GrappleData.CLINCH_DISTANCE
	var limit := cage_inradius - GrappleData.CAGE_GAP
	for pass_i in 3:
		for k in 8:
			var d := anchor_x * _nx[k] + anchor_z * _nz[k]
			d = maxf(d, d + fwd.x * _nx[k] + fwd.y * _nz[k])
			if d > limit:
				anchor_x -= _nx[k] * (d - limit)
				anchor_z -= _nz[k] * (d - limit)


## Pins the fighter who is pushed with his back against the fence, frees one who got off it.
func _check_cage() -> void:
	var fwd := Vector2(sin(anchor_yaw), cos(anchor_yaw))
	if cage >= 0:
		var at := Vector2(anchor_x, anchor_z) + (fwd * GrappleData.CLINCH_DISTANCE if cage == top else Vector2.ZERO)
		if cage_inradius - (at.x * _nx[_panel] + at.y * _nz[_panel]) > GrappleData.CAGE_FREE:
			cage = -1
			_panel = -1
		return
	if _swing != 0.0:
		return
	var best := GrappleData.CAGE_ALIGN
	for i in 2:
		var face := fwd if i != top else -fwd
		var at := Vector2(anchor_x, anchor_z) + (fwd * GrappleData.CLINCH_DISTANCE if i == top else Vector2.ZERO)
		for k in 8:
			var n := Vector2(_nx[k], _nz[k])
			if cage_inradius - at.dot(n) > GrappleData.CAGE_GAP + 0.02 or _push[1 - i].dot(n) < GrappleData.CAGE_PRESS:
				continue
			if -face.dot(n) > best:
				best = -face.dot(n)
				cage = i
				_panel = k
	if cage >= 0:
		stall_time = 0.0
		_emit(&"cage", 1 - cage, &"")


func _lunge(i: int, dt: float) -> void:
	var m: FighterMovement = _c[i].movement
	var o: FighterMovement = _c[1 - i].movement
	var dx := o.x - m.x
	var dz := o.z - m.z
	var dist := sqrt(dx * dx + dz * dz)
	var stop := maxf(GrappleData.SHOOT_STOP, 2.0 * FighterMovement.BODY_RADIUS)
	var step := minf(GrappleData.SHOOT_SPEED * dt, dist - stop)
	if step > 0.0 and dist > 1e-6:
		m.x += dx / dist * step
		m.z += dz / dist * step
	m.vx = 0.0
	m.vz = 0.0


func _stuff(i: int, length: float, extra_stamina: float) -> void:
	_start(i, &"stuffed", length, 0.0)
	if extra_stamina > 0.0:
		_spend(_c[i].combat, extra_stamina)
	_emit(&"stuffed", i, &"")


# ------------------------------------------------------------------------------
# State and layout

## Enter a grapple state from free: anchor at the midpoint, facing of the bottom (held).
func _enter_grapple(new_state: StringName, new_top: int, bottom: int) -> void:
	var from_free := state == &""
	for i in 2:
		var c: Variant = _c[i]
		if from_free:
			# In a grapple state the poses are already current (movement may have been
			# nudged by the separation since they were written).
			var m: FighterMovement = c.movement
			_px[i] = m.x
			_pz[i] = m.z
			_pyaw[i] = m.yaw
		var s: FighterCombatState = c.combat
		StrikeSystem.interrupt_strike(s)
		s.queued = &""
	anchor_yaw = FighterMovement.wrap_angle(_pyaw[bottom])
	_slide = false
	_legs = 0
	_set_anchor((_px[0] + _px[1]) * 0.5, (_pz[0] + _pz[1]) * 0.5)
	if new_state == &"clinch":
		# Standing they need no room to lie down: right where they are.
		anchor_x = (_px[0] + _px[1]) * 0.5
		anchor_z = (_pz[0] + _pz[1]) * 0.5
		_clamp_pair()
	_set_state(new_state, new_top)


## Where downed fighter j lies: Vector3(x, z of his hips, the way his feet point). `m`: the
## movement of the one who dives on him.
func _lying_at(j: int, m: FighterMovement) -> Vector3:
	var c: Variant = _c[j]
	var o: FighterMovement = c.movement
	var s: FighterCombatState = c.combat
	if s.fall_kind == &"front" and s.down_zone() != &"body":
		# On his knees, facing the attack: he is bowled over backwards.
		return Vector3(o.x - sin(o.yaw) * GrappleData.DIVE_KNOCK_BACK, o.z - cos(o.yaw) * GrappleData.DIVE_KNOCK_BACK, o.yaw)
	if not (_proxy.on_the_mat(c, DamageSystem.FALL_TIME + 0.02) if s.down_state == &"falling" else _proxy.evaluate(c)):
		return Vector3(o.x, o.z, o.yaw)
	var b := _proxy.body
	var hips := (b[HurtProxy.P_HIP_L] + b[HurtProxy.P_HIP_R]) * 0.5
	var spine := hips - (b[HurtProxy.P_CHEST_L] + b[HurtProxy.P_CHEST_R]) * 0.5
	var yaw := FighterMovement.wrap_angle(o.yaw + atan2(spine.x, spine.z))
	hips *= float(c.height_scale)
	var x := o.x + hips.x * cos(o.yaw) + hips.z * sin(o.yaw)
	var z := o.z - hips.x * sin(o.yaw) + hips.z * cos(o.yaw)
	if s.fall_kind == &"front":
		# Curled up on his side he has to roll onto his back anyway: to the side on which his
		# left side ends up towards the attacker (the layouts put the top there).
		var off := FighterMovement.wrap_angle(yaw - atan2(m.x - x, m.z - z))
		if off > 0.0:
			yaw = FighterMovement.wrap_angle(yaw - off + (PI if off > PI * 0.5 else 0.0))
	return Vector3(x, z, yaw)


## The dive: the one on the mat stays where he lies and the other one covers the whole way.
func _anchor_on_the_mat(j: int, spot: Vector3) -> void:
	anchor_yaw = spot.z
	_set_anchor(spot.x, spot.y)
	_px[j] = anchor_x
	_pz[j] = anchor_z
	_pyaw[j] = anchor_yaw


func _set_anchor(x: float, z: float) -> void:
	var p := _clamp_in_cage(x, z, GrappleData.ANCHOR_FENCE_MARGIN)
	anchor_x = p.x
	anchor_z = p.y


func _set_state(new_state: StringName, new_top: int) -> void:
	prev_state = state
	prev_top = top
	state = new_state
	top = new_top
	_pull = false
	state_time = 0.0
	prev_state_time = 0.0
	stall_time = 0.0
	_post_fight = 0.0
	if new_state != &"clinch" or prev_state != &"clinch":
		_leave_clinch()
	for i in 2:
		# The fighter whose transition led here keeps his follow-up press.
		if not (_act_done[i] and _act_ok[i]):
			_reset_duel(i)
		if not _act_done[i]:
			_clear_action(i)
	choke_active = false
	choke = 0.0
	prev_choke = 0.0
	if not GrappleData.is_ground_state(new_state):
		for i in 2:
			var s: FighterCombatState = _c[i].combat
			s.ground_hurt = 0


func _write_layout(dt: float) -> void:
	if state == &"" and _frozen < 0:
		return
	var ease := 1.0 - exp(-GrappleData.LAYOUT_RATE * dt)
	for i in 2:
		if state == &"" and i != _frozen:
			continue
		_target(i)
		var even := state == &"takedown" and (_slide or (i == top and _act[i] == &"dive"))
		var k := _dive_step() if even else ease
		_px[i] += (_tgx - _px[i]) * k
		_pz[i] += (_tgz - _pz[i]) * k
		_pyaw[i] = FighterMovement.wrap_angle(_pyaw[i] + FighterMovement.wrap_angle(_tgyaw - _pyaw[i]) * k)
		_write_pose(i)
		if state == &"clinch":
			var m: FighterMovement = _c[i].movement
			m.vx = _walk[i].x
			m.vz = _walk[i].y


## Share of the way still ahead of the diver that he covers in this step: the whole way,
## evenly over the dive (easing towards the layout would throw him half of it at once).
func _dive_step() -> float:
	var s0 := _dive_way(prev_state_time / _takedown_len)
	return (_dive_way(state_time / _takedown_len) - s0) / maxf(1.0 - s0, 1e-6)


## Part of his way at progress u: drives off, flies, lands.
static func _dive_way(u: float) -> float:
	var v := clampf(u, 0.0, 1.0)
	return v * v * (3.0 - 2.0 * v)


func _write_pose(i: int) -> void:
	var m: FighterMovement = _c[i].movement
	m.x = _px[i]
	m.z = _pz[i]
	m.yaw = _pyaw[i]
	m.vx = 0.0
	m.vz = 0.0


## Target pose of fighter i into _tgx/_tgz/_tgyaw.
func _target(i: int) -> void:
	if i == _frozen:
		_tgx = _px[i]
		_tgz = _pz[i]
		_tgyaw = _pyaw[i]
		return
	if state == &"standup":
		_tgx = _sx[i]
		_tgz = _sz[i]
		_tgyaw = _syaw[i]
		return
	if i != top:
		_tgx = anchor_x
		_tgz = anchor_z
		_tgyaw = anchor_yaw
		return
	# (A dive goes straight to the place beside the one who lies there.)
	var l: Dictionary = GrappleData.LAYOUT[_landing if state == &"takedown" and _act[i] == &"dive" else state]
	var fwd: float = l.fwd
	var lat: float = l.lat
	var yaw_off: float = l.yaw_off
	var sy := sin(anchor_yaw)
	var cy := cos(anchor_yaw)
	# forward = (sin, cos), left = (cos, -sin).
	_tgx = anchor_x + sy * fwd + cy * lat
	_tgz = anchor_z + cy * fwd - sy * lat
	_tgyaw = FighterMovement.wrap_angle(anchor_yaw + yaw_off)


## Keep a point at least `margin` inside the cage's octagon.
func _clamp_in_cage(x: float, z: float, margin: float) -> Vector2:
	var limit := cage_inradius - margin
	for pass_i in 3:
		for k in 8:
			var d := x * _nx[k] + z * _nz[k]
			if d > limit:
				x -= _nx[k] * (d - limit)
				z -= _nz[k] * (d - limit)
	return Vector2(x, z)


## Copy the pair state into the fighter's view (FighterCombatState g_* fields).
func _sync(i: int, s: FighterCombatState, dt: float) -> void:
	if i == _frozen:
		# The loser keeps their last grapple pose; only the clock runs.
		s.prev_g_time = s.g_time
		s.g_time += dt
		s.g_action = &""
		s.g_action_time = 0.0
		s.prev_g_action_time = 0.0
		s.g_action_len = 0.0
		s.g_action_ok = false
		s.prev_g_choke = s.g_choke
		s.g_dir = &""
		s.g_open = false
		s.g_deny = &""
		s.g_counter = 0.0
		s.g_recover = 0.0
		s.g_cage = &""
		s.g_swing = 0.0
		s.prev_g_swing = 0.0
		s.g_push = 0.0
		return
	s.g_state = state
	s.g_role = role_of(i)
	s.g_time = state_time
	s.prev_g_time = prev_state_time
	s.g_prev_state = prev_state
	s.g_prev_role = _role_in(prev_state, prev_top, i)
	s.g_action = _act[i]
	s.g_action_time = _act_time[i]
	s.prev_g_action_time = _act_prev[i]
	s.g_action_len = _act_len[i]
	s.g_action_ok = _act_ok[i]
	s.g_dir = dir_of(i)
	s.g_open = s.g_dir != &"" and not _act_through[i]
	s.g_deny = _deny[i]
	s.g_counter = _counter[i]
	s.g_recover = _recover[i]
	s.g_cage = cage_of(i)
	s.prev_g_swing = s.g_swing
	s.g_swing = _swing / PI
	s.g_push = 0.0
	if state == &"clinch":
		var fm: FighterMovement = _c[i].movement
		s.g_push = clampf(_push[i].dot(Vector2(sin(fm.yaw), cos(fm.yaw))), -1.0, 1.0)
	s.g_landing = _landing if state == &"takedown" else &""
	s.g_legs = _legs if state == &"takedown" else 0
	if state == &"":
		s.g_punch = false
	elif _act[i] == &"dive":
		s.g_punch = s.g_punch or _dive_punch
	s.g_choke = choke
	s.prev_g_choke = prev_choke
	s.g_sub = &""
	s.g_sub_mine = false
	if choke_active or tapped >= 0:
		s.g_sub = sub
		s.g_sub_mine = i == sub_by
	else:
		for k: int in [i, 1 - i]:
			if s.g_sub == &"" and _act[k] == &"choke_sink":
				s.g_sub = _reach[k]
				s.g_sub_mine = k == i
	s.g_tapped = tapped >= 0


static func _role_in(st: StringName, t: int, i: int) -> StringName:
	if st == &"" or t < 0:
		return &""
	if st == &"clinch":
		return &"control" if i == t else &"held"
	return &"top" if i == t else &"bottom"


# ------------------------------------------------------------------------------
# Helpers

func _start(i: int, id: StringName, length: float, t0: float) -> void:
	_act[i] = id
	_act_time[i] = t0
	_act_prev[i] = 0.0
	_act_len[i] = length
	_act_ok[i] = false
	_act_done[i] = false
	_act_flag[i] = false
	_clear_transition(i)


func _clear_transition(i: int) -> void:
	_act_dir[i] = &""
	_act_roll[i] = 0.0
	_act_through[i] = false
	_act_wrong[i] = false
	_act_busy[i] = false
	_act_counter[i] = false


func _finish(i: int, ok: bool) -> void:
	_act_ok[i] = ok
	_act_done[i] = true


func _clear_action(i: int) -> void:
	_act[i] = &""
	_act_time[i] = 0.0
	_act_prev[i] = 0.0
	_act_len[i] = 0.0
	_act_ok[i] = false
	_act_done[i] = false
	_act_flag[i] = false
	_clear_transition(i)


static func _spend(s: FighterCombatState, amount: float) -> void:
	StaminaSystem.spend(s, amount)


func _roll(chance: float) -> bool:
	var c := clampf(chance, GrappleData.CHANCE_MIN, GrappleData.CHANCE_MAX)
	last_chance = c
	var r := force_roll if force_roll >= 0.0 else _rng.randf()
	return r < c


func _dist() -> float:
	var ma: FighterMovement = _c[0].movement
	var mb: FighterMovement = _c[1].movement
	var dx := mb.x - ma.x
	var dz := mb.z - ma.z
	return sqrt(dx * dx + dz * dz)


func _emit(type: StringName, attacker: int, strike: StringName) -> CombatEvent:
	var idx := _events.size()
	if idx >= _pool.size():
		_pool.append(CombatEvent.new())
	var e := _pool[idx]
	e.type = type
	e.attacker = attacker
	e.strike = strike
	e.zone = &""
	e.damage = 0.0
	e.stamina_damage = 0.0
	e.counter = false
	e.on_downed = false
	e.position = Vector3(anchor_x, 0.0, anchor_z)
	_events.append(e)
	return e
