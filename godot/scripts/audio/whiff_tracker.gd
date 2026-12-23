class_name WhiffTracker
extends RefCounted
## Strike swoosh and near-miss "ooh" from the per-fighter strike state, so CombatSystem needs
## no new event. Call step() for both fighters after CombatSystem.post_step and after the
## step's events went to FightAudio:
## - When a standing strike enters its active phase, the swoosh starts (a real swish comes
##   just before the impact). If the strike connects in that same step, nothing plays.
##   If it connects later, FightAudio cuts the swoosh on the hit / blocked event, so a
##   swoosh never plays over an impact.
## - When the active phase ends without contact, the closest gap between the strike sphere
##   and the target's hurt volume decides the near miss (<= NEAR_MISS metres).
## Grapple strikes are not tracked (they run inside GrappleSystem, combat.strike is empty).

const NEAR_MISS := 0.25
const PATH_SAMPLES := 9

var swings := 0
var whiffs := 0
var near_misses := 0
## Gap of the last whiff (metres; tests, tuning).
var last_gap := INF

var _strike: Array[StringName] = [&"", &""]
var _last_elapsed := PackedFloat32Array([0.0, 0.0])
var _swung := PackedByteArray([0, 0])
var _done := PackedByteArray([0, 0])
var _vol := HurtVolumes.new()
var _cp := ClosestPair.new()


func reset() -> void:
	for i in 2:
		_strike[i] = &""
		_last_elapsed[i] = 0.0
		_swung[i] = 0
		_done[i] = 0
	swings = 0
	whiffs = 0
	near_misses = 0
	last_gap = INF


## i = attacker index (0 / 1); att, dfd = combatants; audio may be null (tests).
func step(i: int, att: Variant, dfd: Variant, audio: FightAudio) -> void:
	var s: FighterCombatState = att.combat
	if s.strike == &"":
		_strike[i] = &""
		return
	if s.strike != _strike[i] or s.elapsed < _last_elapsed[i]:  # a new strike (or a chained repeat)
		_strike[i] = s.strike
		_swung[i] = 0
		_done[i] = 0
	_last_elapsed[i] = s.elapsed
	if _done[i] == 1:
		return
	var def := s.def
	var t0: float = float(def.startup) * s.time_scale
	var t1: float = (float(def.startup) + float(def.active)) * s.time_scale
	if _swung[i] == 0 and s.elapsed >= t0:
		_swung[i] = 1
		if s.has_hit:
			_done[i] = 1  # connected at once: the impact alone
			return
		swings += 1
		if audio != null:
			var am: FighterMovement = att.movement
			var pos := StrikeSystem.strike_sphere_position(def, s.level == &"body", 0.0, am, att.height_scale)
			audio.swing(i, pos, def.kind == &"kick")
	if s.has_hit:
		_done[i] = 1
		return
	if _swung[i] == 1 and s.elapsed >= t1:
		_done[i] = 1
		whiffs += 1
		last_gap = gap(s, att, dfd)
		if last_gap <= NEAR_MISS:
			near_misses += 1
			if audio != null:
				audio.near_miss()


## Closest distance between the strike sphere's active path and the surface of the volume
## it aimed at (head strikes: head or torso; body: torso; legs: legs). <= 0 = touching.
func gap(s: FighterCombatState, att: Variant, dfd: Variant) -> float:
	var def := s.def
	var body := s.level == &"body"
	_vol.update_combatant(dfd, att)  # same body-shaped volumes as the hit test
	var am: FighterMovement = att.movement
	var r: float = def.hit_radius
	var zone: StringName = def.zone
	var best := INF
	for k in PATH_SAMPLES:
		var p := StrikeSystem.strike_sphere_position(def, body, float(k) / (PATH_SAMPLES - 1), am, att.height_scale)
		# Same volumes, radii and aim as HitDetection.test_strike.
		var d := HitDetection.surface_gap(_vol, &"legs" if zone == &"legs" else (&"body" if body or zone == &"body" else &"head"),
				p, 0.0, Vector3(am.x, 0.0, am.z))
		best = minf(best, d - r)
	return best


func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	HitDetection.closest_segment_point(_cp, a, b, p)
	return p.distance_to(_cp.a)
