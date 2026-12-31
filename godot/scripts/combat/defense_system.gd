class_name DefenseSystem
extends RefCounted
## Blocking and defence. Pure static functions and constants, no allocations.
##
## - Guard weight ramps 0 -> 1 in GUARD_UP_TIME while block is held (and the fighter is not
##   striking and not in hitstun), and 1 -> 0 in GUARD_DOWN_TIME otherwise.
## - A strike is blocked if, at impact, guard weight >= BLOCK_THRESHOLD, the defender is not
##   throwing a strike, the zone is head or body (leg kicks are never blocked by the guard),
##   and the attacker is within +-BLOCK_ARC_DEG of the defender's facing.
## - Blocked: health damage x CHIP, defender stamina -(damage x BLOCK_STAMINA_MUL, see
##   StaminaSystem.drain), blockstun instead of hitstun, no counter bonus.
## - Out of breath the arms sink (GUARD_CAP) and more gets through (CHIP); it stays a guard.

const GUARD_UP_TIME := 0.08
const GUARD_DOWN_TIME := 0.1
const BLOCK_THRESHOLD := 0.5
const BLOCK_ARC_DEG := 75.0
## Damage that gets through, and highest guard weight, at 50, 25, 10 and 0 stamina
## (StaminaSystem.curve).
const CHIP: Array[float] = [0.15, 0.15, 0.25, 0.35]
const GUARD_CAP: Array[float] = [1.0, 1.0, 0.9, 0.75]
const BLOCK_STAMINA_MUL := 0.6
## Movement speed multiplier at full guard (lerped by guard weight).
const GUARD_MOVE_MUL := 0.75

static var _cos_block_arc: float = cos(deg_to_rad(BLOCK_ARC_DEG))


## Ramp the guard weight one step towards 1 (held) or 0 (released).
static func step_guard(weight: float, held: bool, dt: float) -> float:
	if held:
		var w := weight + dt / GUARD_UP_TIME
		return 1.0 if w > 1.0 else w
	var w2 := weight - dt / GUARD_DOWN_TIME
	return 0.0 if w2 < 0.0 else w2


## True if a point (attacker position) lies within +-BLOCK_ARC_DEG of the defender's facing.
static func is_in_front(def_x: float, def_z: float, def_yaw: float, px: float, pz: float) -> bool:
	var dx := px - def_x
	var dz := pz - def_z
	var length := sqrt(dx * dx + dz * dz)
	if length < 1e-6:
		return true
	return (dx * sin(def_yaw) + dz * cos(def_yaw)) / length >= _cos_block_arc


## Whether the guard stops a strike to `zone`.
static func is_blocked(guard_weight: float, defender_striking: bool, zone: StringName, def_x: float,
		def_z: float, def_yaw: float, att_x: float, att_z: float) -> bool:
	if zone == &"legs" or defender_striking or guard_weight < BLOCK_THRESHOLD:
		return false
	return is_in_front(def_x, def_z, def_yaw, att_x, att_z)


## Damage multiplier from the defender's zone defence: 1.15 - defence/100 x 0.35.
static func defence_factor(attrs: Dictionary, zone: StringName) -> float:
	var d: float
	if zone == &"head":
		d = attrs.head_defense
	elif zone == &"body":
		d = attrs.body_defense
	else:
		d = attrs.leg_defense
	return 1.15 - (d / 100.0) * 0.35
