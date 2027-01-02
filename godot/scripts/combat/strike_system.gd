class_name StrikeSystem
extends RefCounted
## Per-fighter strike state machine: idle -> startup -> active -> recovery -> idle.
##
## - Phase lengths = strike times x time_scale, time_scale = strike_speed_factor(attribute)
##   x StaminaSystem.STRIKE_TIME, at most MAX_TIME_SCALE, fixed when the strike starts (so is
##   its power). punch_speed drives punches, kick_speed kicks; 90 -> 0.95, 65 -> 1.07 (faster
##   fighters have shorter phases).
## - A strike command is always put into a one-slot buffer (latest wins, expires after
##   BUFFER_TIME). The buffered strike starts as soon as the fighter is free (no strike, no
##   stun) or early inside the last `cancel_window x time_scale` seconds of recovery (combo
##   cancel). So an idle fighter starts it in the same step. Out of breath the window closes: the
##   strikes no longer flow, one has to end before the next starts (and the buffer waits longer).
## - Body level is taken from commands.body_level at the time the key was pressed.
## - A strike that starts in a step has already advanced by that step's dt
##   (prev_elapsed = 0, elapsed = dt), so a phase lasting N steps really lasts N steps.
## - Starting a strike costs stamina (StaminaSystem.strike_stamina_cost).
##
## Pure static functions, no allocations.

## Buffered strike expires after this many seconds, at 0 stamina after BUFFER_TIRED more.
const BUFFER_TIME := 0.3
const BUFFER_TIRED := 0.3
## However tired, stale and rushed it is, a strike never takes longer than this x its own length.
const MAX_TIME_SCALE := 1.75
## strike_speed_factor = REF_FACTOR - (attr - REF_ATTR) x SLOPE: 65 -> 1.07, 90 -> 0.95.
const REF_ATTR := 65.0
const REF_FACTOR := 1.07
const SLOPE := 0.0048
const MIN_FACTOR := 0.85
const MAX_FACTOR := 1.25

## Strikes thrown while moving. Momentum = forward speed at the start / MOMENTUM_REF, zero below
## MOMENTUM_MIN m/s. Stepping in carries the body behind the strike (more damage, the feet keep
## moving, more stamina); backing up takes power off but keeps the retreat going.
const MOMENTUM_REF := 2.0
const MOMENTUM_MIN := 0.6
const MOMENTUM_MAX := 1.5
const FORWARD_DAMAGE := 0.1
const BACKWARD_DAMAGE := 0.22
const FORWARD_COST := 0.15
## Least movement multiplier until the end of the active phase, forward / backward.
const FORWARD_CARRY := 0.7
const BACKWARD_CARRY := 0.8


## Attribute speed -> phase duration multiplier.
static func strike_speed_factor(speed_attr: float) -> float:
	var f := REF_FACTOR - (speed_attr - REF_ATTR) * SLOPE
	return clampf(f, MIN_FACTOR, MAX_FACTOR)


## Full time scale for a strike started now.
static func strike_time_scale(def: Dictionary, s: FighterCombatState) -> float:
	var attr: float = s.attributes.punch_speed if def.kind == &"punch" else s.attributes.kick_speed
	return strike_speed_factor(attr) * StaminaSystem.curve(StaminaSystem.STRIKE_TIME, s.stamina) \
			* (1.0 + DamageSystem.ROCKED_SLOW if s.rocked else 1.0)


## Repeating one strike: the first REPEAT_FREE in a row are normal, each further one is weaker,
## stuns less, is slower and costs more, because the opponent reads it. Another strike or
## REPEAT_FORGET seconds without one reset it.
const REPEAT_FREE := 2
const REPEAT_FORGET := 1.5
const STALE_DAMAGE := 0.17
const STALE_DAMAGE_MIN := 0.4
const STALE_STUN := 0.25
const STALE_STUN_MIN := 0.25
const STALE_COST := 0.35
const STALE_TIME := 0.06
const STALE_MAX := 4


## Long bursts: strikes thrown without a pause of BURST_REST s. After BURST_FREE of them each
## further one costs more, is slower and weaker: a combination, then breathe.
const BURST_FREE := 4
const BURST_MAX := 5
const BURST_REST := 0.35
const BURST_COST := 0.3
const BURST_TIME := 0.04
const BURST_DAMAGE := 0.09
## Weight transfer inside a burst. A strike from the other side of the body than the last one
## (jab, cross, lead hook ...) flows: it may start earlier in the recovery. A power strike from
## the side the weight is already on (cross, rear hook) is slower and weaker.
const FLOW_CANCEL := 1.6
const STUCK_TIME := 1.15
const STUCK_DAMAGE := 0.85
## Combo cancel after a power strike that hit nothing: x this (off balance).
const MISS_CANCEL := 0.4


