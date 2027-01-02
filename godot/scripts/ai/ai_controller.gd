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
## - Grappling (Phase 5, docs/phase5_grappling.md section 8): it writes commands.grapple
##   (&"clinch" / &"takedown" / &"advance", one-step edges) like a player. It reads the grapple
##   state from the per-fighter view FighterCombatState.g_* (written by GrappleSystem every
##   step), so it needs no reference to the CombatSystem. Standing: it plans a shoot or a
##   clinch by style (on its own, behind a combination, after eating a hit), dives on a
##   downed opponent, and sprawls on a shoot or a trip it sees in time (perception delay,
##   chance by level). In the clinch / on the ground it decides every `ground_think` s:
##   break, trip, knees, advance, ground and pound, escape, get up, sweep, choke. It blocks the
##   opponent's transitions in the direction it sees (late, by the level's `deny` chance), uses
##   the counter window after a timed block, goes to the side the opponent does not block and
##   may plan a follow-up of its own transition. While choked it holds block and fights the
##   hands at the level's press rate. While an action of its own runs it sends nothing but
##   that follow-up.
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
## Phase 5: perceived distances at which a planned shoot / clinch / dive is started, the
## distance it walks to for them, and how long a plan is kept before it gives up.
const SHOOT_GO := 1.45
const SHOOT_DESIRED := 1.2
const CLINCH_GO := 0.88
const CLINCH_DESIRED := 0.65
## A style that looks for the clinch breaks it this much less often while it is not pinned.
const HOLD_ON := 0.1
## An opponent this near the fence (m) is tied up more often, by the style's wish for the cage.
const FENCE_NEAR := 1.6
const FENCE_CLINCH := 3.0
const DIVE_GO := 1.85
const DIVE_DESIRED := 1.2
## Share of the wish to grab the neck of a shooter while his shot still comes in.
const NECK_EARLY_MUL := 0.4
const PLAN_TIMEOUT := 1.3
## An announced shoot (level `tell`) ducks this long before it starts.
const TELL_DUCK := 0.3
const DIVE_PLAN_TIMEOUT := 2.5
## Rhythm: every TEMPO_MIN..MAX s it changes how busy it is (attack chance x TEMPO_SLOW..FAST), so
## that it does not throw in the same beat all fight.
const TEMPO_MIN := 3.0
const TEMPO_MAX := 8.0
const TEMPO_SLOW := 0.3
const TEMPO_FAST := 1.3
## An opponent who has not struck for QUIET_AFTER s is attacked more, up to x QUIET_ATTACK after
## twice that time: whoever only waits is not left in peace.
const QUIET_AFTER := 4.0
const QUIET_ATTACK := 2.5
## From this stamina down to its reserve it attacks less and less, to TIRED_ATTACK of the time.
const BREATHER := 85.0
const TIRED_ATTACK := 0.1
## With an empty head bar: added to the chance to keep the guard up / taken off the attack chance
## (x the level's retreat_hurt).
const WORN_GUARD := 0.5
const WORN_ATTACK := 0.4
## Added to the same chance (x the level's `read`) against an opponent who keeps throwing the same
## strikes at its head: too fast to react to, so it expects them.
const EXPECT_GUARD := 0.6
## Out of breath (below its reserve) it keeps this much more distance (m) with its hands down, which
## brings the breath back quickest, until it has BREATH_BACK stamina more than the reserve. Whoever
## walks it down meanwhile (closer than CORNERED m) still gets an answer now and then.
const BREATH_DISTANCE := 0.8
const BREATH_BACK := 20.0
const CORNERED := 1.35
const CORNERED_ATTACK := 0.5
const CORNERED_STAMINA := 10.0
## Below this share of the level's `short_from` it throws single strikes instead of pairs.
const SINGLE_FROM := 0.6
## Going for the finish it runs in from this far (m) beyond the first strike's reach.
const FINISH_GAP := 0.1
## Stamina kept back on the ground (x the style's stamina_reserve).
const GROUND_RESERVE_MUL := 1.0
## On the ground it acts less often the closer its stamina is to the reserve: action weights
## x clamp((stamina - reserve) / FRESH_RANGE, 0, 1) (the idle weight stays), so it rests.
const FRESH_RANGE := 25.0
## Chance to cover up against a clinch strike it has read completely (x the level's `read`).
const REPEAT_BLOCK := 0.85
## Leg attack at the fence: stamina it takes, and how readily it uses a strike of the man on the fence.
const LEGS_NEED := GrappleData.ACTION_COST + GrappleData.LEGS_COST
const LEGS_OPENING := 0.4
## Close to the fence it puts off the trip by this share (x ground_iq) and pushes on.
const NEARLY_THERE := 0.8
## Share of its transition after which it presses a planned follow-up.
const CHAIN_AT := 0.6
## Blocks a transition less often while hurt / while covering up from strikes.
const DENY_HURT_MUL := 0.6
const DENY_COVER_MUL := 0.55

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
var _pguard := PackedByteArray()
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
## Planned head movement and the seconds until it starts.
var _slip_kind: StringName = &""
var _slip_delay := 0.0
## The current counter window was already judged.
var _window_seen := false
var _seen_strike: StringName = &""
var _seen_elapsed := 0.0
var _seen_blocked := false
var _countered := false
## One single-strike combo per counter strike, built in configure() (no allocation later).
var _counter_combos: Array[Dictionary] = []
var _defend_cooldown := 0.0
## Rhythm: attack chance multiplier and seconds until it changes.
var _tempo := 1.0
var _tempo_left := 0.0
## Seconds since it last saw the opponent strike.
var _quiet := 0.0
## The combination under way goes for the finish of a hurt opponent.
var _finishing := false
## Getting its breath back.
var _breathing := false

# Phase 5 grappling.
## Opponent's grapple action and its time, perceived late (same ring buffer as strikes).
var _pgact: Array[StringName] = []
var _pgtime := PackedFloat32Array()
## The position duel: direction of the opponent's transition and of his block, seen late.
var _pgdir: Array[StringName] = []
var _pgdeny: Array[StringName] = []
## Direction it blocks, time of the transition it already judged (-1 none), the counter window
## already judged, and a planned follow-up of its own transition.
var _deny_dir: StringName = &""
var _judged_time := -1.0
var _counter_judged := false
var _punish_judged := false
var _chain := false
## Planned standing grapple entry: &"" / &"shoot" / &"clinch" / &"dive".
var grapple_plan: StringName = &""
## Announced shoot (level `tell`): seconds left, 0 = none.
var tell_left := 0.0
## Seconds since the fight started / in the current grapple.
var _fight_time := 0.0
var _grapple_time := 0.0
var _plan_time := 0.0
var _g_think := 0.0
var _g_block_timer := 0.0
var _g_cover := false
## Pushes in the clinch until its next decision.
var _g_pushes := false
## Key of its last strike in the clinch.
var _clinch_last: StringName = &""
## Leg attacks at the fence in this clinch, and whether it judged the strike it sees as an opening for one.
var _legs_tries := 0
var _legs_judged := false
var _opp_fence := INF
## A perceived shoot / trip already judged (sprawl or not).
var _seen_stuffed := false
var _seen_takedown := false
var _seen_gact: StringName = &""
var _seen_gtime := 0.0
var _dive_rolled := false
## After a knockdown, on either side of it.
var mat := AIFollowUp.new()
## Choice by situation and fight memory.
var mind := AIMind.new()
var _mind_time := 0.0
var _prev_hit_age := 0.0
var _press_timer := 0.0
var _choke_cd := 0.0
var _prev_choke := 0.0
var _sub_judged := false
var _sub_guard := false
var _was_grappling := false
## The opponent started a grapple strike this step (as perceived).
var _g_strike_seen := false


