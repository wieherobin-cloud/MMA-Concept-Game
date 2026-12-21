class_name AIController
extends RefCounted
## Computer opponent (Phase 4). Pure simulation code: once per fixed step it reads both
## combatants and writes its own fighter's CombatCommands and MoveIntent, exactly like a
## player's input would. It never touches the opponent's state or the combat rules.
##
## - Perception: it sees what the opponent does (strikes, hurt, down) `reaction` seconds late
##   (ring buffer of snapshots), and misjudges distance by up to `range_error` m. Its own
##   state it knows exactly.
## - Decisions (every `think` s, randomised): stay outside at the style's distance, step in
##   and throw a weighted combination, step out again, or back off and cover up when hurt.
##   It goes for the finish when the opponent is rocked or doubled over.
## - Defence (every step): when it sees a strike start in range it blocks, steps back
##   (always tried for leg kicks, which cannot be blocked) or takes it, by the difficulty's
##   chances. After a blocked or missed strike it may counter.
## - Movement: keeps its distance, circles, and steers away from the fence.
## - Stamina: keeps a reserve and attacks less when tired.
##
## Deterministic: all randomness comes from its own seeded RandomNumberGenerator. No
## allocations per step.

const BUFFER := 48  # steps of perception history (0.8 s at 60 Hz)
const DT_NOMINAL := 1.0 / 60.0
## Distance kept from a fighter on the ground.
const DOWN_DISTANCE := 2.2
## Give up stepping in after this long.
const ENGAGE_TIMEOUT := 1.2
## Longest stretch spent backing off while hurt, and the pause before doing it again.
const DEFEND_MAX := 1.6
const DEFEND_COOLDOWN := 3.0
## Step in fast when further than this beyond the first strike's reach.
const BURST_GAP := 0.45
const FENCE_SOFT := 1.3

var archetype: StringName
var level: int
var style: Dictionary
var params: Dictionary

var _rng := RandomNumberGenerator.new()

# Perception ring buffer (opponent).
var _pel := PackedFloat32Array()
var _pstrike: Array[StringName] = []
var _pphase: Array[StringName] = []
var _pbody := PackedByteArray()
var _phurt := PackedByteArray()
var _head := -1
var _count := 0

# Decision state.
var state: StringName = &"outside"
var _state_time := 0.0
var _think_timer := 0.0
var _range_err := 0.0
var _circle_dir := 1.0
var _guard_posture := false
var _combo: Dictionary = {}
var _combo_index := 0
var _combo_len := 0
var _block_timer := 0.0
var _evade_timer := 0.0
var _seen_strike: StringName = &""
var _seen_elapsed := 0.0
var _seen_blocked := false
var _countered := false
## One single-strike combo per counter strike, built in configure() (no allocation later).
var _counter_combos: Array[Dictionary] = []
var _defend_cooldown := 0.0


func _init(p_archetype: StringName = &"striker", p_level: int = AIStyles.Level.NORMAL, seed: int = 1) -> void:
	_pel.resize(BUFFER)
	_pbody.resize(BUFFER)
	_phurt.resize(BUFFER)
	_pstrike.resize(BUFFER)
	_pphase.resize(BUFFER)
	configure(p_archetype, p_level)
	reset(seed)


func configure(p_archetype: StringName, p_level: int) -> void:
	archetype = p_archetype
	level = clampi(p_level, 0, AIStyles.LEVELS.size() - 1)
	style = AIStyles.STYLES[archetype]
	params = AIStyles.LEVELS[level]
	_counter_combos.clear()
	for c: StringName in style.counters:
		_counter_combos.append({ w = 1.0, s = [c], b = [false] })


