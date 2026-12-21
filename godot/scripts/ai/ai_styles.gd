class_name AIStyles
extends RefCounted
## Data for the AI opponent (Phase 4): difficulty levels and the fighting style of each
## archetype. Initial tuning, checked with AI-vs-AI fights (see tests/ai_league.gd).

enum Level { EASY, NORMAL, HARD }

const LEVEL_NAMES: Array[String] = ["Easy", "Normal", "Hard"]

## Per difficulty:
## - reaction: seconds the AI sees the opponent late (perception delay)
## - think: seconds between decisions (x 0.7..1.3)
## - block / evade: chance to block / step back from a strike it sees coming
## - counter: chance to answer a blocked or missed strike with a counter
## - range_error: +- metres of error in judging distance (per decision)
## - aggression: multiplier on how often it attacks
## - max_combo: longest combination it throws
## - guard_up: chance to keep the guard up while in range and not attacking
## - finish: chance to go for the finish when the opponent is rocked or hurt
## - retreat_hurt: chance to back off and cover up when it is hurt itself
const LEVELS: Array[Dictionary] = [
	{ reaction = 0.36, think = 0.45, block = 0.18, evade = 0.1, counter = 0.0, range_error = 0.22,
		aggression = 0.55, max_combo = 2, guard_up = 0.2, finish = 0.35, retreat_hurt = 0.3 },
	{ reaction = 0.26, think = 0.28, block = 0.4, evade = 0.2, counter = 0.25, range_error = 0.12,
		aggression = 0.8, max_combo = 3, guard_up = 0.4, finish = 0.7, retreat_hurt = 0.6 },
	{ reaction = 0.14, think = 0.1, block = 0.8, evade = 0.45, counter = 0.8, range_error = 0.0,
		aggression = 1.15, max_combo = 4, guard_up = 0.75, finish = 1.0, retreat_hurt = 0.9 },
]

## Furthest centre-to-centre distance (m) at which a strike still lands on a standing
## opponent of normal height, measured with CombatSystem (head level / body level).
const REACH := {
	&"jab": 1.24, &"cross": 1.30, &"lead_hook": 1.06, &"rear_hook": 1.06, &"uppercut": 1.00,
	&"leg_kick": 1.22, &"body_kick": 1.42, &"head_kick": 1.42,
}
const REACH_BODY := { &"jab": 1.28, &"cross": 1.36, &"lead_hook": 1.10, &"rear_hook": 1.10 }

## Per archetype:
## - outside: distance kept while not attacking (m); pressure: walks the opponent down
##   instead of stepping out after combinations
## - circle: how much it moves sideways (0..1); aggression: attack frequency multiplier
## - guard_mul, block_mul, evade_mul: multipliers on the difficulty's defence chances
## - stamina_reserve: stamina kept back (no new combination below it)
## - combos: { w = weight, s = strikes, b = body level per strike }
## - finishers: combos used when the opponent is rocked or hurt
## - counters: strikes thrown as counters
const STYLES := {
	&"striker": {
		outside = 1.8, pressure = false, circle = 0.7, aggression = 1.0,
		guard_mul = 0.85, block_mul = 1.0, evade_mul = 1.4, stamina_reserve = 18.0,
		combos = [
			{ w = 3.0, s = [&"jab"], b = [false] },
			{ w = 4.0, s = [&"jab", &"cross"], b = [false, false] },
			{ w = 3.0, s = [&"jab", &"cross", &"lead_hook"], b = [false, false, false] },
			{ w = 1.5, s = [&"jab", &"cross", &"lead_hook", &"rear_hook"], b = [false, false, false, false] },
			{ w = 1.5, s = [&"jab", &"cross"], b = [true, false] },
			{ w = 2.5, s = [&"leg_kick"], b = [false] },
			{ w = 1.5, s = [&"jab", &"leg_kick"], b = [false, false] },
			{ w = 1.2, s = [&"body_kick"], b = [false] },
			{ w = 0.8, s = [&"head_kick"], b = [false] },
		],
		finishers = [
			{ w = 3.0, s = [&"cross", &"lead_hook", &"rear_hook"], b = [false, false, false] },
			{ w = 2.0, s = [&"head_kick"], b = [false] },
			{ w = 2.0, s = [&"jab", &"cross", &"uppercut"], b = [false, false, false] },
		],
		counters = [&"cross", &"lead_hook"],
	},
	&"wrestler": {
		outside = 1.25, pressure = true, circle = 0.2, aggression = 1.15,
		guard_mul = 1.3, block_mul = 1.1, evade_mul = 0.5, stamina_reserve = 12.0,
		combos = [
			{ w = 3.0, s = [&"rear_hook"], b = [false] },
			{ w = 3.0, s = [&"cross", &"lead_hook"], b = [false, false] },
			{ w = 2.5, s = [&"jab", &"rear_hook"], b = [false, false] },
			{ w = 2.0, s = [&"lead_hook", &"rear_hook"], b = [true, false] },
			{ w = 1.5, s = [&"uppercut", &"lead_hook"], b = [false, false] },
			{ w = 1.5, s = [&"jab", &"cross", &"lead_hook", &"rear_hook"], b = [false, true, false, false] },
			{ w = 0.8, s = [&"leg_kick"], b = [false] },
		],
		finishers = [
			{ w = 3.0, s = [&"rear_hook", &"lead_hook", &"rear_hook"], b = [false, false, false] },
			{ w = 2.0, s = [&"uppercut", &"rear_hook"], b = [false, false] },
		],
		counters = [&"rear_hook", &"uppercut"],
	},
	&"bjj": {
		outside = 1.5, pressure = false, circle = 0.45, aggression = 0.75,
		guard_mul = 1.1, block_mul = 1.15, evade_mul = 1.0, stamina_reserve = 22.0,
		combos = [
			{ w = 3.0, s = [&"jab"], b = [false] },
			{ w = 3.0, s = [&"leg_kick"], b = [false] },
			{ w = 2.5, s = [&"jab", &"cross"], b = [false, false] },
			{ w = 1.5, s = [&"jab", &"cross"], b = [false, true] },
			{ w = 1.5, s = [&"body_kick"], b = [false] },
			{ w = 1.0, s = [&"jab", &"cross", &"lead_hook"], b = [false, false, false] },
		],
		finishers = [
			{ w = 2.0, s = [&"cross", &"lead_hook"], b = [false, false] },
			{ w = 1.0, s = [&"head_kick"], b = [false] },
		],
		counters = [&"cross", &"jab"],
	},
}


static func reach(id: StringName, body: bool) -> float:
	if body and REACH_BODY.has(id):
		return REACH_BODY[id]
	return REACH[id]
