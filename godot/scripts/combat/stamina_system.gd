class_name StaminaSystem
extends RefCounted
## Stamina: strike costs, recovery, and what an emptying tank takes away. Pure static functions and
## constants, no allocations. The same rules for the player and for the AI.
##
## Three steps (master specification, part 7), joined by straight lines so that nothing jumps:
##   under 50  tired: a little less behind strikes, leaps, takedowns and moves on the ground
##   under 25  out of breath: strikes are slower and no longer flow into combinations, the feet get
##             going more slowly, the breath comes back later and more slowly, the guard sinks
##   under 10  empty: half the power, hardly a sprint left, short leaps, weak takedowns and chokes
## Nothing is ever switched off: at 0 stamina every action still works, only slower and weaker.
##
## Nobody can be emptied by many light strikes: what a strike takes out of the defender's tank
## (on his guard or clean to the body) goes by its real force, and one weaker than
## DamageSystem.KO_MIN_DAMAGE neither pushes him below LIGHT_FLOOR nor interrupts his recovery.

const MAX := 100.0
## The three steps.
const TIRED := 50.0
const SPENT := 25.0
const EMPTY := 10.0

# What is left at 50, 25, 10 and 0 stamina (curve()); above 50 everything is as when fresh.
## Damage and stun of a strike, by the stamina when it starts (FighterCombatState.power).
const POWER: Array[float] = [1.0, 0.85, 0.65, 0.5]
## Length of a strike.
const STRIKE_TIME: Array[float] = [1.0, 1.0, 1.2, 1.4]
## Leaps, takedowns, moves on the ground.
const BURST: Array[float] = [1.0, 0.9, 0.7, 0.4]
## Squeeze of a choke.
const GRIP: Array[float] = [1.0, 0.95, 0.75, 0.5]
## Extra speed of the fast movement (0 = walking speed).
const SPRINT: Array[float] = [1.0, 1.0, 0.6, 0.0]
## Acceleration and top speed of the feet.
const ACCEL: Array[float] = [1.0, 1.0, 0.75, 0.55]
const MOVE: Array[float] = [1.0, 1.0, 0.92, 0.8]
## Recovery per second, and the pause before it starts.
const BREATH: Array[float] = [1.0, 1.0, 0.7, 0.5]
const BREATH_PAUSE: Array[float] = [1.0, 1.0, 1.5, 2.0]

## Regen per second before the recovery attribute modifier.
const REGEN_PER_SECOND := 8.0
## Seconds without regen after throwing a strike or blocking a hard one.
const REGEN_DELAY := 0.6
## Regen multiplier at full guard weight (lerped by guard weight).
const GUARD_REGEN_MUL := 0.4
## Drain per second while moving fast; no regen while draining.
const FAST_MOVE_DRAIN := 3.0
## Horizontal speed (m/s) above which the fighter counts as moving fast (normal top speed is 2.2).
const FAST_MOVE_SPEED := 2.4
## Defender stamina loss on a clean body hit, x health damage.
const BODY_HIT_DRAIN := 0.8
## Light strikes leave the defender this much.
const LIGHT_FLOOR := SPENT


## Value of a curve (its values at 50, 25, 10 and 0 stamina) with straight lines between them.
static func curve(c: Array[float], stamina: float) -> float:
	if stamina >= TIRED:
		return c[0]
	if stamina >= SPENT:
		return lerpf(c[1], c[0], (stamina - SPENT) / (TIRED - SPENT))
	if stamina >= EMPTY:
		return lerpf(c[2], c[1], (stamina - EMPTY) / (SPENT - EMPTY))
	return lerpf(c[3], c[2], maxf(0.0, stamina) / EMPTY)


## 0 while there is breath left, 1 at 0 stamina.
static func fatigue_level(stamina: float) -> float:
	return clampf((SPENT - stamina) / SPENT, 0.0, 1.0)


## Stamina cost of starting a strike: stamina_cost x (1.15 - stamina_attr/100 x 0.3).
static func strike_stamina_cost(def: Dictionary, stamina_attr: float) -> float:
	return float(def.stamina_cost) * (1.15 - (stamina_attr / 100.0) * 0.3)


## Pays for an action. The breath comes back only after a pause.
static func spend(s: FighterCombatState, amount: float) -> void:
	s.stamina = maxf(0.0, s.stamina - amount)
	s.regen_delay = regen_delay(s.stamina)


## Seconds without recovery after an action that ends with this much stamina.
static func regen_delay(stamina: float) -> float:
	return REGEN_DELAY * curve(BREATH_PAUSE, stamina)


## A strike of this much damage (before the guard takes its share) is a hard one.
static func is_hard(force: float) -> bool:
	return force >= DamageSystem.KO_MIN_DAMAGE


## Takes `amount` out of the tank of a fighter who was hit with `force` damage.
static func drain(s: FighterCombatState, amount: float, force: float) -> void:
	var least := 0.0 if is_hard(force) else minf(s.stamina, LIGHT_FLOOR)
	s.stamina = maxf(least, s.stamina - amount)


## Regen per second given the stamina, the recovery attribute, the guard weight (0..1) and whether
## a strike is in progress (no regen while striking).
static func stamina_regen_rate(stamina: float, recovery_attr: float, guard_weight: float, striking: bool) -> float:
	if striking:
		return 0.0
	var guard_mul := 1.0 - (1.0 - GUARD_REGEN_MUL) * guard_weight
	return REGEN_PER_SECOND * FighterAttributes.attribute_modifier(recovery_attr) * guard_mul * curve(BREATH, stamina)


## Advance stamina by one step: delay countdown, regen or fast-movement drain, clamp to
## [0, max]. `s` is a FighterCombatState (stamina, max_stamina, regen_delay).
static func step_stamina(s: FighterCombatState, dt: float, recovery_attr: float, guard_weight: float,
		striking: bool, moving_fast: bool) -> void:
	var st := s.stamina
	if moving_fast:
		st -= FAST_MOVE_DRAIN * dt
	elif s.regen_delay <= 0.0:
		st += stamina_regen_rate(st, recovery_attr, guard_weight, striking) * dt
	if s.regen_delay > 0.0:
		s.regen_delay = maxf(0.0, s.regen_delay - dt)
	s.stamina = 0.0 if st < 0.0 else (s.max_stamina if st > s.max_stamina else st)