func reset(seed: int) -> void:
	_rng.seed = seed
	_head = -1
	_count = 0
	state = &"outside"
	_state_time = 0.0
	_think_timer = 0.0
	_range_err = 0.0
	_circle_dir = 1.0
	_guard_posture = false
	_combo = {}
	_combo_index = 0
	_combo_len = 0
	_block_timer = 0.0
	_evade_timer = 0.0
	_seen_strike = &""
	_seen_elapsed = 0.0
	_seen_blocked = false
	_countered = false
	_defend_cooldown = 0.0


## One fixed step. `me` / `opp` are combatants (see ARCHITECTURE.md); writes me.commands and
## `intent` (world-space direction, |v| <= 1). `fight_over` stops all attacks.
func step(dt: float, me: Variant, opp: Variant, bounds: OctagonBounds, intent: MoveIntent, fight_over: bool) -> void:
	_record(opp)
	var cmd: CombatCommands = me.commands
	var s: FighterCombatState = me.combat
	var mv: FighterMovement = me.movement
	cmd.strike = &""
	cmd.block = false
	intent.set_to(0.0, 0.0, false)
	_state_time += dt
	_block_timer = maxf(0.0, _block_timer - dt)
	_evade_timer = maxf(0.0, _evade_timer - dt)
	_defend_cooldown = maxf(0.0, _defend_cooldown - dt)
	if fight_over or DamageSystem.is_down(s):
		_set_state(&"outside")
		_combo_len = 0
		return

	# Position it judges now (with an error); what the opponent does it sees late.
	var p := _perceived()
	var om: FighterMovement = opp.movement
	var dx := om.x - mv.x
	var dz := om.z - mv.z
	var true_d := sqrt(dx * dx + dz * dz)
	var d := true_d + _range_err
	var ux := dx / true_d if true_d > 1e-4 else sin(mv.yaw)
	var uz := dz / true_d if true_d > 1e-4 else cos(mv.yaw)
	# A knockdown is obvious: no perception delay for it.
	var opp_down := DamageSystem.is_down(opp.combat)
	var opp_hurt := _phurt[p] != 0

	_think_timer -= dt
	if _think_timer <= 0.0:
		_think_timer = float(params.think) * _rng.randf_range(0.7, 1.3)
		_think(me, s, d, opp_down, opp_hurt)

	_defend(s, p, d)

	# Offence (not while blocking or stepping out of a strike).
	if not opp_down and _block_timer <= 0.0 and _evade_timer <= 0.0:
		_attack(cmd, s, d)
	elif state == &"engage" or state == &"attack":
		_set_state(&"outside")
		_combo_len = 0

	# Guard: reacting to a strike, covering up, or walking in behind it.
	var striking := s.strike != &"" or s.queued != &""
	if not striking:
		if _block_timer > 0.0 or state == &"defend":
			cmd.block = true
		elif _guard_posture and d < 1.7 and state != &"attack":
			cmd.block = true

	_move(intent, me, mv, bounds, d, ux, uz, opp_down)


# ------------------------------------------------------------------------------
func _record(opp: Variant) -> void:
	_head = (_head + 1) % BUFFER
	_count = mini(_count + 1, BUFFER)
	var os: FighterCombatState = opp.combat
	_pstrike[_head] = os.strike
	_pphase[_head] = os.phase
	_pel[_head] = os.elapsed
	_pbody[_head] = 1 if os.level == &"body" else 0
	_phurt[_head] = 1 if (os.rocked or os.body_hurt > 0.0) else 0


func _perceived() -> int:
	var delay := mini(int(round(float(params.reaction) / DT_NOMINAL)), _count - 1)
	delay = clampi(delay, 0, BUFFER - 1)
	return (_head - delay + BUFFER) % BUFFER


func _set_state(st: StringName) -> void:
	if st != state:
		state = st
		_state_time = 0.0


