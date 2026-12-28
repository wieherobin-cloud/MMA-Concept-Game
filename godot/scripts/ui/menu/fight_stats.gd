class_name FightStats
extends RefCounted
## Counts the per-fighter numbers of the results screen. Optional helper for Game:
##   reset() at every fight start,
##   sample(red.combat, blue.combat) once per physics step (counts strikes thrown),
##   sample_control(dt, grapple) once per physics step (time on top on the ground),
##   record(e) for every CombatEvent,
##   to_dict(...) -> the Dictionary for MainMenu.show_results().
##
## Results Dictionary (MainMenu.show_results), every key optional:
##   winner: int          0 = red, 1 = blue, -1 = no winner (draw / stopped)
##   method: StringName   &"ko", &"tko", &"submission", &"decision", ...
##   finish: String       finishing move ("Head kick", "Rear-naked choke")
##   round: int           1-based round number (default 1)
##   time: float          seconds into the round
##   verdict: String      after a decision: "Unanimous decision", "Majority draw", ...
##   judges: Array        after a decision: per judge an Array[Vector2i] with (red, blue) per round
##   red_id, blue_id: StringName   FighterAttributes.ARCHETYPES keys (names come from there)
##   red_name, blue_name: String   override the names
##   red, blue: Dictionary per corner, int values:
##     thrown     strikes started by this fighter
##     landed     strikes of this fighter that hit (CombatEvent &"hit", stand-up and ground)
##     blocked    strikes of the OPPONENT that this fighter blocked (CombatEvent &"blocked")
##     takedowns  successful takedowns by this fighter (CombatEvent &"takedown")
##     knockdowns knockdowns scored by this fighter (CombatEvent &"knockdown")
##     submissions chokes locked in by this fighter (CombatEvent &"choke")
##     control    seconds on top on the ground (float)

const KEYS: Array[String] = ["thrown", "landed", "blocked", "takedowns", "knockdowns", "submissions", "control"]

var red := {}
var blue := {}
var _last_strike: Array[StringName] = [&"", &""]
var _last_elapsed: Array[float] = [0.0, 0.0]


func _init() -> void:
	reset()


static func empty_corner() -> Dictionary:
	return {"thrown": 0, "landed": 0, "blocked": 0, "takedowns": 0, "knockdowns": 0, "submissions": 0, "control": 0.0}


func reset() -> void:
	red = empty_corner()
	blue = empty_corner()
	_last_strike = [&"", &""]
	_last_elapsed = [0.0, 0.0]


func corner(i: int) -> Dictionary:
	return red if i == 0 else blue


## `a` / `b`: objects with `strike: StringName` and `elapsed: float` (FighterCombatState).
## A new strike = a strike id appears or changes, or its elapsed time restarts.
func sample(a: Object, b: Object) -> void:
	_sample_one(0, a)
	_sample_one(1, b)


func _sample_one(i: int, c: Object) -> void:
	if c == null:
		return
	var s: StringName = c.get(&"strike")
	var el: float = c.get(&"elapsed")
	if s != &"" and (s != _last_strike[i] or el < _last_elapsed[i]):
		corner(i).thrown += 1
	_last_strike[i] = s
	_last_elapsed[i] = el


func sample_control(dt: float, g: GrappleSystem) -> void:
	if g.top >= 0 and GrappleData.is_ground_state(g.state) and g.in_play and not g.fight_over:
		corner(g.top).control += dt


## `e`: CombatEvent (type, attacker 0/1).
func record(e: Object) -> void:
	var att: int = e.get(&"attacker")
	var type: StringName = e.get(&"type")
	match type:
		&"hit":
			corner(att).landed += 1
		&"blocked":
			corner(1 - att).blocked += 1
		&"takedown":
			corner(att).takedowns += 1
		&"knockdown":
			corner(att).knockdowns += 1
		&"choke":
			corner(att).submissions += 1


func to_dict(winner: int, method: StringName, finish: String, time: float,
		red_id: StringName, blue_id: StringName, round_no: int = 1) -> Dictionary:
	return {
		"winner": winner, "method": method, "finish": finish, "round": round_no, "time": time,
		"red_id": red_id, "blue_id": blue_id, "red": red.duplicate(), "blue": blue.duplicate(),
	}
