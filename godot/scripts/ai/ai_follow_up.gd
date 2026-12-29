class_name AIFollowUp
extends RefCounted
## What the AI does about a knockdown (docs/nachsetzen.md): goes after the one it has dropped with
## strikes that fit the way he lies, or lets him get up; and on the mat itself it covers up or kicks
## up at the one who comes in. Owned by AIController (`mat`), draws from its random numbers.

## Per level (AIStyles.Level): chance to go after him, strikes (least, most), pause before the first
## (s) and between two, chance to see a cover and change to the body, to cover up when struck at on the
## mat, to kick up at someone who steps in, to come down with a punch when it dives.
const LEVELS: Array[Dictionary] = [
	{go = 0.4, least = 1, most = 2, first = 0.75, pause = 0.45, read = 0.15, cover = 0.4, upkick = 0.08, punch = 0.25},
	{go = 0.65, least = 1, most = 4, first = 0.4, pause = 0.2, read = 0.45, cover = 0.65, upkick = 0.2, punch = 0.45},
	{go = 0.85, least = 2, most = 5, first = 0.18, pause = 0.06, read = 0.8, cover = 0.85, upkick = 0.35, punch = 0.6},
]
## Strikes by the way he lies (FollowUpSystem.lie_of); the first of each a little more often.
const KEYS := {
	&"back": [&"cross", &"lead_hook", &"rear_hook", &"elbow", &"jab"],
	&"side": [&"rear_hook", &"lead_hook", &"cross", &"elbow", &"body_kick"],
	&"knees": [&"rear_hook", &"lead_hook", &"uppercut", &"cross", &"body_kick"],
}
## Comes in to this distance (m) before it strikes.
const NEAR := 1.05
const START := 1.45
## Kicks up at someone who comes this near (m).
const UPKICK_FROM := 1.25

## Going after the one on the mat.
var active := false

var _left := 0
var _wait := 0.0
var _rolled := false
var _seq := -1
var _cover_in := -1.0
var _cover_left := 0.0
## Upkick this knockdown: not decided (-1), no (0), yes (1).
var _upkick := -1


func reset() -> void:
	active = false
	_left = 0
	_wait = 0.0
	_rolled = false
	_seq = -1
	_cover_in = -1.0
	_cover_left = 0.0
	_upkick = -1


## The opponent is down (or not: `opp_down`) and this fighter stands. `planned`: it dives anyway.
func attack(dt: float, cmd: CombatCommands, s: FighterCombatState, os: FighterCombatState, d: float, opp_down: bool,
		planned: bool, winded: bool, level: int, rng: RandomNumberGenerator) -> void:
	_cover_in = -1.0
	_cover_left = 0.0
	_upkick = -1
	_seq = -1
	var l := LEVELS[level]
	if not opp_down or os.ko:
		active = false
		_rolled = false
		return
	if not _rolled:
		_rolled = true
		active = not planned and not winded and rng.randf() < float(l.go)
		_left = rng.randi_range(l.least, l.most)
		_wait = float(l.first) * rng.randf_range(0.6, 1.4)
	if not active:
		return
	if planned or _left <= 0 or s.stamina < 12.0 or not FollowUpSystem.open(os):
		active = false
		return
	_wait -= dt
	if _wait > 0.0 or cmd.strike != &"" or cmd.grapple != &"" or d > START or s.hitstun > 0.0 \
			or DamageSystem.incapacitated(s) or s.fu_stance == &"off":
		return
	if s.fu_strike != &"" and not s.fu_landed:
		return
	var keys: Array = KEYS[FollowUpSystem.lie_of(os)]
	cmd.strike = keys[mini(rng.randi_range(0, keys.size()), keys.size() - 1) if rng.randf() < 0.75 else 0]
	cmd.body_level = os.guard > 0.5 and rng.randf() < float(l.read)
	_left -= 1
	_wait = 0.12 + float(l.pause) * rng.randf_range(0.5, 1.5)


## It dives: with a punch or straight into the hold.
func dives_with_a_punch(level: int, rng: RandomNumberGenerator) -> bool:
	return rng.randf() < float(LEVELS[level].punch)


## It is on the mat itself.
func defend(dt: float, cmd: CombatCommands, s: FighterCombatState, os: FighterCombatState, d: float, reaction: float, level: int,
		rng: RandomNumberGenerator) -> void:
	active = false
	if s.ko or s.down_state != &"down":
		return
	var l := LEVELS[level]
	if os.fu_strike != &"" and os.fu_seq != _seq:
		_seq = os.fu_seq
		if rng.randf() < float(l.cover):
			_cover_in = reaction
	if _cover_in >= 0.0:
		_cover_in -= dt
		if _cover_in < 0.0:
			_cover_left = 0.8
	_cover_left = maxf(0.0, _cover_left - dt)
	cmd.block = _cover_left > 0.0
	# Up at the one who comes in, before he is past the legs.
	if FollowUpSystem.lie_of(s) != &"back" or s.down_timer < FollowUpData.UPKICK_AFTER or d > UPKICK_FROM or os.down_state != &"":
		return
	if _upkick < 0:
		_upkick = 1 if rng.randf() < float(l.upkick) else 0
	if _upkick == 1 and os.fu_stance != &"astride":
		_upkick = 0
		cmd.strike = &"front_kick"
