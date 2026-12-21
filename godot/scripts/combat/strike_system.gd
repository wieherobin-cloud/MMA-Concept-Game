class_name StrikeSystem
extends RefCounted
## Per-fighter strike state machine: idle -> startup -> active -> recovery -> idle.
##
## - Phase lengths = strike times x time_scale, time_scale = strike_speed_factor(attribute)
##   x fatigue_time_factor(stamina), fixed when the strike starts. punch_speed drives
##   punches, kick_speed kicks; 90 -> 0.95, 65 -> 1.07 (faster fighters have shorter phases).
## - A strike command is always put into a one-slot buffer (latest wins, expires after
##   BUFFER_TIME). The buffered strike starts as soon as the fighter is free (no strike, no
##   stun) or early inside the last `cancel_window x time_scale` seconds of recovery (combo
##   cancel). So an idle fighter starts it in the same step.
## - Body level is taken from commands.body_level at the time the key was pressed.
## - A strike that starts in a step has already advanced by that step's dt
##   (prev_elapsed = 0, elapsed = dt), so a phase lasting N steps really lasts N steps.
## - Starting a strike costs stamina (StaminaSystem.strike_stamina_cost).
##
## Pure static functions, no allocations.

## Buffered strike expires after this many seconds.
const BUFFER_TIME := 0.3
## strike_speed_factor = REF_FACTOR - (attr - REF_ATTR) x SLOPE: 65 -> 1.07, 90 -> 0.95.
const REF_ATTR := 65.0
const REF_FACTOR := 1.07
const SLOPE := 0.0048
const MIN_FACTOR := 0.85
const MAX_FACTOR := 1.25


## Attribute speed -> phase duration multiplier.
static func strike_speed_factor(speed_attr: float) -> float:
	var f := REF_FACTOR - (speed_attr - REF_ATTR) * SLOPE
	return clampf(f, MIN_FACTOR, MAX_FACTOR)


## Full time scale for a strike started now.
static func strike_time_scale(def: Dictionary, s: FighterCombatState) -> float:
	var attr: float = s.attributes.punch_speed if def.kind == &"punch" else s.attributes.kick_speed
	return strike_speed_factor(attr) * StaminaSystem.fatigue_time_factor(s.stamina) * (1.0 + DamageSystem.ROCKED_SLOW if s.rocked else 1.0)


## World-space hit-sphere centre of a strike at active progress p (0..1).
static func strike_sphere_position(def: Dictionary, body_level: bool, p: float, m: FighterMovement,
		height_scale: float) -> Vector3:
	var from: Vector3 = def.from
	var to: Vector3 = def.to
	var lx := from.x + (to.x - from.x) * p
	var ly := from.y + (to.y - from.y) * p
	var lz := from.z + (to.z - from.z) * p
	if body_level:
		ly += float(def.body_drop)
	return HitDetection.local_to_world(m.x, m.z, m.yaw, lx, ly, lz, height_scale)


## Start a strike now (no checks). Costs stamina and resets the regen delay.
static func start_strike(s: FighterCombatState, id: StringName, body_level: bool) -> void:
	var def: Dictionary = StrikeData.STRIKES[id]
	s.time_scale = strike_time_scale(def, s)
	s.strike = id
	s.def = def
	s.level = StrikeData.strike_level(def, body_level)
	s.phase = &"startup"
	s.elapsed = 0.0
	s.prev_elapsed = 0.0
	s.has_hit = false
	s.fallback_pending = false
	var st := s.stamina - StaminaSystem.strike_stamina_cost(def, s.attributes.stamina)
	s.stamina = 0.0 if st < 0.0 else st
	s.regen_delay = StaminaSystem.REGEN_DELAY


## Abort the current strike (e.g. hit cleanly during startup).
static func interrupt_strike(s: FighterCombatState) -> void:
	s.strike = &""
	s.def = FighterCombatState.NO_DEF
	s.phase = &"startup"
	s.elapsed = 0.0
	s.prev_elapsed = 0.0
	s.has_hit = false
	s.fallback_pending = false


## Whether the buffered strike may start now.
static func can_start_queued(s: FighterCombatState) -> bool:
	if s.hitstun > 0.0 or s.blockstun > 0.0:
		return false
	if s.strike == &"":
		return true
	var def := s.def
	var cancel_window: float = def.cancel_window
	if cancel_window <= 0.0 or s.phase != &"recovery":
		return false
	var total := StrikeData.strike_duration(def, s.time_scale)
	return total - s.elapsed <= cancel_window * s.time_scale + 1e-9


## Advance one fixed step: save previous values, stun timers, current strike, consume the
## strike command into the buffer and start the buffered strike when allowed.
static func step_strike_machine(s: FighterCombatState, dt: float, cmd: CombatCommands) -> void:
	s.prev_elapsed = s.elapsed
	s.prev_last_hit_age = s.last_hit_age
	s.last_hit_age += dt
	if s.hitstun > 0.0:
		s.hitstun = maxf(0.0, s.hitstun - dt)
	if s.blockstun > 0.0:
		s.blockstun = maxf(0.0, s.blockstun - dt)

	if s.strike != &"":
		s.elapsed += dt
		var total := StrikeData.strike_duration(s.def, s.time_scale)
		if s.elapsed >= total - 1e-9:
			interrupt_strike(s)
		else:
			s.phase = StrikeData.phase_at(s.def, s.time_scale, s.elapsed)

	if s.queued != &"":
		s.queued_age += dt
		if s.queued_age > BUFFER_TIME:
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