func _init(p_archetype: StringName = &"striker", p_level: int = AIStyles.Level.NORMAL, seed: int = 1) -> void:
	_pel.resize(BUFFER)
	_pbody.resize(BUFFER)
	_phurt.resize(BUFFER)
	_pguard.resize(BUFFER)
	_pstrike.resize(BUFFER)
	_pphase.resize(BUFFER)
	_pgact.resize(BUFFER)
	_pgtime.resize(BUFFER)
	_pgdir.resize(BUFFER)
	_pgdeny.resize(BUFFER)
	configure(p_archetype, p_level)
	reset(seed)


func configure(p_archetype: StringName, p_level: int) -> void:
	archetype = p_archetype
	level = clampi(p_level, 0, AIStyles.LEVELS.size() - 1)
	style = AIStyles.STYLES[archetype]
	params = AIStyles.LEVELS[level]
	mind.configure(style)
	_counter_combos.clear()
	for c: StringName in style.counters:
		_counter_combos.append({ w = 1.0, s = [c], b = [false] })


## The next round: like a new fight, but it remembers this one (the break lets some of it fade).
func next_round(seed: int) -> void:
	_new_round(seed)
	mind.new_round()
	mind.fade(FightManager.BREAK_SECONDS)


func reset(seed: int) -> void:
	_new_round(seed)
	mind.reset()


func _new_round(seed: int) -> void:
	_mind_time = 0.0
	tell_left = 0.0
	_fight_time = 0.0
	_grapple_time = 0.0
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
	_slip_kind = &""
	_slip_delay = 0.0
	_window_seen = false
	_seen_strike = &""
	_seen_elapsed = 0.0
	_seen_blocked = false
	_countered = false
	_defend_cooldown = 0.0
	_tempo = 1.0
	_tempo_left = 0.0
	_quiet = 0.0
	_finishing = false
	_breathing = false
	grapple_plan = &""
	_plan_time = 0.0
	_g_think = 0.0
	_g_block_timer = 0.0
	_g_cover = false
	_seen_takedown = false
	_seen_stuffed = false
	_seen_gact = &""
	_seen_gtime = 0.0
	_dive_rolled = false
	mat.reset()
	_prev_hit_age = 0.0
	_press_timer = 0.0
	_choke_cd = 0.0
	_prev_choke = 0.0
	_sub_judged = false
	_sub_guard = false
	_was_grappling = false
	_g_pushes = false
	_opp_fence = INF
	_deny_dir = &""
	_judged_time = -1.0
	_counter_judged = false
	_punish_judged = false
	_chain = false


## One fixed step. `me` / `opp` are combatants (see ARCHITECTURE.md); writes me.commands and
## `intent` (world-space direction, |v| <= 1). `fight_over` stops all attacks.
func step(dt: float, me: Variant, opp: Variant, bounds: OctagonBounds, intent: MoveIntent, fight_over: bool) -> void:
	_record(opp)
	var cmd: CombatCommands = me.commands
	var s: FighterCombatState = me.combat
	var mv: FighterMovement = me.movement
	cmd.strike = &""
	cmd.block = false
	cmd.grapple = &""
	cmd.grapple_dir = &""
	cmd.grapple_pace = params.pace
	cmd.deny = &""
	cmd.push = Vector2.ZERO
	cmd.evade = &""
	cmd.evade_grapple = &""
	intent.set_to(0.0, 0.0, false)
	_state_time += dt
	_fight_time += dt
	_block_timer = maxf(0.0, _block_timer - dt)
	_evade_timer = maxf(0.0, _evade_timer - dt)
	_defend_cooldown = maxf(0.0, _defend_cooldown - dt)
	_g_block_timer = maxf(0.0, _g_block_timer - dt)
	_choke_cd = maxf(0.0, _choke_cd - dt)
	if not fight_over:
		mind.step(s)
		_mind_time += dt
		if _mind_time >= 1.0:
			_mind_time -= 1.0
			mind.fade(1.0)
	if fight_over or DamageSystem.is_down(s) or s.g_state != &"":
		tell_left = 0.0
	if fight_over or DamageSystem.is_down(s):
		_set_state(&"outside")
		_combo_len = 0
		grapple_plan = &""
		if not fight_over:
			mat.defend(dt, cmd, s, opp.combat, Vector2(opp.movement.x - mv.x, opp.movement.z - mv.z).length(),
					params.reaction, level, _rng)
		return
	if s.g_state != &"":
		if not _was_grappling:
			_enter_grapple_mode()
		_grapple_step(dt, me, opp, bounds, intent, cmd, s)
		return
	if _was_grappling:
		_was_grappling = false
		_seen_strike = &""
		_seen_takedown = false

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
	_opp_fence = bounds.distance_to_fence(om.x, om.z)

	_quiet = 0.0 if _pstrike[p] != &"" else _quiet + dt
	_tempo_left -= dt
	if _tempo_left <= 0.0:
		_tempo_left = _rng.randf_range(TEMPO_MIN, TEMPO_MAX)
		_tempo = _rng.randf_range(TEMPO_SLOW, TEMPO_FAST)
	_think_timer -= dt
	if _think_timer <= 0.0:
		_think_timer = float(params.think) * _rng.randf_range(0.7, 1.3)
		mind.look(me, opp, bounds.distance_to_fence(mv.x, mv.z), _opp_fence, _pguard[p] != 0)
		_think(me, s, d, opp_down, opp_hurt)

	_defend(s, p, d, opp.combat)
	_counter_window(s, d)
	if _slip_kind != &"":
		_slip_delay -= dt
		if _slip_delay <= 0.0:
			cmd.evade = _slip_kind
			_slip_kind = &""
	_free_grapple(dt, cmd, opp, s, p, d, opp_down)
	mat.attack(dt, cmd, s, opp.combat, d, opp_down, grapple_plan == &"dive" or cmd.grapple != &"", _winded(s), level, _rng)

	# Offence (not while blocking or stepping out of a strike, nor while busy with a grapple
	# action or plan).
	if not opp_down and _block_timer <= 0.0 and _evade_timer <= 0.0 and grapple_plan == &"" \
			and not _g_busy(s) and cmd.grapple == &"":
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
		elif grapple_plan == &"clinch" and d < 1.7:
			cmd.block = true  # walk into the clinch behind a high guard

	_move(intent, me, mv, bounds, d, ux, uz, opp_down)


