class_name EvadeSystem
extends RefCounted
## Head movement: slips, duck and lean back. Pure static functions, no allocations.
##
## - An evade moves the upper body off the line for LENGTH seconds (weight() ramps in, holds,
##   ramps out). The hurt volumes move with it (HurtProxy.apply_evade) and the animation shows
##   the same shift, so a strike misses because the head is really somewhere else: slips beat
##   straight punches, a duck beats hooks and head kicks, a lean back beats what is thrown at
##   the end of its reach. Body shots and leg kicks still land.
## - While evading the guard is down, and a clean hit counts as a counter (ducking into an
##   uppercut hurts).
## - A head strike that would have landed without the evade opens a counter window for the
##   defender (COUNTER_WINDOW): the next strike started in it is faster and counts as a counter.

const KINDS: Array[StringName] = [&"slip_l", &"slip_r", &"duck", &"lean"]
## Ramp in, hold until, total length (s).
const RAMP_IN := 0.08
const HOLD_END := 0.3
const LENGTH := 0.48
## Head shift at full weight, body frame at height scale 1 (x = fighter's left, z = forward).
const HEAD_SHIFT := {
	&"slip_l": Vector3(0.33, -0.09, 0.03), &"slip_r": Vector3(-0.33, -0.09, 0.03),
	&"duck": Vector3(0.0, -0.36, 0.10), &"lean": Vector3(0.0, -0.08, -0.35),
}
## Share of the head shift at the chest and at the hips.
const CHEST_SHARE := 0.62
const HIP_SHARE := 0.25
## The hips carry most of a duck (the knees bend).
const DUCK_HIP_SHARE := 0.75

const STAMINA_COST := 3.0
## Earliest strike out of an evade (s after its start), and the gap before the next evade: at 0
## stamina COOLDOWN_TIRED longer.
const STRIKE_FROM := 0.16
const COOLDOWN := 0.35
const COOLDOWN_TIRED := 0.35
## After an evade that made a strike miss.
const COOLDOWN_HIT := 0.05
## A stunned fighter may start an evade this long (s) before the stun ends (rolls with the shot).
const STUN_LEEWAY := 0.1
## The slipped striker stays off balance this long after the strike.
const OFF_BALANCE := 0.16
## A pressed evade waits this long for the fighter to become free.
const BUFFER_TIME := 0.15
const MOVE_MUL := 0.45

## Counter after a successful evade: window (s) and speed-up of the strike thrown in it.
const COUNTER_WINDOW := 0.8
const COUNTER_TIME_MUL := 0.8


## 0..1 how far the upper body is off the line, `t` seconds after the start.
static func weight(t: float) -> float:
	if t <= 0.0 or t >= LENGTH:
		return 0.0
	if t < RAMP_IN:
		return smoothstep(0.0, RAMP_IN, t)
	if t <= HOLD_END:
		return 1.0
	return 1.0 - smoothstep(HOLD_END, LENGTH, t)


## Evade towards a direction in the fighter's frame (forward, left): the head goes where the
## stick points. Towards the opponent = duck in, away = lean back, sideways = slip.
static func kind_for(forward: float, left: float) -> StringName:
	if absf(forward) > absf(left):
		return &"duck" if forward > 0.0 else &"lean"
	return &"slip_l" if left >= 0.0 else &"slip_r"


## Gap after an evade that made nothing miss.
static func cooldown(stamina: float) -> float:
	return COOLDOWN + COOLDOWN_TIRED * StaminaSystem.fatigue_level(stamina)


static func can_start(s: FighterCombatState) -> bool:
	return s.strike == &"" and s.hitstun <= STUN_LEEWAY and s.off_balance <= 0.0 and s.blockstun <= 0.0 and s.evade_cooldown <= 0.0 \
			and not DamageSystem.incapacitated(s)


## One fixed step: timers, the buffered command and the start of an evade. `locked` = the
## grapple system owns the fighter (or the fight is over).
static func step(s: FighterCombatState, dt: float, cmd: CombatCommands, locked: bool) -> void:
	s.prev_evade_time = s.evade_time
	s.counter_window = maxf(0.0, s.counter_window - dt)
	s.evade_cooldown = maxf(0.0, s.evade_cooldown - dt)
	if s.evade != &"":
		s.evade_time += dt
		if s.evade_time >= LENGTH or locked or DamageSystem.is_down(s):
			clear(s)
			s.evade_cooldown = COOLDOWN_HIT if s.evade_hit else cooldown(s.stamina)
	if cmd.evade != &"":
		s.queued_evade = cmd.evade
		s.queued_evade_age = 0.0
		cmd.evade = &""
		cmd.evade_grapple = &""
	elif s.queued_evade != &"":
		s.queued_evade_age += dt
		if s.queued_evade_age > BUFFER_TIME:
			s.queued_evade = &""
	if locked:
		s.queued_evade = &""
	if s.queued_evade != &"" and s.evade == &"" and can_start(s):
		s.evade = s.queued_evade
		s.queued_evade = &""
		s.evade_time = dt
		s.evade_hit = false
		s.hitstun = 0.0
		s.prev_evade_time = 0.0
		s.stamina = maxf(0.0, s.stamina - STAMINA_COST)
		s.regen_delay = maxf(s.regen_delay, StaminaSystem.REGEN_DELAY * 0.5)


static func clear(s: FighterCombatState) -> void:
	s.evade = &""
	s.evade_time = 0.0
	s.prev_evade_time = 0.0


## Off the line far enough that the evade rules (no guard, counter hits) apply.
static func is_evading(s: FighterCombatState) -> bool:
	return s.evade != &"" and weight(s.evade_time) > 0.3
