class_name AIMind
extends RefCounted
## What the AI makes of the fight so far (docs/ki_ideen.md). Three parts, all of them simple numbers:
## - Situation: every combination of its style gets a factor for the moment, for example long ones
##   against an opponent on the fence or low kicks on a leg that is already hurt. How much it goes by
##   that is the level's `wits`.
## - Memory: what it lands it throws again sooner, what is blocked or misses later, and not the same
##   thing over and over. It also counts what the opponent does: a habit is read better (level's
##   `read`), a varied opponent is not. Everything fades, over a break too.
## - Nerves: a hurt, tired, cornered fighter comes under pressure. The more of it, the more often it
##   picks without thinking, misjudges the distance and is late with its defence (level's `nerves`).
## AIController owns one, tells it what it sees (late, like everything about the opponent) and asks it.
## No randomness in here, no allocations per step.

## Seconds after which half of it is forgotten.
const WORTH_HALF := 40.0
const USED_HALF := 12.0
const SEEN_HALF := 15.0
## How far one strike that lands / does not land moves the opinion of it (-1..1), and how much that
## opinion counts.
const LANDED := 0.35
const FAILED := 0.18
const WORTH := 0.8
## One attack counts this much against the same one following soon.
const USED := 0.9
## A strike seen more than HABIT_FROM times lately and making up more than HABIT_SHARE of what the
## opponent throws is a habit, a full one HABIT_FULL / HABIT_WIDE above that.
const HABIT_FROM := 2.5
const HABIT_FULL := 5.0
const HABIT_SHARE := 0.3
const HABIT_WIDE := 0.3
## From these values of the opponent (or its own) stamina / health down the situation counts.
const TIRED := 40.0
const WEARY := 45.0
const FENCE := 1.6
const CORNER := 1.3
## Health score apart (0..1) from which it feels ahead or behind.
const LEAD := 0.12
## Pressure rises and falls this fast (per second).
const NERVES_UP := 1.5
const NERVES_DOWN := 0.25

## Parts switched off, only for measuring (tests/variety_report.gd).
static var off := {}

## 0..1.
var pressure := 0.0
## Opinion of its own strikes, -1..1: head level / body level.
var _worth := { &"head": {}, &"body": {} }
## Uses of each combination, fading: combos / finishers.
var _used: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
## Strikes and shoots seen from the opponent, fading.
var _seen := {}
var _seen_sum := 0.0
var _shoots := 0.0
var _shooting := false
# Its own strike under way, to see how it ends.
var _own: StringName = &""
var _own_level: StringName = &"head"
var _own_elapsed := 0.0
var _own_landed := false
# The situation, written by look().
var _opp_tired := 0.0
var _opp_leg := 0.0
var _opp_body := 0.0
var _opp_guard := false
var _opp_fence := false
var _cornered := false
var _weary := 0.0
var _lead := 0.0


func configure(style: Dictionary) -> void:
	_used[0].resize((style.combos as Array).size())
	_used[1].resize((style.finishers as Array).size())
	reset()


## A new fight.
func reset() -> void:
	for id in StrikeData.STRIKE_IDS:
		_worth.head[id] = 0.0
		_worth.body[id] = 0.0
		_seen[id] = 0.0
	_used[0].fill(0.0)
	_used[1].fill(0.0)
	_seen_sum = 0.0
	_shoots = 0.0
	new_round()


## The next round: remembers, but starts calm.
func new_round() -> void:
	pressure = 0.0
	_shooting = false
	_own = &""


## Forgets `dt` seconds.
func fade(dt: float) -> void:
	var worth := pow(0.5, dt / WORTH_HALF)
	var used := pow(0.5, dt / USED_HALF)
	var seen := pow(0.5, dt / SEEN_HALF)
	_seen_sum = 0.0
	for id in StrikeData.STRIKE_IDS:
		_worth.head[id] *= worth
		_worth.body[id] *= worth
		_seen[id] *= seen
		_seen_sum += _seen[id]
	for list in _used:
		for i in list.size():
			list[i] *= used
	_shoots *= seen


## Every step: how its own strike ended, and how much pressure it is under.
func step(dt: float, me: Variant, fence: float) -> void:
	var s: FighterCombatState = me.combat
	if _own != &"" and (s.strike != _own or s.elapsed < _own_elapsed):
		var of: Dictionary = _worth[_own_level]
		of[_own] = lerpf(of[_own], 1.0 if _own_landed else -1.0, LANDED if _own_landed else FAILED)
		_own = &""
	if s.strike != &"":
		_own = s.strike
		_own_level = &"body" if s.level == &"body" else &"head"
		_own_elapsed = s.elapsed
		_own_landed = s.has_hit and not s.hit_guard
	_cornered = fence < CORNER
	var target := 0.45 if s.rocked or s.stun > 0.0 or s.body_hurt > 0.0 else 0.0
	target += 0.35 * (1.0 - float(me.health.head) / FighterAttributes.MAX_HEALTH)
	target += 0.3 * clampf(1.0 - s.stamina / TIRED, 0.0, 1.0)
	target += 0.25 if _cornered else 0.0
	target += 0.08 * s.unanswered
	pressure = move_toward(pressure, minf(target, 1.0), dt * (NERVES_UP if target > pressure else NERVES_DOWN))