# ------------------------------------------------------------------------------
func _record(opp: Variant) -> void:
	_head = (_head + 1) % BUFFER
	_count = mini(_count + 1, BUFFER)
	var os: FighterCombatState = opp.combat
	_pstrike[_head] = os.strike
	_pphase[_head] = os.phase
	_pgact[_head] = os.g_action
	_pgtime[_head] = os.g_action_time
	_pgdir[_head] = os.g_dir
	_pgdeny[_head] = os.g_deny
	_pel[_head] = os.elapsed
	_pbody[_head] = 1 if os.level == &"body" else 0
	_pguard[_head] = 1 if os.guard > 0.5 else 0
	_phurt[_head] = 1 if (os.rocked or os.body_hurt > 0.0 or os.stun > 0.0) else 0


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
	# The more its head has taken, the more it hides behind its guard and picks its moments.
	var worn := (1.0 - float(me.health.head) / FighterAttributes.MAX_HEALTH) * float(params.retreat_hurt)
	_guard_posture = _rng.randf() < float(params.guard_up) * float(style.guard_mul) + WORN_GUARD * worn \
			+ EXPECT_GUARD * float(params.read) * mind.head_habit()
	if s.stamina < _reserve():
		_breathing = true
	elif s.stamina >= minf(_reserve() + BREATH_BACK, 0.9 * s.max_stamina):
		_breathing = false
	if _breathing:
		_guard_posture = false
	if state == &"attack" or opp_down or grapple_plan != &"":
		return
	if state == &"engage" and _state_time > ENGAGE_TIMEOUT:
		_set_state(&"outside")
	if state == &"exit" and _state_time > _rng.randf_range(0.4, 0.9):
		_set_state(&"outside")

	# Hurt: back off and cover up for a while.
	var hurt := s.rocked or s.body_hurt > 0.0 or s.stun > 0.0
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
	var reserve := _reserve()
	var chance := 0.32 * float(params.aggression) * _style_aggression() * _tempo * (1.0 - WORN_ATTACK * worn)
	chance *= lerpf(1.0, QUIET_ATTACK, clampf(_quiet / QUIET_AFTER - 1.0, 0.0, 1.0))
	chance *= lerpf(TIRED_ATTACK, 1.0, clampf((s.stamina - reserve) / (BREATHER - reserve), 0.0, 1.0))
	var finishing := opp_hurt and _rng.randf() < float(params.finish)
	if finishing:
		chance = 0.95
	elif _breathing:
		if d > CORNERED or s.stamina < CORNERED_STAMINA:
			return
		chance = CORNERED_ATTACK * float(params.aggression)
	if _roll_grapple_plan(s, d, opp_hurt):
		return
	if _rng.randf() >= chance:
		return
	_pick_combo(finishing, s.stamina)
	_set_state(&"engage")


## Weighted by the style, the moment and what it remembers (AIMind).
func _pick_combo(finishing: bool, stamina: float) -> void:
	var list: Array = style.finishers if finishing else style.combos
	var total := 0.0
	for i in list.size():
		total += mind.weight(list[i], i, finishing, params.wits)
	var r := _rng.randf() * total
	var pick := list.size() - 1
	for i in list.size():
		r -= mind.weight(list[i], i, finishing, params.wits)
		if r <= 0.0:
			pick = i
			break
	_combo = list[pick]
	mind.used(pick, finishing)
	_finishing = finishing
	_combo_index = 0
	_combo_len = mini((_combo.s as Array).size(), int(params.max_combo))
	# Saves its breath before it runs out: two strikes, then single ones.
	if stamina < float(params.short_from) and not finishing:
		_combo_len = mini(_combo_len, 2 if stamina > SINGLE_FROM * float(params.short_from) else 1)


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
				if _finishing and _phurt[_perceived()] != 0:
					# Still hurt: no step back, the next one follows at once.
					_set_state(&"outside")
					_think_timer = 0.0
				else:
					_set_state(&"outside" if style.pressure else &"exit")
				_shoot_behind_combo(s, d)
				_combo_len = 0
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


## Chance (x read) to attack into a strike it has read instead of defending.
const READ_ATTACK := 0.45


## Below its reserve it starts nothing new and gets its breath back, also when there is a chance to
## answer: swinging with an empty tank would keep it empty. A combination under way is finished.
func _winded(s: FighterCombatState) -> bool:
	return s.stamina < _reserve()


## Chance to answer a blocked or missed strike, by level and style.
func _counter_chance() -> float:
	return float(params.counter) * (float(style.counter_hard) if level == AIStyles.Level.HARD else 1.0)


## Made a strike miss: answer inside the counter window.
func _counter_window(s: FighterCombatState, d: float) -> void:
	if s.counter_window <= 0.0:
		_window_seen = false
		return
	if _window_seen:
		return
	_window_seen = true
	if _rng.randf() >= maxf(_counter_chance(), float(params.read) * 0.7) or _winded(s):
		return
	var k := _rng.randi() % _counter_combos.size()
	if d > AIStyles.reach((style.counters as Array)[k], false):
		return
	_block_timer = 0.0
	_evade_timer = 0.0
	_combo = _counter_combos[k]
	_combo_index = 0
	_combo_len = 1
	_set_state(&"engage")


## React to the opponent's strikes as it perceives them.
func _defend(s: FighterCombatState, p: int, d: float, os: FighterCombatState) -> void:
	var st := _pstrike[p]
	var el := _pel[p]
	if st == &"":
		# A strike just ended: counter if it was blocked or missed in range.
		if _seen_strike != &"" and not _countered and (_seen_blocked or d < 1.3):
			_countered = true
			# The strike is over: stop covering up / stepping out.
			_block_timer = 0.0
			_evade_timer = 0.0
			if s.strike == &"" and state != &"defend" and not DamageSystem.incapacitated(s) and not _winded(s) \
					and _rng.randf() < maxf(_counter_chance(), 0.0 if os.repeat_count <= StrikeSystem.REPEAT_FREE else float(params.read) * 0.8):
				var k := _rng.randi() % _counter_combos.size()
				var c: StringName = (style.counters as Array)[k]
				if d <= AIStyles.reach(c, false):
					_combo = _counter_combos[k]
					_combo_index = 0
					_combo_len = 1
					_finishing = false
					_set_state(&"engage")
		_seen_strike = &""
		return
	var is_new := st != _seen_strike or el < _seen_elapsed
	_seen_elapsed = el
	if not is_new:
		return
	_seen_strike = st
	mind.saw(st)
	_seen_blocked = false
	_countered = false
	var body := _pbody[p] != 0
	if d > AIStyles.reach(st, body) + 0.3 or s.strike != &"" or DamageSystem.incapacitated(s):
		return
	var def: Dictionary = StrikeData.STRIKES[st]
	var r := _rng.randf()
	var block_p := float(params.block) * float(style.block_mul)
	var evade_p := float(params.evade) * float(style.evade_mul)
	# A strike repeated over and over is read, not only reacted to.
	# The same goes for one it has seen often lately, whatever came in between; only it does not know
	# then that it comes next, so it defends and does not try to beat him to it.
	var again := clampf((os.repeat_count - StrikeSystem.REPEAT_FREE) / 3.0, 0.0, 1.0) if os.repeat_id == st else 0.0
	var habit := maxf(again, mind.habit(st))
	var read := float(params.read) * habit
	if again > 0.5 and _rng.randf() < read * READ_ATTACK and not _winded(s):
		# Read it completely: does not cover up but beats him to it.
		if state == &"outside":
			_pick_combo(false, s.stamina)
			_set_state(&"engage")
		return
	block_p = lerpf(block_p, 0.5, read)
	evade_p = lerpf(evade_p, 0.5, read)
	if st == &"leg_kick":
		block_p = 0.0  # cannot be blocked: step out instead
		evade_p = minf(1.0, evade_p * 1.5)
	var remaining := (float(def.startup) + float(def.active)) * 1.1 - el
	if r < block_p:
		_block_timer = maxf(_block_timer, remaining + 0.15)
		_seen_blocked = true
		_abort_attack()
	elif r < block_p + evade_p and not body and def.zone == &"head" and not _winded(s) \
			and _rng.randf() < maxf(float(params.slip), read):
		# Head movement: off the line just before the strike arrives. What it sees is
		# `reaction` old, so against a fast punch this is late and only meets the next one.
		_slip_kind = _slip_for(def)
		_slip_delay = maxf(0.0, float(def.startup) - el - float(params.reaction) - EvadeSystem.RAMP_IN) if habit == 0.0 else 0.0
		_abort_attack()
	elif r < block_p + evade_p:
		_evade_timer = clampf(remaining + 0.1, 0.2, 0.5)
		_abort_attack()


