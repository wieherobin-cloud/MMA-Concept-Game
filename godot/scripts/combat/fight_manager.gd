class_name FightManager
extends RefCounted
## The frame around the fighting (master specification part 11): rounds, the clock, the bell,
## the breaks and, if nobody finishes it, the judges' decision (Scorecard).
##
## Pure simulation like CombatSystem: fixed steps, no nodes, nothing allocated per step. Game
## and AIDuel call it in this order in every step:
##   pre_step(a, b)          before CombatSystem.pre_step: between the rounds nobody takes
##                           commands, the intents walk the fighters to their corners
##   move(dt, a, b)          the movement step of both fighters
##   step(dt, combat, a, b)  after CombatSystem.post_step: scoring, the clock, the bell, the
##                           next round. `event` tells what happened in this step.
##
## Phases:
##   ROUND  the clock runs.
##   BELL   the round is over. CombatSystem.stop_play() ends what is running: strikes that have
##          not come out yet (also at a downed fighter) and ground actions are broken off, a
##          choke is let go, the referee takes the pair apart and who is down gets up in peace. A hit or tap in the very last
##          step still counts, and so does a strike that is landing as the bell rings. Who is
##          free walks to his corner; when both are, a moment later comes the break.
##   BREAK  both rest in their corners for break_seconds; skip() shortens it. They get part of
##          the missing stamina back (RECOVERY), being hurt wears off, the damage stays.
##   OVER   KO, TKO, submission or decision.
## The cut to the corners and the cut back to the marks are hidden by fade().

const ROUND: StringName = &"round"
const BELL: StringName = &"bell"
const BREAK: StringName = &"break"
const OVER: StringName = &"over"

const ROUNDS := 3
## Prototype setting; professional rounds are 300 s (MenuSettings.round_minutes).
const ROUND_SECONDS := 180.0
const BREAK_SECONDS := 60.0
const START_SEPARATION := 3.0
## Share of the missing stamina a break brings back (x attribute_modifier(recovery)).
const RECOVERY := 0.5

## After the bell: a moment to let go, then LEAVE_TIME s of walking off once both are free.
const LET_GO := 0.35
const LEAVE_TIME := 2.5
const WALK_PACE := 0.48
## They turn at ease (rad/s) and set off once they look roughly where they go.
const TURN_RATE := 3.4
const LEAVE_WAY := 3.0
const LEAVE_MIN := 1.2
const LEAVE_RADIUS := 3.6
const FENCE_RADIUS := 4.0
const ARRIVED := 0.2
## After the last round they stay near each other for the decision.
const DECISION_GAP := 2.3
const DECISION_RADIUS := 2.2
## Where they rest during the break, and the point they face (towards the camera side).
const REST_X := 2.7
const REST_LOOK := Vector2(0.0, 1.3)
const FADE_TIME := 0.25
## The break cannot be skipped before this (s): buttons still being pressed from the fight.
const SKIP_FROM := 1.2

var rounds := ROUNDS
var round_seconds := ROUND_SECONDS
var break_seconds := BREAK_SECONDS

var phase: StringName = ROUND
var round_no := 1
## Seconds fought in this round; stands still after a finish.
var round_time := 0.0
## Seconds since the bell / of the break so far.
var bell_time := 0.0
var break_time := 0.0
## What happened in the last step, &"" for nothing: &"bell" (end of a round), &"break",
## &"round" (the next one starts), &"decision".
var event: StringName = &""
## Fighter the bell got out of trouble (down or in a choke), -1 for nobody.
var saved := -1
var card := Scorecard.new()

var _apart := 0.0
var _walks: Array[bool] = [false, false]
var _goal: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
## Stamina at the bell and what the break adds to it.
var _held := PackedFloat32Array([0.0, 0.0])
var _gain := PackedFloat32Array([0.0, 0.0])


## A new fight, with the round length as it is set now.
func reset() -> void:
	phase = ROUND
	round_no = 1
	round_time = 0.0
	bell_time = 0.0
	break_time = 0.0
	event = &""
	saved = -1
	card.reset()


# ------------------------------------------------------------------------------
# Queries

## The clock runs and the fighters fight.
func live() -> bool:
	return phase == ROUND


func last_round() -> bool:
	return round_no >= rounds


## Seconds the clock shows: left of the round, or of the break.
func clock() -> float:
	if phase == BREAK:
		return maxf(0.0, break_seconds - break_time)
	return maxf(0.0, round_seconds - round_time)


## "2:41". Rounded up, so a round starts with its full length and 0:00 is the bell.
static func clock_text(seconds: float) -> String:
	var s := ceili(maxf(0.0, seconds) - 1e-6)
	return "%d:%02d" % [s / 60, s % 60]