## Body side of a strike: 0 left (lead), 1 right (rear).
static func strike_side(def: Dictionary) -> int:
	return 0 if def.limb == &"hand_l" or def.limb == &"foot_l" else 1


static func burst_over(n: int) -> int:
	return clampi(n - BURST_FREE, 0, BURST_MAX)


## Damage factor of the current strike from its burst and weight transfer.
static func rhythm_damage_factor(s: FighterCombatState) -> float:
	return (1.0 - BURST_DAMAGE * burst_over(s.burst)) * (STUCK_DAMAGE if s.stuck else 1.0)


static func stale_damage_factor(n: int) -> float:
	return maxf(STALE_DAMAGE_MIN, 1.0 - STALE_DAMAGE * n)


static func stale_stun_factor(n: int) -> float:
	return maxf(STALE_STUN_MIN, 1.0 - STALE_STUN * n)


static func momentum_for(forward_speed: float) -> float:
	if absf(forward_speed) < MOMENTUM_MIN:
		return 0.0
	return clampf(forward_speed / MOMENTUM_REF, -1.0, MOMENTUM_MAX)


static func momentum_damage_factor(momentum: float) -> float:
	return 1.0 + (FORWARD_DAMAGE if momentum > 0.0 else BACKWARD_DAMAGE) * momentum


## Movement multiplier of the current strike: its own, raised by the momentum until the end of
## the active phase (punches; a kick stands on one leg).
static func strike_move_mul(s: FighterCombatState) -> float:
	var base: float = s.def.move_speed_mul
	if s.momentum == 0.0 or s.phase == &"recovery" or s.def.kind != &"punch":
		return base
	return maxf(base, FORWARD_CARRY if s.momentum > 0.0 else BACKWARD_CARRY)


## World-space hit-sphere centre of a strike at active progress p (0..1).
## `target_dist` (centre to centre, m): a head kick at an opponent nearer than its reach folds and
## lands on the head (FighterAnimator does the same) instead of passing in front of the face.
static func strike_sphere_position(def: Dictionary, body_level: bool, p: float, m: FighterMovement,
		height_scale: float, target_dist: float = INF) -> Vector3:
	var from: Vector3 = def.from
	var to: Vector3 = def.to
	if def.kind == &"kick" and def.zone == &"head" and target_dist < to.z:
		to = Vector3(0.0, to.y, target_dist)
	var lx := from.x + (to.x - from.x) * p
	var ly := from.y + (to.y - from.y) * p
	var lz := from.z + (to.z - from.z) * p
	if body_level:
		ly += float(def.body_drop)
	return HitDetection.local_to_world(m.x, m.z, m.yaw, lx, ly, lz, height_scale)


## Start a strike now (no checks). Costs stamina and resets the regen delay.
static func start_strike(s: FighterCombatState, id: StringName, body_level: bool) -> void:
	var def: Dictionary = StrikeData.STRIKES[id]
	_leave_strike(s)
	s.time_scale = strike_time_scale(def, s)
	s.power = StaminaSystem.curve(StaminaSystem.POWER, s.stamina)
	s.strike = id
	s.def = def
	s.level = StrikeData.strike_level(def, body_level)
	s.phase = &"startup"
	s.elapsed = 0.0
	s.prev_elapsed = 0.0
	s.has_hit = false
	s.contact_share = -1.0
	s.hit_guard = false
	s.fallback_pending = false
	s.dodged = false
	s.momentum = momentum_for(s.forward_speed)
	s.repeat_count = s.repeat_count + 1 if id == s.repeat_id else 1
	s.repeat_id = id
	s.repeat_age = 0.0
	s.stale = clampi(s.repeat_count - REPEAT_FREE, 0, STALE_MAX)
	s.time_scale *= 1.0 + STALE_TIME * s.stale
	# Rhythm: length of the burst and weight transfer from the last strike.
	var side := strike_side(def)
	s.burst += 1
	s.stuck = s.burst > 1 and side == s.last_side and id != &"jab"
	s.last_side = side
	s.rest = 0.0
	s.time_scale *= (1.0 + BURST_TIME * burst_over(s.burst)) * (STUCK_TIME if s.stuck else 1.0)
	s.evade_counter = s.counter_window > 0.0
	if s.evade_counter:
		s.counter_window = 0.0
		s.time_scale *= EvadeSystem.COUNTER_TIME_MUL
	s.time_scale = minf(s.time_scale, MAX_TIME_SCALE)
	StaminaSystem.spend(s, StaminaSystem.strike_stamina_cost(def, s.attributes.stamina) \
			* (1.0 + FORWARD_COST * maxf(s.momentum, 0.0)) * (1.0 + STALE_COST * s.stale) \
			* (1.0 + BURST_COST * burst_over(s.burst)))


