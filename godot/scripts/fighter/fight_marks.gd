class_name FightMarks
extends RefCounted
## The marks a fight leaves on a fighter: red skin where he was hit, bruises and swelling where he
## was hit again and again, more sweat the longer and harder he works. Presentation only: it is
## fed with the combat events and never read by the simulation. No blood and no open cuts.
##
## Every clean hit lands in one region. Its redness is there at once and fades; the damage of the
## region adds up (`wear`) and stays for the rest of the fight. The skin shader draws both with the
## region sheets of tools/marks/bake_marks.gd.

enum Region { EYE_L, EYE_R, NOSE, MOUTH, SIDE_L, SIDE_R, JAW_L, JAW_R, RIBS_L, RIBS_R, BELLY, CHEST, THIGH_L, THIGH_R, ARM_L, ARM_R }
const REGIONS := 16

## Damage after which a region is as marked as it gets.
const FULL_HEAD := 45.0
const FULL_BODY := 45.0
const FULL_LEG := 38.0
## Forearms take the blocked hits (their damage is small).
const FULL_ARM := 70.0

## Redness of a fresh hit at no damage (a blocked one: FRESH_ARM, on the forearm). It is full at
## FRESH_DAMAGE or more, and half of it is gone after FRESH_HALF seconds.
const FRESH_MIN := 0.50
const FRESH_ARM := 0.30
const FRESH_DAMAGE := 12.0
const FRESH_HALF := 14.0
## Lasting redness, the wear at which it is all there, and the wear at which a bruise begins.
const RED_LASTING := 0.90
const RED_FULL := 0.28
const BRUISE_FROM := 0.22

## Sweat of a rested fighter, per second at full and at no stamina, and the most of it.
const SWEAT_START := 0.35
const SWEAT_RATE := Vector2(0.0022, 0.0075)
const SWEAT_MAX := 1.0

## Where a strike lands on the head: the next region of the list with every clean hit he takes. `_L`
## stands for the side it came from.
const HEAD := {
	&"jab": [Region.NOSE, Region.EYE_L, Region.MOUTH, Region.EYE_L],
	&"cross": [Region.EYE_L, Region.NOSE, Region.JAW_L],
	&"superman": [Region.NOSE, Region.EYE_L],
	&"lead_hook": [Region.SIDE_L, Region.JAW_L, Region.EYE_L],
	&"rear_hook": [Region.SIDE_L, Region.EYE_L, Region.JAW_L],
	&"uppercut": [Region.MOUTH, Region.NOSE, Region.JAW_L],
	&"elbow": [Region.EYE_L, Region.SIDE_L],
	&"g_elbow": [Region.EYE_L, Region.SIDE_L],
	&"front_kick": [Region.MOUTH],
	&"head_kick": [Region.SIDE_L, Region.JAW_L],
	&"spin_kick": [Region.SIDE_L, Region.JAW_L],
}
const HEAD_OTHER: Array = [Region.SIDE_L, Region.EYE_L, Region.JAW_L, Region.NOSE]
## Straight strikes to the body; all others land on the ribs of the side they came from.
const BODY_FRONT: Array[StringName] = [&"jab", &"cross", &"uppercut", &"superman", &"front_kick", &"spin_kick", &"knee"]
## A body hit above this height (m, standing) was meant for the head: it lands on the chest.
const CHEST_HEIGHT := 1.24
## Below this `side` a hit came from straight ahead (clinch, ground): the sides take turns.
const FRONT := 0.15

## Redness now and lasting damage per region, 0..1.
var fresh := PackedFloat32Array()
var wear := PackedFloat32Array()
var sweat := SWEAT_START


func _init() -> void:
	fresh.resize(REGIONS)
	wear.resize(REGIONS)


func reset() -> void:
	fresh.fill(0.0)
	wear.fill(0.0)
	sweat = SWEAT_START


## A hit he took (events &"hit" and &"blocked"); `state` is his own, just after it.
func on_hit(e: CombatEvent, state: FighterCombatState) -> void:
	var standing := state.down_state == &"" and state.g_state == &""
	add(region(e.type == &"blocked", e.strike, e.zone, state.last_hit_side, state.last_hit_leg, state.last_hit_seq,
			e.position.y if standing else 0.0), e.damage)


## Region a hit marks. `side` > 0: it came from his left; `n` counts the clean hits he took.
static func region(blocked: bool, strike: StringName, zone: StringName, side: float, leg: int, n: int, height: float) -> int:
	var right := (1 if side < 0.0 else 0) if absf(side) > FRONT else (n / 2) % 2
	if blocked:
		return Region.ARM_L + right
	if zone == &"legs":
		return Region.THIGH_R if leg == 1 else Region.THIGH_L
	if zone == &"body":
		if height > CHEST_HEIGHT:
			return Region.CHEST
		return Region.BELLY if BODY_FRONT.has(strike) else Region.RIBS_L + right
	var list: Array = HEAD.get(strike, HEAD_OTHER)
	var r: int = list[n % list.size()]
	return r if r == Region.NOSE or r == Region.MOUTH else r + right


func add(r: int, damage: float) -> void:
	if damage <= 0.0:
		return
	var full := FULL_HEAD if r < Region.RIBS_L else (FULL_BODY if r < Region.THIGH_L else (FULL_LEG if r < Region.ARM_L else FULL_ARM))
	wear[r] = minf(1.0, wear[r] + damage / full)
	var from := FRESH_MIN if r < Region.ARM_L else FRESH_ARM
	fresh[r] = maxf(fresh[r], lerpf(from, 1.0, minf(1.0, damage / FRESH_DAMAGE)))


## Once per drawn frame, `stamina` 0..1.
func update(delta: float, stamina: float) -> void:
	sweat = minf(SWEAT_MAX, sweat + delta * lerpf(SWEAT_RATE.y, SWEAT_RATE.x, stamina))
	var keep := exp(-delta * log(2.0) / FRESH_HALF)
	for r in REGIONS:
		fresh[r] *= keep


## Redness and bruise of a region as drawn, 0..1.
func red(r: int) -> float:
	return maxf(fresh[r], RED_LASTING * minf(1.0, wear[r] / RED_FULL))


func bruise(r: int) -> float:
	return smoothstep(BRUISE_FROM, 1.0, wear[r])