## Darkness (0..1) around the two cuts.
func fade() -> float:
	match phase:
		BELL:
			return 0.0 if last_round() else _dark(LEAVE_TIME - _apart)
		BREAK:
			return maxf(_dark(break_time), _dark(break_seconds - break_time))
		ROUND:
			return 0.0 if round_no <= 1 else _dark(round_time)
	return 0.0


static func _dark(t: float) -> float:
	return clampf(1.0 - t / FADE_TIME, 0.0, 1.0)


func can_skip() -> bool:
	return phase == BREAK and break_time >= SKIP_FROM and break_time < break_seconds - FADE_TIME


## Ends the break early; the recovery is the same. False when it is too early or no break.
func skip() -> bool:
	if not can_skip():
		return false
	break_time = break_seconds - FADE_TIME
	return true


# ------------------------------------------------------------------------------
# Steps

func pre_step(a: Variant, b: Variant) -> void:
	event = &""
	if phase == BELL or phase == BREAK:
		_hold(0, a)
		_hold(1, b)


## In a round both face each other. After the bell they turn to where they go.
func move(dt: float, a: Variant, b: Variant, mat: MatBody) -> void:
	_move(dt, 0, a, mat.look_at(0, b.movement))
	_move(dt, 1, b, mat.look_at(1, a.movement))


func step(dt: float, combat: CombatSystem, a: Variant, b: Variant) -> void:
	if phase == OVER:
		return
	if phase != BREAK:
		for e: CombatEvent in combat.events:
			card.record(e, combat.grapple.top)
	if combat.fight_over:
		phase = OVER
		return
	match phase:
		ROUND:
			card.sample(dt, combat.grapple)
			round_time += dt
			if round_time >= round_seconds - 1e-6:
				round_time = round_seconds
				_ring(combat, a, b)
		BELL:
			_step_bell(dt, combat, a, b)
		BREAK:
			_step_break(dt, combat, a, b)


# ------------------------------------------------------------------------------
func _hold(i: int, me: Variant) -> void:
	var cmd: CombatCommands = me.commands
	cmd.strike = &""
	cmd.grapple = &""
	cmd.evade = &""
	cmd.deny = &""
	cmd.block = false
	cmd.body_level = false
	var intent: MoveIntent = me.intent
	intent.set_to(0.0, 0.0)
	if phase != BELL or not _walks[i]:
		return
	var m: FighterMovement = me.movement
	var way := _goal[i] - Vector2(m.x, m.z)
	if way.length() > ARRIVED:
		way = way.normalized()
		if not last_round():
			way *= smoothstep(-0.2, 0.7, way.dot(Vector2(sin(m.yaw), cos(m.yaw))))
		way *= WALK_PACE
		intent.set_to(way.x, way.y)


func _move(dt: float, i: int, me: Variant, look_at: Vector2) -> void:
	var m: FighterMovement = me.movement
	var tx := look_at.x
	var tz := look_at.y
	if phase == BREAK:
		tx = REST_LOOK.x
		tz = REST_LOOK.y
	elif phase == BELL and _walks[i] and not last_round():
		var way := _goal[i] - Vector2(m.x, m.z)
		if way.length() > ARRIVED:
			var turn := FighterMovement.wrap_angle(atan2(way.x, way.y) - m.yaw)
			var to := m.yaw + clampf(turn, -TURN_RATE * dt, TURN_RATE * dt)
			tx = m.x + sin(to)
			tz = m.z + cos(to)
	m.step(dt, me.intent, tx, tz, me.modifiers)


func _ring(combat: CombatSystem, a: Variant, b: Variant) -> void:
	phase = BELL
	event = &"bell"
	bell_time = 0.0
	_apart = 0.0
	var sa: FighterCombatState = a.combat
	var sb: FighterCombatState = b.combat
	saved = -1
	if combat.grapple.choke_active:
		saved = 1 - combat.grapple.choker()
	elif DamageSystem.is_down(sa) != DamageSystem.is_down(sb):
		saved = 0 if DamageSystem.is_down(sa) else 1
	_walks[0] = false
	_walks[1] = false
	_held[0] = sa.stamina
	_held[1] = sb.stamina
	combat.stop_play(sa, sb)