func _slip_for(def: Dictionary) -> StringName:
	if def.path == &"hook" or def.path == &"elbow" or def.kind == &"kick":
		return &"duck"
	if def.path == &"uppercut":
		return &"lean"
	return &"slip_l" if _rng.randf() < 0.5 else &"slip_r"


func _abort_attack() -> void:
	if state == &"engage" or (state == &"attack" and _combo_index == 0):
		_set_state(&"outside")
		_combo_len = 0


## Attack frequency of the style. Hard waits more, and not every style can afford that; on Easy hardly
## anybody defends himself, so there the striker holds back.
func _style_aggression() -> float:
	match level:
		AIStyles.Level.EASY: return style.aggression_easy
		AIStyles.Level.HARD: return style.aggression_hard
	return style.aggression


## How often it looks for a takedown or a clinch: more against somebody who only boxes the same way
## (level's `exploit`).
func _grapple_wish() -> float:
	return float(params.grapple) * (float(style.grapple_hard) if level == AIStyles.Level.HARD else 1.0) \
			* (1.0 + float(params.exploit) * mind.head_habit())


## Stamina it keeps back standing up.
func _reserve() -> float:
	return float(style.stamina_reserve) + float(params.reserve_up)


## Distance it keeps while not attacking.
func _outside() -> float:
	return minf(float(style.outside_hard if level == AIStyles.Level.HARD else style.outside), float(params.stand_off))


func _move(intent: MoveIntent, me: Variant, mv: FighterMovement, bounds: OctagonBounds, d: float,
		ux: float, uz: float, opp_down: bool) -> void:
	var desired := _outside()
	var lateral := float(style.circle) * 0.6
	var fast := false
	if grapple_plan == &"dive":
		desired = DIVE_DESIRED
		lateral = 0.0
		fast = d > DIVE_GO + 0.3
	elif opp_down:
		desired = AIFollowUp.NEAR if mat.active else DOWN_DISTANCE
		lateral = 0.0 if mat.active else 0.3
	elif grapple_plan == &"shoot":
		desired = SHOOT_DESIRED
		lateral = float(style.circle) * 0.15
		fast = d > SHOOT_GO + BURST_GAP
	elif grapple_plan == &"clinch" or _reaching(me.combat):
		desired = CLINCH_DESIRED  # also while the arms are out, or it backs off from its own grip
		lateral = 0.0
		fast = d > CLINCH_GO + BURST_GAP
	elif state == &"engage":
		var first_reach := AIStyles.reach(_combo_strike(0), _combo_body(0))
		desired = first_reach - 0.15
		lateral = float(style.circle) * 0.15
		fast = d > first_reach + (FINISH_GAP if _finishing else BURST_GAP)
	elif state == &"attack":
		var i := mini(_combo_index, _combo_len - 1)
		desired = AIStyles.reach(_combo_strike(i), _combo_body(i)) - 0.12 if _combo_len > 0 else 1.0
		lateral = 0.0
	elif state == &"exit":
		desired = _outside() + 0.3
		lateral = float(style.circle) * 0.8
	elif state == &"defend":
		desired = _outside() + 0.4
		lateral = 0.7
	if _breathing and state == &"outside" and grapple_plan == &"" and not opp_down:
		desired += BREATH_DISTANCE
		lateral = maxf(lateral, 0.5)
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


# ------------------------------------------------------------------------------
# Phase 5: grappling

## Own grapple action still running (a finished one stays visible for one step).
static func _g_busy(s: FighterCombatState) -> bool:
	return s.g_action != &"" and (s.g_action_len <= 0.0 or s.g_action_time < s.g_action_len - 1e-6)


## Its arms are out for the clinch.
static func _reaching(s: FighterCombatState) -> bool:
	return s.g_action == &"clinch_reach" and _g_busy(s)


## The opponent's shoot / trip is still running, so a sprawl press now still counts.
static func _running(os: FighterCombatState, id: StringName) -> bool:
	return os.g_action == id and os.g_action_time < os.g_action_len - 1e-6


func _set_plan(p: StringName) -> void:
	grapple_plan = p
	_plan_time = 0.0
	_set_state(&"outside")
	_combo_len = 0


func _ground_interval() -> float:
	return float(params.ground_think) * _rng.randf_range(0.7, 1.3)


func _enter_grapple_mode() -> void:
	_clinch_last = &""
	_legs_tries = 0
	_legs_judged = false
	_was_grappling = true
	_g_pushes = false
	_grapple_time = 0.0
	_set_state(&"outside")
	_combo_len = 0
	grapple_plan = &""
	_block_timer = 0.0
	_evade_timer = 0.0
	_g_block_timer = 0.0
	_g_cover = false
	_seen_takedown = false
	_seen_gact = &""
	_deny_dir = &""
	_judged_time = -1.0
	_counter_judged = false
	_chain = false
	_press_timer = float(params.reaction) * 0.5
	_g_think = _ground_interval()


## Shoot / clinch decision while outside (called from _think). Rates are per second.
func _roll_grapple_plan(s: FighterCombatState, d: float, opp_hurt: bool) -> bool:
	if _fight_time < float(params.grapple_delay):
		return false
	var interval: float = params.think
	var g := _grapple_wish() * (2.0 if opp_hurt else 1.0)
	var reserve: float = style.stamina_reserve
	var shoot_rate: float = style.shoot_rate
	if shoot_rate > 0.0 and d < SHOOT_GO + 0.8 and s.stamina >= reserve + GrappleData.SHOOT_COST \
			and _rng.randf() < shoot_rate * g * interval:
		_set_plan(&"shoot")
		return true
	var clinch_rate: float = style.clinch_rate
	if _opp_fence < FENCE_NEAR:
		clinch_rate *= 1.0 + FENCE_CLINCH * float(style.clinch.cage)  # already half way there
	if clinch_rate > 0.0 and d < SHOOT_GO + 0.8 and s.stamina >= reserve + GrappleData.CLINCH_COST \
			and _rng.randf() < clinch_rate * g * interval:
		_set_plan(&"clinch")
		return true
	return false


## Shoot right behind a combination (mainly behind a jab).
func _shoot_behind_combo(s: FighterCombatState, d: float) -> void:
	var follow: float = style.shoot_follow
	if _fight_time < float(params.grapple_delay) or follow <= 0.0 or _combo_len <= 0 or d > SHOOT_GO + 0.3:
		return
	if s.stamina < float(style.stamina_reserve) + GrappleData.SHOOT_COST:
		return
	var has_jab := false
	for k in _combo_len:
		if _combo_strike(k) == &"jab":
			has_jab = true
	if _rng.randf() < follow * _grapple_wish() * (1.0 if has_jab else 0.5):
		_set_plan(&"shoot")


