class_name Scorecard
extends RefCounted
## What the three judges write down (master specification part 11, unified rules of MMA).
## They look at what works, never at how many strikes are thrown or landed:
##   striking     the damage of clean hits (head in full, body and legs less), and more for a
##                hit that hurts. Blocked strikes count nothing.
##   grappling    takedowns, better positions, reversals, and the time in a good position, but
##                only while the top fighter works there.
##   knockdowns
##   submissions  a locked choke, and how close it came to the tap.
## Defence scores nothing. A round is 10-9 for the better fighter, 10-8 when it was one-sided
## and did real damage, 10-10 only when nothing at all separates the two.
##
## FightManager calls record() for every CombatEvent and sample() once per step of a round,
## end_round() after the bell and decide() after the last round.

const JUDGES := 3
const STRIKING := 0
const GRAPPLING := 1
const KNOCKDOWNS := 2
const SUBMISSIONS := 3
const CATEGORIES := 4

## Points are in units of damage: a clean cross to the head is worth about 7.
const ZONE_VALUE := {&"head": 1.0, &"body": 0.8, &"legs": 0.6}
const HURT := 6.0
const STUNNED := 3.0
const KNOCKDOWN := 20.0
const TAKEDOWN := 5.0
const REVERSAL := 5.0
## Reaching a better position on top (GrappleSystem &"position").
const POSITION := {&"half_guard": 1.5, &"side_control": 3.0, &"mount": 5.0, &"back": 5.0}
## Per second on top, as long as a strike or a better position is less than WORKING s ago.
const CONTROL := {&"guard": 0.05, &"half_guard": 0.1, &"side_control": 0.2, &"mount": 0.35, &"back": 0.35}
const WORKING := 5.0
## A locked choke, and what it is worth on top of that when it goes all the way.
const CHOKE := 6.0
const CHOKE_DEPTH := 14.0

## How much each judge makes of striking, grappling, knockdowns and submissions: the second
## has an eye for striking, the third for grappling. They only differ in close rounds.
const EYES: Array[Array] = [
	[1.0, 1.0, 1.0, 1.0],
	[1.15, 0.8, 1.1, 0.85],
	[0.9, 1.3, 1.0, 1.2],
]
## Below this lead (points) nothing separates them.
const EVEN := 0.1
## 10-8: a lead of at least this many points, the other has at most this share of the winner's
## points, and at least this much of the winner's work was damage (not grappling).
const DOMINANT_LEAD := 75.0
const DOMINANT_SHARE := 0.25
const DOMINANT_DAMAGE := 60.0


## One round: points per category and corner, two numbers for the display, and the scores.
class Tally:
	extends RefCounted
	## Index: category * 2 + corner (0 red, 1 blue).
	var points := PackedFloat32Array()
	var knockdowns := PackedInt32Array([0, 0])
	var chokes := PackedInt32Array([0, 0])
	## Index: judge * 2 + corner. Empty until end_round().
	var scores := PackedInt32Array()

	func _init() -> void:
		points.resize(CATEGORIES * 2)

	func add(category: int, corner: int, value: float) -> void:
		points[category * 2 + corner] += value

	func value(category: int, corner: int) -> float:
		return points[category * 2 + corner]


var tallies: Array[Tally] = []
## Result of decide(): 0 red, 1 blue, -1 a draw, and how it came about.
var winner := -1
var verdict: StringName = &""
var _choke_seen := 0.0


func _init() -> void:
	reset()


func reset() -> void:
	tallies.clear()
	winner = -1
	verdict = &""
	begin_round()


func begin_round() -> void:
	tallies.append(Tally.new())
	_choke_seen = 0.0


## The round that is running (or the last one).
func current() -> Tally:
	return tallies[tallies.size() - 1]