## Abort the current strike (e.g. hit cleanly during startup).
static func interrupt_strike(s: FighterCombatState) -> void:
	_leave_strike(s)
	s.strike = &""
	s.def = FighterCombatState.NO_DEF
	s.phase = &"startup"
	s.elapsed = 0.0
	s.prev_elapsed = 0.0
	s.has_hit = false
	s.contact_share = -1.0
	s.hit_guard = false
	s.fallback_pending = false


## Remembers the strike that ends here (FighterCombatState.cut_*).
static func _leave_strike(s: FighterCombatState) -> void:
	if s.strike == &"":
		return
	s.cut_strike = s.strike
	s.cut_level = s.level
	s.cut_elapsed = s.elapsed
	s.cut_scale = s.time_scale
	s.cut_hit = s.has_hit
	s.cut_share = s.contact_share
	s.cut_guard = s.hit_guard
	s.cut_age = 0.0


## Whether the buffered strike may start now.
static func can_start_queued(s: FighterCombatState) -> bool:
	if s.hitstun > 0.0 or s.blockstun > 0.0 or s.off_balance > 0.0:
		return false
	if s.evade != &"" and s.evade_time < EvadeSystem.STRIKE_FROM:
		return false
	if s.strike == &"":
		return true
	var def := s.def
	var cancel_window: float = def.cancel_window
	if cancel_window <= 0.0 or s.phase != &"recovery":
		return false
	if s.queued != &"" and strike_side(StrikeData.STRIKES[s.queued]) != strike_side(def):
		cancel_window *= FLOW_CANCEL
	if not s.has_hit and def.id != &"jab":
		cancel_window *= MISS_CANCEL
	cancel_window *= 1.0 - StaminaSystem.fatigue_level(s.stamina)
	var total := StrikeData.strike_duration(def, s.time_scale)
	return total - s.elapsed <= cancel_window * s.time_scale + 1e-9


## Advance one fixed step: save previous values, stun timers, current strike, consume the
## strike command into the buffer and start the buffered strike when allowed.
static func step_strike_machine(s: FighterCombatState, dt: float, cmd: CombatCommands) -> void:
	s.prev_elapsed = s.elapsed
	s.prev_last_hit_age = s.last_hit_age
	s.last_hit_age += dt
	s.cut_age += dt
	if s.hitstun > 0.0:
		s.hitstun = maxf(0.0, s.hitstun - dt)
	if s.blockstun > 0.0:
		s.blockstun = maxf(0.0, s.blockstun - dt)

	s.off_balance = maxf(0.0, s.off_balance - dt)
	if s.strike == &"":
		s.repeat_age += dt
		s.rest += dt
		if s.rest > BURST_REST:
			s.burst = 0
		if s.repeat_age > REPEAT_FORGET:
			s.repeat_id = &""
			s.repeat_count = 0

	if s.strike != &"":
		s.elapsed += dt
		var total := StrikeData.strike_duration(s.def, s.time_scale)
		if s.elapsed >= total - 1e-9:
			interrupt_strike(s)
		else:
			s.phase = StrikeData.phase_at(s.def, s.time_scale, s.elapsed)

	if s.queued != &"":
		s.queued_age += dt
		if s.queued_age > BUFFER_TIME + BUFFER_TIRED * StaminaSystem.fatigue_level(s.stamina):
			s.queued = &""
	if cmd.strike != &"":
		s.queued = cmd.strike
		s.queued_body_level = cmd.body_level
		s.queued_age = 0.0
		cmd.strike = &""

	if s.queued != &"" and can_start_queued(s):
		start_strike(s, s.queued, s.queued_body_level)
		s.queued = &""
		s.elapsed = dt
		s.phase = StrikeData.phase_at(s.def, s.time_scale, s.elapsed)