## Standing guillotine against a shot, as often as the style and the level like it.
func _takes_neck(cmd: CombatCommands, s: FighterCombatState, d: float, busy: bool, mul: float) -> bool:
	if busy or DamageSystem.incapacitated(s) or d > GrappleData.NECK_RANGE or _choke_cd > 0.0 \
			or s.stamina < float(style.stamina_reserve) + GrappleData.NECK_COST:
		return false
	var chance := float(style.bottom.neck) * float(params.finish) * mul
	if chance <= 0.0 or _rng.randf() >= chance:
		return false
	cmd.grapple = &"advance"
	cmd.strike = &""
	grapple_plan = &""
	_set_state(&"outside")
	_combo_len = 0
	return true


## Standing grapple logic: sprawl, plans (shoot after a hit, dive), and starting a plan.
func _free_grapple(dt: float, cmd: CombatCommands, opp: Variant, s: FighterCombatState, p: int,
		d: float, opp_down: bool) -> void:
	var os: FighterCombatState = opp.combat
	var busy := _g_busy(s)
	# Sprawl on a shoot it sees (late, by the perception delay) while it still runs.
	mind.saw_shoot(_pgact[p] == &"shoot")
	if _pgact[p] == &"shoot":
		if not _seen_takedown:
			_seen_takedown = true
			var chance := lerpf(float(params.sprawl) * float(style.sprawl_mul), 1.0,
					0.6 * float(params.read) * mind.shoot_habit())
			if _rng.randf() < chance and _running(os, &"shoot") and not busy \
					and not DamageSystem.incapacitated(s):
				cmd.grapple = &"takedown"
				cmd.strike = &""
				grapple_plan = &""
				_set_state(&"outside")
				_combo_len = 0
				return
			# Too late to sprawl: goes for the neck.
			if _running(os, &"shoot") and _takes_neck(cmd, s, d, busy, NECK_EARLY_MUL):
				return
	else:
		_seen_takedown = false
	if _pgact[p] == &"stuffed":
		if not _seen_stuffed and not busy:
			_seen_stuffed = true
			if _running(os, &"stuffed") and _takes_neck(cmd, s, d, busy, 1.0):
				return
	else:
		_seen_stuffed = false

	# Shoot after eating a clean hit.
	var new_hit := s.last_hit_age <= 0.0 and _prev_hit_age > 0.0 and s.last_hit_zone != &"" \
			and not s.last_hit_blocked
	_prev_hit_age = s.last_hit_age
	new_hit = new_hit and _fight_time >= float(params.grapple_delay)
	var after_hit: float = style.shoot_after_hit
	if new_hit and after_hit > 0.0 and grapple_plan == &"" and not opp_down and d < SHOOT_GO + 0.5 \
			and s.stamina >= float(style.stamina_reserve) + GrappleData.SHOOT_COST \
			and _rng.randf() < after_hit * _grapple_wish():
		_set_plan(&"shoot")
	# Or tie up right after eating a hit (close range, the opponent is still recovering).
	var clinch_hit: float = style.clinch_after_hit
	if new_hit and clinch_hit > 0.0 and grapple_plan == &"" and not opp_down and d < CLINCH_GO + 0.5 \
			and s.stamina >= GrappleData.CLINCH_COST + 4.0 and _rng.randf() < clinch_hit * _grapple_wish():
		_set_plan(&"clinch")

	# Dive on a downed opponent (one decision per knockdown).
	if opp_down:
		if not _dive_rolled:
			_dive_rolled = true
			var dive: float = style.dive_hard if level == AIStyles.Level.HARD else style.dive
			if level == AIStyles.Level.EASY:
				dive *= float(params.finish)  # lets a beginner up again most of the time
			if dive > 0.0 and not os.ko and _rng.randf() < dive:
				_set_plan(&"dive")
	else:
		_dive_rolled = false
		if grapple_plan == &"dive":
			grapple_plan = &""

	if tell_left > 0.0:
		# Announced: drops its level, then shoots. A hit or a step away stops it.
		var before := tell_left
		tell_left = maxf(0.0, tell_left - dt)
		if grapple_plan != &"shoot" or s.hitstun > 0.0 or DamageSystem.incapacitated(s) or opp_down:
			tell_left = 0.0
			grapple_plan = &""
			return
		if before > TELL_DUCK and tell_left <= TELL_DUCK:
			cmd.evade = &"duck"
		if tell_left <= 0.0:
			if d <= SHOOT_GO:
				cmd.grapple = &"takedown"
				cmd.strike = &""
			grapple_plan = &""
		return
	if grapple_plan == &"":
		return
	_plan_time += dt
	var timeout := DIVE_PLAN_TIMEOUT if grapple_plan == &"dive" else PLAN_TIMEOUT
	if _plan_time > timeout or (opp_down and grapple_plan != &"dive"):
		grapple_plan = &""
		return
	if busy or s.strike != &"" or s.hitstun > 0.0 or s.blockstun > 0.0 or DamageSystem.incapacitated(s):
		return
	# Do not reach for the clinch into a strike it sees coming (no guard while reaching):
	# wait until the opponent's strike is in recovery or over. A shoot may go through it.
	if grapple_plan == &"clinch" and _pstrike[p] != &"" and _pphase[p] != &"recovery":
		return
	var go := false
	if grapple_plan == &"shoot":
		go = d <= SHOOT_GO and os.down_state == &""
		if go and float(params.tell) > 0.0:
			tell_left = params.tell
			return
		if go:
			cmd.grapple = &"takedown"
	elif grapple_plan == &"clinch":
		go = d <= CLINCH_GO and os.down_state == &""
		if go:
			cmd.grapple = &"clinch"
	elif grapple_plan == &"dive":
		go = os.down_state == &"down" and not os.ko and d <= DIVE_GO
		if go:
			cmd.grapple = &"advance"
	if go:
		cmd.strike = &""
		if grapple_plan == &"dive" and mat.dives_with_a_punch(level, _rng):
			cmd.grapple = &""
			cmd.strike = &"superman"
		grapple_plan = &""


## One step in a grapple state (clinch, takedown, ground, standup). Movement is frozen by
## the GrappleSystem; the intent only says where it pushes in the clinch (CombatCommands.push).
func _grapple_step(dt: float, me: Variant, opp: Variant, bounds: OctagonBounds, intent: MoveIntent,
		cmd: CombatCommands, s: FighterCombatState) -> void:
	var os: FighterCombatState = opp.combat
	var gs := s.g_state
	_g_think -= dt
	_grapple_time += dt
	if s.ko or DamageSystem.incapacitated(s):
		_prev_choke = s.g_choke
		return
	var p := _perceived()
	if gs == &"clinch":
		_clinch_step(cmd, s, os, p)
		if not cmd.block:
			_clinch_push(me.movement, opp.movement, bounds, s, intent)
			cmd.push = Vector2(intent.x, intent.z)
	elif GrappleData.is_ground_state(gs):
		if s.g_role == &"top":
			_top_step(dt, cmd, s, os, gs, p)
		else:
			_bottom_step(dt, cmd, s, gs, p)
	_prev_choke = s.g_choke


## Held on long enough for its level (`let_up`).
func _lets_up() -> bool:
	return float(params.let_up) > 0.0 and _grapple_time >= float(params.let_up)