## The opponent just started this strike (as perceived).
func saw(strike: StringName) -> void:
	_seen[strike] += 1.0
	_seen_sum += 1.0


## Whether the opponent is shooting (as perceived).
func saw_shoot(now: bool) -> void:
	if now and not _shooting:
		_shoots += 1.0
	_shooting = now


## 0..1: how much of a habit this strike of the opponent is.
func habit(strike: StringName) -> float:
	if off.has(&"memory"):
		return 0.0
	return clampf((_seen[strike] - HABIT_FROM) / HABIT_FULL, 0.0, 1.0) \
			* clampf((_seen[strike] / maxf(_seen_sum, 1.0) - HABIT_SHARE) / HABIT_WIDE, 0.0, 1.0)


## 0..1: the strongest habit among his punches to the head.
func head_habit() -> float:
	var most := 0.0
	for id in StrikeData.STRIKE_IDS:
		if StrikeData.STRIKES[id].kind == &"punch":
			most = maxf(most, habit(id))
	return most


## 0..1: the same for his shoots.
func shoot_habit() -> float:
	return 0.0 if off.has(&"memory") else clampf((_shoots - 1.0) / 3.0, 0.0, 1.0)


## 0..1: how far it has lost its head.
func rattled(nerves: float) -> float:
	return 0.0 if off.has(&"nerves") else pressure * nerves


## Before a decision: takes in the moment. `guarding` = the opponent has his hands up (as perceived).
func look(me: Variant, opp: Variant, opp_fence: float, guarding: bool) -> void:
	var h: HealthZones = opp.health
	var own: HealthZones = me.health
	_opp_tired = clampf(1.5 - opp.combat.stamina / TIRED, 0.0, 1.0)
	_opp_leg = 1.0 - minf(h.leg_l, h.leg_r) / FighterAttributes.MAX_HEALTH
	_opp_body = 1.0 - h.body / FighterAttributes.MAX_HEALTH
	_opp_guard = guarding
	_opp_fence = opp_fence < FENCE
	_weary = clampf(1.5 - me.combat.stamina / WEARY, 0.0, 1.0)
	_lead = (own.head + own.body - h.head - h.body) / (2.0 * FighterAttributes.MAX_HEALTH)


## Weight of combination `i` of a list now.
func weight(c: Dictionary, i: int, finishing: bool, wits: float) -> float:
	var w := float(c.w)
	if not off.has(&"situation"):
		w *= pow(_fits(c), wits)
	if not off.has(&"memory"):
		var worth := 0.0
		for k in (c.s as Array).size():
			worth += float(_worth[&"body" if c.b[k] else &"head"][c.s[k]])
		w *= exp(WORTH * wits * worth / (c.s as Array).size()) / (1.0 + USED * _used[int(finishing)][i])
	return w


## It goes for this one.
func used(i: int, finishing: bool) -> void:
	_used[int(finishing)][i] += 1.0


## How well a combination fits the moment (1 = no difference).
func _fits(c: Dictionary) -> float:
	var s: Array = c.s
	var n := s.size()
	var first: StringName = s[0]
	var low := false
	var body := false
	var kick := false
	var damage := 0.0
	for k in n:
		var def: Dictionary = StrikeData.STRIKES[s[k]]
		low = low or def.zone == &"legs"
		body = body or def.zone == &"body" or c.b[k]
		kick = kick or def.kind == &"kick"
		damage += float(def.damage) / n
	var close := AIStyles.reach(first, false) < 1.15
	var m := 1.0
	if low:
		m *= 1.0 + 2.5 * _opp_leg
	if body:
		m *= 1.0 + 2.0 * _opp_body
	if _opp_guard:
		# Around the guard, not into it.
		m *= 2.0 if low or body else (0.6 if n == 1 else 1.0)
	if _opp_fence:
		# He cannot step back: stay on him.
		m *= (1.8 if n >= 3 else 1.0) * (1.5 if close else 1.0) * (0.5 if n == 1 else 1.0)
	if _cornered:
		# Make room.
		m *= 2.5 if first == &"front_kick" else (0.5 if n >= 3 or first == &"spin_kick" else 1.0)
	m *= 1.0 + 0.4 * _opp_tired * (n - 1)
	if _weary > 0.0:
		m *= lerpf(1.0, 0.4 if n >= 3 else (0.6 if kick else 1.4), _weary)
	if _lead < -LEAD and damage >= 9.0:
		m *= 1.5  # behind: needs something that counts
	elif _lead > LEAD and damage <= 7.0:
		m *= 1.4  # ahead: nothing risky
	return m
