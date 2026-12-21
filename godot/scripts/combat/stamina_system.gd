class_name StaminaSystem
extends RefCounted
## Stamina: strike costs, regeneration, fast-movement drain and fatigue penalties.
##
## Pure static functions and constants, no allocations. Fatigue starts below
## FATIGUE_THRESHOLD stamina and grows linearly to its maximum at 0 stamina:
##   - strikes get up to 25 % slower      (fatigue_time_factor   1.0 -> 1.25)
##   - strikes do up to 25 % less damage  (fatigue_damage_factor 1.0 -> 0.75)
##   - movement gets up to 20 % slower    (fatigue_move_factor   1.0 -> 0.80)

const MAX := 100.0
## Below this, fatigue penalties start.
const FATIGUE_THRESHOLD := 25.0
## Max strike slow-down at 0 stamina (+25 % phase durations).
const FATIGUE_MAX_SLOW := 0.25
## Max damage loss at 0 stamina (-25 %).
const FATIGUE_MAX_DAMAGE_LOSS := 0.25
## Max movement speed loss at 0 stamina (-20 %).
const FATIGUE_MAX_MOVE_LOSS := 0.2
## Regen per second before the recovery attribute modifier.
const REGEN_PER_SECOND := 8.0
## Seconds without regen after throwing a strike or blocking a hit.
const REGEN_DELAY := 0.6
## Regen multiplier at full guard weight (lerped by guard weight).
const GUARD_REGEN_MUL := 0.4
## Drain per second while moving fast; no regen while draining.
const FAST_MOVE_DRAIN := 3.0
## Horizontal speed (m/s) above which the fighter counts as moving fast (normal top speed is 2.0).
const FAST_MOVE_SPEED := 2.1
## Defender stamina loss on a clean body hit, x health damage.
const BODY_HIT_DRAIN := 0.8


## Stamina cost of starting a strike: stamina_cost x (1.15 - stamina_attr/100 x 0.3).
static func strike_stamina_cost(def: Dictionary, stamina_attr: float) -> float:
	return float(def.stamina_cost) * (1.15 - (stamina_attr / 100.0) * 0.3)


## 0 at/above the fatigue threshold, 1 at 0 stamina.
static func fatigue_level(stamina: float) -> float:
	var f := (FATIGUE_THRESHOLD - stamina) / FATIGUE_THRESHOLD
	return 0.0 if f <= 0.0 else (1.0 if f >= 1.0 else f)


## Strike duration multiplier from fatigue (>= 1).
static func fatigue_time_factor(stamina: float) -> float:
	return 1.0 + FATIGUE_MAX_SLOW * fatigue_level(stamina)


## Strike damage multiplier from the attacker's fatigue (<= 1).
static func fatigue_damage_factor(stamina: float) -> float:
	return 1.0 - FATIGUE_MAX_DAMAGE_LOSS * fatigue_level(stamina)


## Movement speed multiplier from fatigue (<= 1).
static func fatigue_move_factor(stamina: float) -> float:
	return 1.0 - FATIGUE_MAX_MOVE_LOSS * fatigue_level(stamina)


## Regen per second given the recovery attribute, guard weight (0..1) and whether a strike
## is in progress (no regen while striking).
static func stamina_regen_rate(recovery_attr: float, guard_weight: float, striking: bool) -> float:
	if striking:
		return 0.0
	var guard_mul := 1.0 - (1.0 - GUARD_REGEN_MUL) * guard_weight
	return REGEN_PER_SECOND * FighterAttributes.attribute_modifier(recovery_attr) * guard_mul


## Advance stamina by one step: delay countdown, regen or fast-movement drain, clamp to
## [0, max]. `s` is a FighterCombatState (stamina, max_stamina, regen_delay).
static func step_stamina(s: FighterCombatState, dt: float, recovery_attr: float, guard_weight: float,
		striking: bool, moving_fast: bool) -> void:
	var st := s.stamina
	if moving_fast:
		st -= FAST_MOVE_DRAIN * dt
	elif s.regen_delay <= 0.0:
		st += stamina_regen_rate(recovery_attr, guard_weight, striking) * dt
	if s.regen_delay > 0.0:
		s.regen_delay = maxf(0.0, s.regen_delay - dt)
	s.stamina = 0.0 if st < 0.0 else (s.max_stamina if st > s.max_stamina else st)