## Cover up against a grapple strike (clinch or ground) it sees start, by the level's chance.
func _watch_grapple_strike(p: int, os: FighterCombatState = null) -> void:
	var pa := _pgact[p]
	var pt := _pgtime[p]
	_g_strike_seen = false
	if GrappleData.STRIKES.has(pa):
		if pa != _seen_gact or pt < _seen_gtime:
			_seen_gact = pa
			_g_strike_seen = true
			var def: Dictionary = GrappleData.STRIKES[pa]
			var chance: float = params.ground_block
			if os and os.repeat_id == pa:
				# In the clinch: one he keeps repeating is read.
				chance = lerpf(chance, REPEAT_BLOCK, float(params.read)
						* clampf((os.repeat_count - StrikeSystem.REPEAT_FREE) / 3.0, 0.0, 1.0))
			if _rng.randf() < chance:
				_g_block_timer = maxf(_g_block_timer, float(def.windup) - pt + 0.12)
	else:
		_seen_gact = &""
	_seen_gtime = pt


## The opponent's transition as it sees it: once per transition it decides whether it holds
## the direction (level `deny` x the style's `mul`), sometimes the wrong one. Sets the block
## and returns true while it holds on (it does nothing else then).
func _block_transition(cmd: CombatCommands, s: FighterCombatState, p: int, mul: float) -> bool:
	var dir := _pgdir[p]
	if dir == &"" or s.g_counter > 0.0:
		_judged_time = -1.0
		_deny_dir = &""
		return false
	if _judged_time < 0.0 or _pgtime[p] < _judged_time:
		var chance := float(params.deny) * mul * clampf(s.stamina / FRESH_RANGE, 0.3, 1.0)
		if s.rocked or s.ground_hurt > 0:
			chance *= DENY_HURT_MUL
		if _g_cover or _g_block_timer > 0.0:
			chance *= DENY_COVER_MUL
		var r := _rng.randf()
		_deny_dir = &""
		if r < chance:
			_deny_dir = dir
		elif r < chance + float(params.deny_wrong):
			_deny_dir = GrappleData.RIGHT if dir == GrappleData.LEFT else GrappleData.LEFT
	_judged_time = _pgtime[p]
	if _deny_dir == &"":
		return false
	cmd.block = true
	cmd.deny = _deny_dir
	return true


## Uses the counter window after a timed block, by the level's ground_iq (judged once).
func _takes_counter(s: FighterCombatState) -> bool:
	if s.g_counter <= 0.0:
		_counter_judged = false
		return false
	if _counter_judged:
		return false
	_counter_judged = true
	return _rng.randf() < float(params.ground_iq)


## Strikes the opponent while he is off balance after a stopped transition (judged once).
func _punishes(os: FighterCombatState) -> bool:
	if os.g_recover <= 0.0:
		_punish_judged = false
		return false
	if _punish_judged:
		return false
	_punish_judged = true
	return _rng.randf() < float(params.ground_iq)


## Starts a transition: to the side the opponent does not block (by ground_iq), and plans a
## follow-up by the level's `chain` chance.
func _transition(cmd: CombatCommands, id: StringName, p: int) -> void:
	cmd.grapple = id
	cmd.grapple_dir = GrappleData.LEFT if _rng.randf() < 0.5 else GrappleData.RIGHT
	var blocked := _pgdeny[p]
	if blocked == cmd.grapple_dir and _rng.randf() < float(params.ground_iq):
		cmd.grapple_dir = GrappleData.RIGHT if blocked == GrappleData.LEFT else GrappleData.LEFT
	_chain = _rng.randf() < float(params.chain)


## Presses the planned follow-up while its own transition runs.
func _follow_up(cmd: CombatCommands, s: FighterCombatState, gs: StringName) -> void:
	if not _chain or s.g_dir == &"" or s.g_action_time < CHAIN_AT * s.g_action_len:
		return
	_chain = false
	if s.stamina < float(params.ground_floor) + GrappleData.ACTION_COST + GrappleData.CHAIN_COST:
		return
	var id: StringName = &"advance"
	match s.g_action:
		&"advance":
			# Into the back the follow-up is the choke: only for a submission fighter.
			if gs == &"mount" and float(style.top.back) < 2.0:
				return
		&"escape":
			if GrappleData.ESCAPE_TO[gs] == &"guard":
				id = &"takedown" if float(style.bottom.sweep) > float(style.bottom.getup) else &"clinch"
		&"getup":
			return
	cmd.grapple = id
	cmd.grapple_dir = GrappleData.LEFT if _rng.randf() < 0.5 else GrappleData.RIGHT


func _fresh(s: FighterCombatState, reserve: float) -> float:
	return clampf((s.stamina - reserve) / FRESH_RANGE, 0.0, 1.0)


func _pick3(w0: float, w1: float, w2: float, w3: float) -> int:
	var total := w0 + w1 + w2 + w3
	if total <= 0.0:
		return 3
	var r := _rng.randf() * total
	if r < w0:
		return 0
	r -= w0
	if r < w1:
		return 1
	r -= w1
	if r < w2:
		return 2
	return 3


## Where it pushes in the clinch: the opponent to the fence, or, against the fence itself or with
## a style that does not want to be here, back to the middle.
func _clinch_push(mv: FighterMovement, om: FighterMovement, bounds: OctagonBounds, s: FighterCombatState,
		intent: MoveIntent) -> void:
	if not _g_pushes:
		return
	var dir := Vector2(-mv.x, -mv.z)
	if s.g_cage == &"pressing" or (s.g_cage == &"" and float(style.clinch.cage) > 0.0):
		dir = bounds.press_direction(om.x, om.z, sin(mv.yaw), cos(mv.yaw))
	if dir.length() > 0.2:
		dir = dir.normalized()
		intent.set_to(dir.x, dir.y, false)