func _think(me: Variant, s: FighterCombatState, d: float, opp_down: bool, opp_hurt: bool) -> void:
	var err: float = params.range_error
	_range_err = _rng.randf_range(-err, err)
	if _rng.randf() < 0.15:
		_circle_dir = -_circle_dir
	_guard_posture = _rng.randf() < float(params.guard_up) * float(style.guard_mul)
	if state == &"attack" or opp_down:
		return
	if state == &"engage" and _state_time > ENGAGE_TIMEOUT:
		_set_state(&"outside")
	if state == &"exit" and _state_time > _rng.randf_range(0.4, 0.9):
		_set_state(&"outside")

	# Hurt: back off and cover up for a while.
	var hurt := s.rocked or s.body_hurt > 0.0
	if state == &"defend":
		if (not hurt and _state_time > 0.8) or _state_time > DEFEND_MAX:
			_set_state(&"outside")
			_defend_cooldown = DEFEND_COOLDOWN
		return
	if hurt and _defend_cooldown <= 0.0 and _rng.randf() < float(params.retreat_hurt):
		_set_state(&"defend")
		_combo_len = 0
		return

	if state != &"outside":
		return
	# Attack now?
	var tired := s.stamina < float(style.stamina_reserve) + 10.0
	var chance := 0.32 * float(params.aggression) * float(style.aggression)
	var finishing := opp_hurt and _rng.randf() < float(params.finish)
	if finishing:
		chance = 0.95
	elif tired:
		chance *= 0.35
	if s.stamina < float(style.stamina_reserve) and not finishing:
		return
	if _rng.randf() >= chance:
		return
	_pick_combo(style.finishers if finishing else style.combos)
	_set_state(&"engage")


func _pick_combo(list: Array) -> void:
	var total := 0.0
	for c: Dictionary in list:
		total += float(c.w)
	var r := _rng.randf() * total
	_combo = list[list.size() - 1]
	for c: Dictionary in list:
		r -= float(c.w)
		if r <= 0.0:
			_combo = c
			break
	_combo_index = 0
	_combo_len = mini((_combo.s as Array).size(), int(params.max_combo))


func _combo_strike(i: int) -> StringName:
	return (_combo.s as Array)[i]


func _combo_body(i: int) -> bool:
	return (_combo.b as Array)[i]


func _attack(cmd: CombatCommands, s: FighterCombatState, d: float) -> void:
	if DamageSystem.incapacitated(s):
		if state == &"engage" or state == &"attack":
			_set_state(&"outside")
			_combo_len = 0
		return
	if state == &"engage":
		var id := _combo_strike(0)
		var body := _combo_body(0)
		if s.strike == &"" and s.queued == &"" and d <= AIStyles.reach(id, body) - 0.06:
			_throw(cmd, id, body)
			_combo_index = 1
			_set_state(&"attack")
	elif state == &"attack":
		# Only when the strike starts right away (a buffered one could expire unseen).
		var free := s.strike == &"" or StrikeSystem.can_start_queued(s)
		if not free or s.queued != &"":
			return
		if _combo_index >= _combo_len:
			if s.strike == &"":
				_combo_len = 0
				_set_state(&"outside" if style.pressure else &"exit")
			return
		var id2 := _combo_strike(_combo_index)
		var body2 := _combo_body(_combo_index)
		if d <= AIStyles.reach(id2, body2) + 0.05:
			_throw(cmd, id2, body2)
			_combo_index += 1
		elif s.strike == &"":
			_combo_len = 0
			_set_state(&"exit")


func _throw(cmd: CombatCommands, id: StringName, body: bool) -> void:
	cmd.strike = id
	cmd.body_level = body