## `top`: GrappleSystem.top after the step (tells a better position from an escape).
func record(e: CombatEvent, top: int) -> void:
	if e.attacker < 0:
		return
	var t := current()
	match e.type:
		&"hit":
			t.add(STRIKING, e.attacker, e.damage * float(ZONE_VALUE.get(e.zone, 1.0)))
		&"rocked", &"body_hurt":
			t.add(STRIKING, e.attacker, HURT)
		&"stunned":
			t.add(STRIKING, e.attacker, STUNNED)
		&"knockdown":
			t.knockdowns[e.attacker] += 1
			t.add(KNOCKDOWNS, e.attacker, KNOCKDOWN)
		&"takedown":
			# Following a downed opponent to the mat lands in side control and is no takedown.
			if e.strike != &"side_control":
				t.add(GRAPPLING, e.attacker, TAKEDOWN)
		&"position":
			if e.attacker == top:
				t.add(GRAPPLING, e.attacker, float(POSITION.get(e.strike, 0.0)))
		&"sweep":
			t.add(GRAPPLING, e.attacker, REVERSAL)
		&"choke":
			t.chokes[e.attacker] += 1
			t.add(SUBMISSIONS, e.attacker, CHOKE)
			_choke_seen = GrappleData.CHOKE_START


## Time on top and the depth of a choke, once per step of the round.
func sample(dt: float, g: GrappleSystem) -> void:
	if g.top < 0 or not GrappleData.is_ground_state(g.state):
		return
	if g.stall_time < WORKING:
		current().add(GRAPPLING, g.top, float(CONTROL.get(g.state, 0.0)) * dt)
	if g.choke_active and g.choke > _choke_seen:
		current().add(SUBMISSIONS, g.top, CHOKE_DEPTH * (g.choke - _choke_seen))
		_choke_seen = g.choke


## The judges score the round that has just ended.
func end_round() -> void:
	var t := current()
	t.scores.resize(JUDGES * 2)
	for j in JUDGES:
		var s := score_round(t, j)
		t.scores[j * 2] = s.x
		t.scores[j * 2 + 1] = s.y


## Points of one corner as judge `j` sees them.
static func seen(t: Tally, corner: int, j: int) -> float:
	var sum := 0.0
	for c in CATEGORIES:
		sum += t.value(c, corner) * float(EYES[j][c])
	return sum


## Score (red, blue) of one round by judge `j`.
static func score_round(t: Tally, j: int) -> Vector2i:
	var red := seen(t, 0, j)
	var blue := seen(t, 1, j)
	if absf(red - blue) < EVEN:
		return Vector2i(10, 10)
	var w := 0 if red > blue else 1
	var high := maxf(red, blue)
	var low := minf(red, blue)
	var damage := t.value(STRIKING, w) + t.value(KNOCKDOWNS, w) + t.value(SUBMISSIONS, w)
	var one_sided := high - low >= DOMINANT_LEAD and low <= DOMINANT_SHARE * high and damage >= DOMINANT_DAMAGE
	var lost := 8 if one_sided else 9
	return Vector2i(10, lost) if w == 0 else Vector2i(lost, 10)


## Judge `j`'s score (red, blue) of a finished round (0-based).
func round_score(r: int, j: int) -> Vector2i:
	var s := tallies[r].scores
	return Vector2i(s[j * 2], s[j * 2 + 1])


## The score in the middle of the three: what at least two of them can agree with.
func middle_score(r: int) -> Vector2i:
	var a := round_score(r, 0)
	var b := round_score(r, 1)
	var c := round_score(r, 2)
	var da := a.x - a.y
	var db := b.x - b.y
	var dc := c.x - c.y
	var middle := maxi(mini(da, db), mini(maxi(da, db), dc))
	return a if da == middle else (b if db == middle else c)


## Rounds with a score so far.
func scored_rounds() -> int:
	var n := 0
	for t in tallies:
		if not t.scores.is_empty():
			n += 1
	return n


## Sum (red, blue) of judge `j` over the scored rounds.
func total(j: int) -> Vector2i:
	var sum := Vector2i.ZERO
	for r in scored_rounds():
		sum += round_score(r, j)
	return sum


## The decision after the last round: `winner` and `verdict`.
func decide() -> void:
	var red := 0
	var blue := 0
	for j in JUDGES:
		var s := total(j)
		red += int(s.x > s.y)
		blue += int(s.y > s.x)
	var even := JUDGES - red - blue
	winner = 0 if red >= 2 else (1 if blue >= 2 else -1)
	if winner >= 0:
		verdict = &"unanimous" if maxi(red, blue) == JUDGES else (&"split" if even == 0 else &"majority")
	else:
		verdict = &"unanimous" if even == JUDGES else (&"majority" if even == 2 else &"split")


## "Unanimous decision", "Split draw", ...
func verdict_text() -> String:
	return "%s %s" % [String(verdict).capitalize(), "decision" if winner >= 0 else "draw"]