func _clinch_step(cmd: CombatCommands, s: FighterCombatState, os: FighterCombatState, p: int) -> void:
	var busy := _g_busy(s)
	# Sprawl on a trip it sees in time.
	if _pgact[p] == &"trip":
		if not _seen_takedown:
			_seen_takedown = true
			if _rng.randf() < float(params.sprawl) * float(style.sprawl_mul) and not busy \
					and _running(os, &"trip"):
				cmd.grapple = &"takedown"
				return
	else:
		_seen_takedown = false
	_watch_grapple_strike(p, os)
	if busy or _block_transition(cmd, s, p, style.clinch.deny):
		return
	if _pgact[p] == &"legs":
		_hit_back_from_above(cmd, s, p)
		return
	if _legs_opening(s, p):
		_go_for_the_legs(cmd, p)
		return
	if _lets_up():
		_grapple_time -= 1.0  # a failed break is tried again
		cmd.grapple = &"clinch"
		return
	if _g_think <= 0.0:
		_g_think = _ground_interval()
		_g_cover = _rng.randf() < float(params.guard_up) * float(style.guard_mul)
		var c: Dictionary = style.clinch
		var reserve := maxf(float(style.stamina_reserve) * GROUND_RESERVE_MUL * float(params.ground_reserve),
				float(params.ground_floor))
		var fresh := _fresh(s, reserve)
		var brk: float = c.brk if s.stamina >= GrappleData.BREAK_COST else 0.0
		var trip: float = float(c.trip) * fresh if s.stamina >= reserve + GrappleData.TRIP_COST else 0.0
		var pinned := s.g_cage == &"pinned"
		var leans := s.g_cage == &"pressing"
		var iq: float = params.ground_iq
		if float(c.cage) > 0.0 and not pinned:
			brk *= HOLD_ON  # it wanted to be here
		# Pushes (all of the time at Hard, now and then at Easy) while it has the breath for it.
		_g_pushes = _rng.randf() < 0.35 + 0.65 * iq and fresh > 0.0
		if pinned:
			# First off the fence.
			trip *= 0.3
			var turn: float = float(c.turn) if s.stamina >= GrappleData.ACTION_COST + 2.0 else 0.0
			if _rng.randf() * (turn + brk + trip + float(c.idle)) < turn:
				_transition(cmd, &"advance", p)
				_chain = false
				return
		elif not leans and float(c.cage) > 0.0 and _g_pushes:
			trip *= 1.0 - float(c.cage) * (0.5 + 0.5 * iq)  # takes him to the fence first
			if _opp_fence < FENCE_NEAR:
				trip *= 1.0 - NEARLY_THERE * iq  # a step more and it has him there
		elif s.g_role == &"held" and not leans and s.stamina >= reserve + GrappleData.ACTION_COST \
				and _rng.randf() < float(c.grip) * iq:
			_transition(cmd, &"advance", p)
			_chain = false
			return
		var strike: float = float(c.strike) * fresh if s.stamina >= reserve + GrappleData.STRIKE_COST else 0.0
		if leans:
			strike *= 1.0 + iq
			trip = _legs_wish(p) * fresh if s.stamina >= reserve + LEGS_NEED else 0.0
		var k := _pick3(brk, trip, strike, c.idle)
		if k == 0:
			cmd.grapple = &"clinch"
			return
		if k == 1:
			if leans:
				_go_for_the_legs(cmd, p)
			else:
				cmd.grapple = &"takedown"
			return
		if k == 2:
			cmd.strike = _clinch_strike(p)
			cmd.body_level = false
			return
	cmd.block = _g_cover or _g_block_timer > 0.0


## Weight of the leg attack while it leans on the opponent at the fence: more on a hurt one, less
## after every try in the same clinch, as far as its level goes by the situation (`wits`).
func _legs_wish(p: int) -> float:
	var wits: float = params.wits
	var w := float(style.clinch.legs) / (1.0 + wits * _legs_tries)
	return w * (1.0 + wits) if _phurt[p] != 0 else w


## Sees the man on the fence strike: his hands are busy, the best moment to go for his legs.
## Judged once per strike, by the level's `ground_iq`.
func _legs_opening(s: FighterCombatState, p: int) -> bool:
	if not GrappleData.STRIKES.has(_pgact[p]):
		_legs_judged = false
		return false
	if _legs_judged or s.g_cage != &"pressing":
		return false
	_legs_judged = true
	var reserve := maxf(float(style.stamina_reserve) * GROUND_RESERVE_MUL * float(params.ground_reserve),
			float(params.ground_floor))
	return s.stamina >= reserve + LEGS_NEED and _rng.randf() < LEGS_OPENING * float(params.ground_iq) * _legs_wish(p)


## Pulls the legs to the side the opponent does not hold (as far as it sees that).
func _go_for_the_legs(cmd: CombatCommands, p: int) -> void:
	_transition(cmd, &"takedown", p)
	_chain = false
	_legs_tries += 1


## Held by both legs at the fence and not blocking the side: only strikes from above are left.
func _hit_back_from_above(cmd: CombatCommands, s: FighterCombatState, p: int) -> void:
	if _g_think > 0.0 or s.stamina < float(params.ground_floor) * 0.5 + GrappleData.STRIKE_COST:
		return
	_g_think = _ground_interval()
	if _rng.randf() < 0.3 + 0.6 * float(params.ground_iq):
		cmd.strike = &"elbow" if _clinch_strike(p) == &"elbow" else &"jab"
		cmd.body_level = false


## Knee, elbow or short punch in the clinch: by the style, and by what it sees as far as its level
## goes by that (`wits`). The key it presses, as a player would.
func _clinch_strike(p: int) -> StringName:
	var c: Dictionary = style.clinch
	var wits: float = params.wits
	var elbow: float = c.elbow
	var knee := (1.0 - elbow) * float(c.knee)
	var punch := (1.0 - elbow) * (1.0 - float(c.knee))
	if _phurt[p] != 0:
		elbow *= 1.0 + 2.0 * wits  # the heavy one for the finish
	if _pguard[p] != 0:
		# Hands up: the knee goes underneath.
		knee *= 1.0 + 2.0 * wits
	# Not the same one again and again.
	match _clinch_last:
		&"elbow": elbow *= 1.0 - 0.6 * wits
		&"body_kick": knee *= 1.0 - 0.6 * wits
		&"jab": punch *= 1.0 - 0.6 * wits
	var x := _rng.randf() * (elbow + knee + punch)
	_clinch_last = &"elbow" if x < elbow else (&"body_kick" if x < elbow + knee else &"jab")
	return _clinch_last


## Submission cooldowns as the GrappleSystem keeps them (it does not expose them per fighter).
func _watch_submission(s: FighterCombatState) -> void:
	if s.g_action == &"choke_sink" and not _g_busy(s) and not s.g_action_ok:
		_choke_cd = maxf(_choke_cd, GrappleData.SINK_FAIL_COOLDOWN)
	if _prev_choke > 0.0 and s.g_choke <= 0.0:
		_choke_cd = maxf(_choke_cd, GrappleData.CHOKE_BREAK_COOLDOWN)


## Sees the opponent reach for a submission: by the level's chance (once per attempt) it guards
## against it. (On the back `back_guard` does that.)
func _guards_submission(p: int, gs: StringName) -> bool:
	if _pgact[p] != &"choke_sink" or gs == &"back":
		_sub_judged = false
		_sub_guard = false
	elif not _sub_judged:
		_sub_judged = true
		_sub_guard = _rng.randf() < float(params.ground_block)
	return _sub_guard


## Caught in a submission: holds block and fights the hands at the level's rate (what a press is worth when
## he is tired is a rule of the GrappleSystem, the same as for a player).
func _fight_submission(dt: float, cmd: CombatCommands, s: FighterCombatState) -> void:
	cmd.block = true
	_press_timer -= dt
	if _press_timer <= 0.0:
		cmd.grapple = &"advance"
		_press_timer = maxf(_press_timer + _rng.randf_range(0.8, 1.2) / float(params.choke_presses), 0.0)