func _step_bell(dt: float, combat: CombatSystem, a: Variant, b: Variant) -> void:
	bell_time += dt
	_breathe(0, a, 0.0)
	_breathe(1, b, 0.0)
	if combat.grapple.state == &"" or combat.grapple.state == &"standup":
		# Their hands come down (the animator takes its time over it).
		(a.combat as FighterCombatState).resting = true
		(b.combat as FighterCombatState).resting = true
	if bell_time >= LET_GO - 1e-6:
		_let_go(0, combat, a, b)
		_let_go(1, combat, b, a)
	if not (_walks[0] and _walks[1]):
		return
	_apart += dt
	if _apart < LEAVE_TIME - 1e-6:
		return
	card.end_round()
	if last_round():
		_decide(combat, a, b)
	else:
		_start_break(a, b)


## Fighter i leaves as soon as he is on his feet and nobody holds him.
func _let_go(i: int, combat: CombatSystem, me: Variant, opp: Variant) -> void:
	var s: FighterCombatState = me.combat
	if _walks[i] or combat.grapple.locks_strikes(i) or combat.follow.locks(i) or s.strike != &"" \
			or DamageSystem.incapacitated(s):
		return
	_walks[i] = true
	var m: FighterMovement = me.movement
	var o: FighterMovement = opp.movement
	var at := Vector2(m.x, m.z)
	var off := at - Vector2(o.x, o.z)
	off = off.normalized() if off.length() > 0.01 else Vector2(-1.0 if i == 0 else 1.0, 0.0)
	if last_round():
		var centre := ((at + Vector2(o.x, o.z)) * 0.5).limit_length(DECISION_RADIUS)
		_goal[i] = centre + off * (DECISION_GAP * 0.5)
		return
	_goal[i] = (at + off * LEAVE_WAY).limit_length(LEAVE_RADIUS)
	if _goal[i].distance_to(at) < LEAVE_MIN:
		# With the fence behind him he walks along it.
		var along := at.orthogonal().normalized()
		_goal[i] = (at + along * (LEAVE_WAY if along.dot(off) >= 0.0 else -LEAVE_WAY)) \
				.limit_length(clampf(at.length(), LEAVE_RADIUS, FENCE_RADIUS))


func _start_break(a: Variant, b: Variant) -> void:
	phase = BREAK
	event = &"break"
	break_time = 0.0
	(a.movement as FighterMovement).reset(-REST_X, 0.0, atan2(REST_LOOK.x + REST_X, REST_LOOK.y))
	(b.movement as FighterMovement).reset(REST_X, 0.0, atan2(REST_LOOK.x - REST_X, REST_LOOK.y))
	_rest(0, a)
	_rest(1, b)


func _rest(i: int, me: Variant) -> void:
	var s: FighterCombatState = me.combat
	s.new_round()
	s.resting = true
	s.stamina = _held[i]
	var back := RECOVERY * FighterAttributes.attribute_modifier(float(s.attributes.recovery))
	_gain[i] = maxf(0.0, s.max_stamina - _held[i]) * clampf(back, 0.0, 1.0)


func _step_break(dt: float, combat: CombatSystem, a: Variant, b: Variant) -> void:
	break_time = minf(break_seconds, break_time + dt)
	var done := break_time / break_seconds
	_breathe(0, a, done)
	_breathe(1, b, done)
	if break_time >= break_seconds - 1e-6:
		_next_round(combat, a, b)


## From the bell on the stamina follows the break, not the quick recovery of a fight.
func _breathe(i: int, me: Variant, done: float) -> void:
	var s: FighterCombatState = me.combat
	if phase == BELL:
		_held[i] = minf(_held[i], s.stamina)
	s.stamina = minf(s.max_stamina, _held[i] + _gain[i] * done) if phase == BREAK else _held[i]


func _next_round(combat: CombatSystem, a: Variant, b: Variant) -> void:
	phase = ROUND
	event = &"round"
	round_no += 1
	round_time = 0.0
	saved = -1
	card.begin_round()
	(a.combat as FighterCombatState).new_round()
	(b.combat as FighterCombatState).new_round()
	(a.movement as FighterMovement).reset(-START_SEPARATION / 2.0, 0.0, PI / 2.0)
	(b.movement as FighterMovement).reset(START_SEPARATION / 2.0, 0.0, -PI / 2.0)
	combat.resume_play()


func _decide(combat: CombatSystem, a: Variant, b: Variant) -> void:
	phase = OVER
	event = &"decision"
	card.decide()
	combat.fight_over = true
	combat.winner = card.winner
	combat.method = &"decision"
	if card.winner < 0:
		(a.combat as FighterCombatState).resting = true
		(b.combat as FighterCombatState).resting = true
		return
	var w: FighterCombatState = a.combat if card.winner == 0 else b.combat
	var l: FighterCombatState = b.combat if card.winner == 0 else a.combat
	w.won = true
	w.celebrate_timer = 0.0
	l.lost = true