## React to the opponent's strikes as it perceives them.
func _defend(s: FighterCombatState, p: int, d: float) -> void:
	var st := _pstrike[p]
	var el := _pel[p]
	if st == &"":
		# A strike just ended: counter if it was blocked or missed in range.
		if _seen_strike != &"" and not _countered and (_seen_blocked or d < 1.3):
			_countered = true
			# The strike is over: stop covering up / stepping out.
			_block_timer = 0.0
			_evade_timer = 0.0
			if s.strike == &"" and state != &"defend" and not DamageSystem.incapacitated(s) \
					and _rng.randf() < float(params.counter):
				var k := _rng.randi() % _counter_combos.size()
				var c: StringName = (style.counters as Array)[k]
				if d <= AIStyles.reach(c, false):
					_combo = _counter_combos[k]
					_combo_index = 0
					_combo_len = 1
					_set_state(&"engage")
		_seen_strike = &""
		return
	var is_new := st != _seen_strike or el < _seen_elapsed
	_seen_elapsed = el
	if not is_new:
		return
	_seen_strike = st
	_seen_blocked = false
	_countered = false
	var body := _pbody[p] != 0
	if d > AIStyles.reach(st, body) + 0.3 or s.strike != &"" or DamageSystem.incapacitated(s):
		return
	var def: Dictionary = StrikeData.STRIKES[st]
	var r := _rng.randf()
	var block_p := float(params.block) * float(style.block_mul)
	var evade_p := float(params.evade) * float(style.evade_mul)
	if st == &"leg_kick":
		block_p = 0.0  # cannot be blocked: step out instead
		evade_p = minf(1.0, evade_p * 1.5)
	var remaining := (float(def.startup) + float(def.active)) * 1.1 - el
	if r < block_p:
		_block_timer = maxf(_block_timer, remaining + 0.15)
		_seen_blocked = true
		_abort_attack()
	elif r < block_p + evade_p:
		_evade_timer = clampf(remaining + 0.1, 0.2, 0.5)
		_abort_attack()


func _abort_attack() -> void:
	if state == &"engage" or (state == &"attack" and _combo_index == 0):
		_set_state(&"outside")
		_combo_len = 0


func _move(intent: MoveIntent, me: Variant, mv: FighterMovement, bounds: OctagonBounds, d: float,
		ux: float, uz: float, opp_down: bool) -> void:
	var desired: float = style.outside
	var lateral := float(style.circle) * 0.6
	var fast := false
	if opp_down:
		desired = DOWN_DISTANCE
		lateral = 0.3
	elif state == &"engage":
		var first_reach := AIStyles.reach(_combo_strike(0), _combo_body(0))
		desired = first_reach - 0.15
		lateral = float(style.circle) * 0.15
		fast = d > first_reach + BURST_GAP
	elif state == &"attack":
		var i := mini(_combo_index, _combo_len - 1)
		desired = AIStyles.reach(_combo_strike(i), _combo_body(i)) - 0.12 if _combo_len > 0 else 1.0
		lateral = 0.0
	elif state == &"exit":
		desired = float(style.outside) + 0.3
		lateral = float(style.circle) * 0.8
	elif state == &"defend":
		desired = float(style.outside) + 0.4
		lateral = 0.7
	var radial := clampf((d - desired) * 2.5, -1.0, 1.0)
	if _evade_timer > 0.0:
		radial = -1.0
		lateral *= 0.5
	# Circle to the side; near the fence pick the side that leads back to the centre.
	var px := -uz
	var pz := ux
	var fence := bounds.distance_to_fence(mv.x, mv.z)
	if fence < FENCE_SOFT:
		var toward_centre := -(px * mv.x + pz * mv.z)
		_circle_dir = 1.0 if toward_centre >= 0.0 else -1.0
		if radial < 0.0:
			lateral = maxf(lateral, -radial)  # backing up into the fence: circle out instead
	var ix := ux * radial + px * lateral * _circle_dir
	var iz := uz * radial + pz * lateral * _circle_dir
	if fence < FENCE_SOFT:
		var r := sqrt(mv.x * mv.x + mv.z * mv.z)
		if r > 1e-3:
			var k := (FENCE_SOFT - fence) / FENCE_SOFT * 0.8
			ix -= mv.x / r * k
			iz -= mv.z / r * k
	var len := sqrt(ix * ix + iz * iz)
	if len > 1.0:
		ix /= len
		iz /= len
	intent.set_to(ix, iz, fast)