func _top_step(dt: float, cmd: CombatCommands, s: FighterCombatState, os: FighterCombatState, gs: StringName, p: int) -> void:
	_watch_submission(s)
	if s.g_choke > 0.0 and s.g_action != &"choking":
		_fight_submission(dt, cmd, s)
		return
	if _g_busy(s):
		_follow_up(cmd, s, gs)
		return
	if s.g_choke > 0.0:
		return
	cmd.block = _guards_submission(p, gs)
	_press_timer = float(params.reaction) * 0.5
	if _block_transition(cmd, s, p, style.top.deny_hard if level == AIStyles.Level.HARD else style.top.deny):
		return
	if _lets_up():
		cmd.grapple = &"clinch"  # stands up again
		return
	var counter := _takes_counter(s)
	var punish := _punishes(os)
	# Timing (level): follow up at once on a new position (no time for the bottom to settle).
	if s.g_time <= 1.5 * DT_NOMINAL and _rng.randf() < float(params.ground_iq):
		_g_think = 0.0
	if _g_think > 0.0 and not counter and not punish:
		return
	_g_think = _ground_interval()
	var t: Dictionary = style.top
	var reserve := maxf(float(style.stamina_reserve) * GROUND_RESERVE_MUL * float(params.ground_reserve),
			float(params.ground_floor))
	var adv: float = t[gs]
	# A hurt or tired opponent turns away: take the back and finish (finish_back).
	var weak := os.rocked or os.ground_hurt > 0 or os.stamina < 0.3 * os.max_stamina
	var choke_min: float = t.choke_min
	if weak and (gs == &"mount" or gs == &"back"):
		adv *= float(t.finish_back)
		choke_min *= 0.5
	if gs == &"back" and (_choke_cd > 0.0 or s.stamina < choke_min):
		adv = 0.0
	if gs == &"back" or gs == &"mount":
		adv *= float(params.finish)  # Easy rarely goes for the back and the choke
	var fresh := _fresh(s, reserve)
	if s.stamina < reserve + GrappleData.ACTION_COST and not counter:
		adv = 0.0  # (a counter is free)
	var gnp := float(t.gnp) * float(GrappleData.POSITION_STRIKE_MUL[gs])
	if os.rocked or os.ground_hurt > 0:
		gnp *= 2.0  # go for the finish
		fresh = maxf(fresh, 0.6)
	if s.stamina < GrappleData.STRIKE_COST + 2.0:
		gnp = 0.0
	adv *= maxf(fresh, 0.5) if counter else fresh
	gnp *= maxf(fresh, 0.5) if punish else fresh
	# Timing (level): advance on a covering or tired opponent, strike an open one.
	var iq: float = params.ground_iq
	var covering := os.guard >= GrappleData.COVER_THRESHOLD
	if covering:
		adv *= 1.0 + iq
	else:
		gnp *= 1.0 + 0.5 * iq
	if os.stamina < 0.3 * os.max_stamina:
		adv *= 1.0 + iq
	# The submission of this position, as often as the style likes it.
	var sb := 0.0
	var likes: float = float(t.ankle) if gs == &"guard" else float(t.subs.get(gs, 0.0))
	if likes > 0.0 and _choke_cd <= 0.0 and s.stamina >= maxf(choke_min, reserve + GrappleData.ACTION_COST):
		sb = likes * float(params.finish) * _fresh(s, reserve) * (2.0 if weak else 1.0)
		if sb > 0.0 and _rng.randf() * (sb + adv + gnp + float(t.standup) + float(t.idle)) < sb:
			cmd.grapple = &"takedown"
			if gs == &"mount" and _rng.randf() < float(t.armbar):
				cmd.grapple_dir = GrappleData.RIGHT
			return
	var k := _pick3(adv, gnp, t.standup, t.idle)
	if (counter or punish) and adv + gnp > 0.0:
		# He is off balance: move on (free after a timed block) or hit him.
		k = _pick3(adv * 1.5 if counter else 0.0, gnp, 0.0, 0.0)
	if k == 0:
		_transition(cmd, &"advance", p)
	elif k == 1:
		var r := _rng.randf()
		cmd.body_level = false
		if covering and _rng.randf() < iq:
			cmd.strike = &"jab"
			cmd.body_level = true  # g_body: the cover only protects the head
		elif r < float(t.elbow):
			cmd.strike = &"rear_hook"  # g_elbow (g_punch from inside the guard)
		elif r < float(t.elbow) + float(t.body):
			cmd.strike = &"jab"
			cmd.body_level = true  # g_body
		else:
			cmd.strike = &"jab" if _rng.randf() < 0.5 else &"cross"  # g_punch
	elif k == 2:
		cmd.grapple = &"clinch"  # disengage: stand up


func _bottom_step(dt: float, cmd: CombatCommands, s: FighterCombatState, gs: StringName, p: int) -> void:
	_watch_submission(s)
	if s.g_choke > 0.0:
		if s.g_action != &"choking":
			_fight_submission(dt, cmd, s)
		return
	_press_timer = float(params.reaction) * 0.5
	_watch_grapple_strike(p)
	if _guards_submission(p, gs):
		cmd.block = true
		return
	if _g_busy(s):
		_follow_up(cmd, s, gs)
		return
	if _block_transition(cmd, s, p, style.bottom.deny):
		return
	var iq: float = params.ground_iq
	# Timing (level): move while the top is busy with a strike, or off balance after a block.
	var scramble := (_g_strike_seen and _rng.randf() < iq * 0.8) or _takes_counter(s)
	if scramble:
		_g_think = 0.0
	if _g_think <= 0.0:
		var b: Dictionary = style.bottom
		_g_think = _ground_interval() / float(b.speed)
		var hurt := s.rocked or s.ground_hurt > 0
		_g_cover = (hurt and _rng.randf() < float(params.cover_hurt)) \
				or (gs == &"back" and _rng.randf() < float(params.back_guard)) \
				or _rng.randf() < float(params.guard_up) * float(b.cover)
		# Covering up while hurt: fewer attempts to move.
		if not (hurt and _g_cover and _rng.randf() < 0.5):
			var reserve := float(style.stamina_reserve) * GROUND_RESERVE_MUL * float(b.reserve) \
					* float(params.ground_reserve)
			# Escapes only respect the style reserve; the level's floor (kept for the choke
			# defence) holds back the other bottom actions.
			var fresh_esc := _fresh(s, reserve)
			var fresh := _fresh(s, maxf(reserve, float(params.ground_floor)))
			var can_act := s.stamina >= GrappleData.ACTION_COST + 2.0
			var esc: float = float(b.escape) * fresh_esc if can_act and GrappleData.ESCAPE_TO.has(gs) else 0.0
			if gs == &"back" or gs == &"mount":
				esc *= 1.0 + 2.0 * iq  # get out before the finish
			var getup: float = float(b.getup) * fresh_esc if can_act and gs == &"guard" else 0.0
			var sweep: float = float(b.sweep) * fresh if can_act and (gs == &"guard" or gs == &"half_guard") else 0.0
			var up: float = float(b.up_punch) * fresh if gs == &"guard" and s.stamina >= GrappleData.STRIKE_COST + 4.0 else 0.0
			# One pick among escape / get up / sweep / up-punch / idle.
			var idle := float(b.idle) * (1.5 - iq) * (0.2 if scramble else 1.0)
			var neck: float = float(b.sub) * float(params.finish) * fresh if can_act and gs == &"guard" and _choke_cd <= 0.0 else 0.0
			var total := esc + getup + sweep + up + neck + idle
			var r := _rng.randf() * total
			if r < esc:
				_transition(cmd, &"advance", p)
				return
			r -= esc
			if r < getup:
				_transition(cmd, &"clinch", p)
				return
			r -= getup
			if r < sweep:
				_transition(cmd, &"takedown", p)
				return
			r -= sweep
			if r < up:
				cmd.strike = &"jab"
				cmd.body_level = false
				return
			r -= up
			if r < neck:
				cmd.grapple = &"advance"  # guillotine, or triangle
				if _rng.randf() < float(b.triangle):
					cmd.grapple_dir = GrappleData.RIGHT
				return
	cmd.block = _g_cover or _g_block_timer > 0.0
