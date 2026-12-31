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
## - slip: share of its evades against head strikes that are head movement (EvadeSystem)
##   instead of a step back
## - read: how well it reads a strike the opponent keeps repeating (more defence, slips on
##   sight, counters)
## - wits: 0..1, how much its choice of attack goes by the situation and its memory (AIMind)
## - counter: chance to answer a blocked or missed strike with a counter
## - range_error: +- metres of error in judging distance (per decision)
## - aggression: multiplier on how often it attacks
## - max_combo: longest combination it throws
## - stand_off: furthest distance (m) it keeps while not attacking, whatever the style (Easy stays
##   where a beginner can hit it)
## - guard_up: chance to keep the guard up while in range and not attacking
## - finish: chance to go for the finish when the opponent is rocked or hurt
## - retreat_hurt: chance to back off and cover up when it is hurt itself
## - reserve_up: added to the style's stamina_reserve while standing: gets its breath back sooner
## - short_from: below this stamina it throws shorter combinations (0 = never)
## - exploit: how much more often it takes down or ties up an opponent with a boxing habit (AIMind)
## Phase 5 (grappling, docs/phase5_grappling.md section 8):
## - sprawl: chance to sprawl on a shoot or trip it sees in time (x the style's sprawl_mul)
## - choke_presses: hand-fighting presses per second while choked
## - ground_think: seconds between decisions in a grapple state (x 0.7..1.3)
## - grapple: multiplier on how often it starts a shoot or a clinch
## - cover_hurt: chance to cover up on the bottom while hurt
## - ground_block: chance to cover up against a ground / clinch strike it sees coming
## - back_guard: chance to keep the hands up (block) on the bottom of back control
## - ground_iq: 0..1, how well it times ground actions: on top it advances on a covering or
##   tired opponent and goes to the body against a high guard; on the bottom it moves while
##   the top is busy striking, and it rests between actions instead of spamming them
## - ground_reserve: multiplier on the stamina it keeps back in grapple states (Easy spends
##   itself, Hard keeps something for the choke defence and the scrambles)
## - ground_floor: stamina it never spends on ground actions, whatever the style (Hard keeps
##   enough to fight the hands of a choke)
## - deny / deny_wrong: chance to block a transition it sees in its direction (x the style's
##   top.deny / bottom.deny) / to hold the wrong direction
## - chain: chance to follow up its own transition with the next one
## - pace: how explosively it moves on the ground (CombatCommands.grapple_pace); a slow
##   transition is easier to read and block
## - grapple_delay: no shoot or clinch in the first seconds of a fight
## - tell: seconds it announces a shoot (drops its level) before it starts; a hit stops it
## - let_up: seconds after which it lets go of a clinch or a top position (0 = never)
const LEVELS: Array[Dictionary] = [
	{ reaction = 0.45, think = 0.5, block = 0.12, evade = 0.06, slip = 0.2, read = 0.15, wits = 0.4, counter = 0.0, range_error = 0.22,
		aggression = 0.2, max_combo = 2, stand_off = 1.35, guard_up = 0.2, finish = 0.15, retreat_hurt = 0.3, reserve_up = 0.0, short_from = 0.0, exploit = 0.0,
		sprawl = 0.3, choke_presses = 3.0, ground_think = 1.2, grapple = 0.35, cover_hurt = 0.35,
		ground_block = 0.15, back_guard = 0.2, ground_iq = 0.0, ground_reserve = 1.8,
		ground_floor = 0.0, deny = 0.12, deny_wrong = 0.25, chain = 0.0, pace = 0.65, grapple_delay = 12.0, tell = 0.9, let_up = 7.0 },
	{ reaction = 0.26, think = 0.28, block = 0.35, evade = 0.2, slip = 0.5, read = 0.5, wits = 0.8, counter = 0.1, range_error = 0.12,
		aggression = 0.5, max_combo = 3, stand_off = 9.0, guard_up = 0.4, finish = 0.7, retreat_hurt = 0.6, reserve_up = 0.0, short_from = 0.0, exploit = 0.0,
		sprawl = 0.7, choke_presses = 5.2, ground_think = 0.6, grapple = 0.65, cover_hurt = 0.7,
		ground_block = 0.35, back_guard = 0.5, ground_iq = 0.5, ground_reserve = 0.6,
		ground_floor = 25.0, deny = 0.35, deny_wrong = 0.15, chain = 0.15, pace = 0.9, grapple_delay = 5.0, tell = 0.0, let_up = 0.0 },
	{ reaction = 0.14, think = 0.16, block = 0.55, evade = 0.34, slip = 0.6, read = 1.0, wits = 1.0, counter = 0.9, range_error = 0.04,
		aggression = 0.22, max_combo = 4, stand_off = 9.0, guard_up = 0.4, finish = 1.0, retreat_hurt = 0.9, reserve_up = 20.0, short_from = 75.0, exploit = 2.0,
		sprawl = 0.95, choke_presses = 6.0, ground_think = 0.22, grapple = 0.45, cover_hurt = 0.95,
		ground_block = 0.6, back_guard = 0.9, ground_iq = 1.0, ground_reserve = 0.3,
		ground_floor = 40.0, deny = 0.5, deny_wrong = 0.05, chain = 0.5, pace = 1.0, grapple_delay = 0.0, tell = 0.0, let_up = 0.0 },
]

## Furthest centre-to-centre distance (m) at which a strike still lands on a standing
## opponent of normal height, measured with CombatSystem (head level / body level).
const REACH := {
	&"jab": 1.24, &"cross": 1.30, &"lead_hook": 1.06, &"rear_hook": 1.06, &"uppercut": 1.00,
	&"leg_kick": 1.22, &"body_kick": 1.42, &"head_kick": 1.42,
	&"superman": 1.9, &"elbow": 0.88, &"front_kick": 1.45, &"spin_kick": 1.5,
}
const REACH_BODY := { &"jab": 1.28, &"cross": 1.36, &"lead_hook": 1.10, &"rear_hook": 1.10 }

## Per archetype:
## - outside / outside_hard: distance kept while not attacking (m) on Easy and Normal / Hard; pressure: walks the opponent down
##   instead of stepping out after combinations
## - circle: how much it moves sideways (0..1); aggression / aggression_easy /
##   aggression_hard: attack frequency multiplier (Normal / Easy / Hard)
## - guard_mul, block_mul, evade_mul: multipliers on the difficulty's defence chances
## - stamina_reserve: stamina kept back (no new combination below it)
## - combos: { w = weight, s = strikes, b = body level per strike }
## - finishers: combos used when the opponent is rocked or hurt
## - counters: strikes thrown as counters
## Phase 5 grappling:
## - shoot_rate: shoots per second while outside within reach of a shoot (x level grapple)
## - grapple_hard: multiplier on the level's grapple on Hard
## - counter_hard: multiplier on the level's counter on Hard (the BJJ fighter clinches instead)
## - shoot_follow: chance to shoot right after a combination (x 0.5 without a jab in it)
## - shoot_after_hit: chance to shoot right after eating a clean hit
## - clinch_after_hit: chance to tie up right after eating a clean hit at close range
## - clinch_rate: clinch attempts per second while outside (x level grapple)
## - dive / dive_hard: chance to dive on a downed opponent (Normal and Easy / Hard)
## - sprawl_mul: multiplier on the level's sprawl chance
## - clinch: decision weights in the clinch (brk = break, trip, strike; elbow = share of
##   strikes that are elbows, knee = share of the others that are knees, the rest short punches;
##   idle = do nothing this time; legs = leg attack while it holds him on the fence (instead of trip);
##   cage = how much it wants the opponent on the fence before it trips him, 0 = pushes back to
##   the middle; turn = weight of turning off the fence; grip = chance to fight for the better grip;
##   deny = multiplier on the level's chance to block a turn)
## - top: advance weight per position (back = start the choke), ground and pound weight
##   (gnp; elbow / body = share of elbows / body shots), standup = disengage, idle;
##   deny / deny_hard = multiplier on the level's chance to block the bottom's transitions (Easy
##   and Normal / Hard);
##   choke_min = stamina needed to start the choke (it drains the top 2/s); finish_back =
##   multiplier on mount -> back and on the choke when the opponent is hurt or tired;
##   subs = weight of the submission from side control / mount; armbar = share of armbars among
##   those from the mount; ankle = weight of the ankle lock from the guard
## - bottom: escape (one rung down), getup (from guard), sweep (guard, half guard),
##   up_punch (guard), sub (guillotine from the guard), idle; deny as on top; speed = multiplier on how often it decides on the bottom;
##   reserve = share of the ground stamina reserve it keeps on the bottom; cover = multiplier
##   on the level's guard_up for keeping the hands up between actions; triangle = share of
##   triangles among the submissions from the guard; neck = chance to grab the neck of a stuffed
##   shooter (x level `finish`; NECK_EARLY_MUL of it when the sprawl comes too late)
const STYLES := {
	&"striker": {
		# Phase 5 grappling (fields described above STYLES).
		shoot_rate = 0.0, grapple_hard = 1.0, counter_hard = 1.0, shoot_follow = 0.0, shoot_after_hit = 0.0, clinch_after_hit = 0.0, clinch_rate = 0.0,
		dive = 0.5, dive_hard = 0.5, sprawl_mul = 1.4,
		clinch = { brk = 12.0, trip = 0.0, legs = 0.0, strike = 1.0, knee = 0.6, elbow = 0.25, idle = 0.2, cage = 0.0, turn = 3.0, grip = 0.0, deny = 0.7 },
		top = { guard = 0.4, half_guard = 0.4, side_control = 0.3, mount = 0.2, back = 0.3,
			gnp = 2.0, elbow = 0.4, body = 0.3, standup = 1.6, idle = 0.6, deny = 0.6, deny_hard = 0.6, choke_min = 50.0, finish_back = 1.0, subs = {}, armbar = 0.0, ankle = 0.0 },
		bottom = { deny = 0.7, escape = 3.0, getup = 4.0, sweep = 0.4, up_punch = 0.4, sub = 0.0, idle = 0.3, speed = 1.6, reserve = 0.0, cover = 0.0, triangle = 0.0, neck = 0.0 },
		outside = 1.8, outside_hard = 2.0, pressure = false, circle = 0.7, aggression = 1.15, aggression_easy = 0.82, aggression_hard = 2.9,
		guard_mul = 1.0, block_mul = 1.0, evade_mul = 1.4, stamina_reserve = 18.0,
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
			{ w = 0.8, s = [&"superman"], b = [false] },
			{ w = 1.0, s = [&"front_kick"], b = [false] },
			{ w = 0.6, s = [&"spin_kick"], b = [false] },
		],
		finishers = [
			{ w = 3.0, s = [&"cross", &"lead_hook", &"rear_hook"], b = [false, false, false] },
			{ w = 2.0, s = [&"head_kick"], b = [false] },
			{ w = 2.0, s = [&"cross", &"lead_hook", &"uppercut"], b = [false, false, false] },
		],
		counters = [&"cross", &"lead_hook"],
	},
	&"wrestler": {
		shoot_rate = 0.3, grapple_hard = 0.82, counter_hard = 1.0, shoot_follow = 0.15, shoot_after_hit = 0.15, clinch_after_hit = 0.08, clinch_rate = 0.12,
		dive = 0.9, dive_hard = 0.9, sprawl_mul = 1.0,
		clinch = { brk = 0.3, trip = 1.6, legs = 2.2, strike = 1.2, knee = 0.6, elbow = 0.35, idle = 0.8, cage = 0.85, turn = 3.0, grip = 0.25, deny = 1.0 },
		top = { guard = 1.6, half_guard = 1.6, side_control = 1.6, mount = 0.4, back = 1.0,
			gnp = 1.4, elbow = 0.35, body = 0.15, standup = 0.0, idle = 0.4, deny = 1.6, deny_hard = 1.0, choke_min = 35.0, finish_back = 12.0,
			subs = { &"side_control": 0.35, &"mount": 0.3 }, armbar = 0.2, ankle = 0.0 },
		bottom = { deny = 0.85, escape = 2.0, getup = 2.5, sweep = 0.5, up_punch = 0.3, sub = 0.2, idle = 1.0, speed = 0.7, reserve = 0.5, cover = 0.0, triangle = 0.0, neck = 0.15 },
		outside = 1.25, outside_hard = 1.25, pressure = true, circle = 0.2, aggression = 0.8, aggression_easy = 0.8, aggression_hard = 0.65,
		guard_mul = 1.3, block_mul = 1.1, evade_mul = 0.5, stamina_reserve = 18.0,
		combos = [
			{ w = 1.5, s = [&"jab"], b = [false] },
			{ w = 1.5, s = [&"rear_hook"], b = [false] },
			{ w = 2.0, s = [&"jab", &"cross"], b = [false, true] },
			{ w = 2.5, s = [&"cross", &"lead_hook"], b = [false, false] },
			{ w = 2.5, s = [&"jab", &"rear_hook"], b = [false, false] },
			{ w = 2.0, s = [&"lead_hook", &"rear_hook"], b = [true, false] },
			{ w = 1.5, s = [&"uppercut", &"lead_hook"], b = [false, false] },
			{ w = 1.5, s = [&"jab", &"cross", &"lead_hook", &"rear_hook"], b = [false, true, false, false] },
			{ w = 0.8, s = [&"leg_kick"], b = [false] },
			{ w = 1.0, s = [&"lead_hook", &"elbow"], b = [false, false] },
			{ w = 0.5, s = [&"superman"], b = [false] },
		],
		finishers = [
			{ w = 3.0, s = [&"rear_hook", &"lead_hook", &"rear_hook"], b = [false, false, false] },
			{ w = 2.0, s = [&"uppercut", &"rear_hook"], b = [false, false] },
		],
		counters = [&"rear_hook", &"uppercut"],
	},
	&"bjj": {
		shoot_rate = 0.05, grapple_hard = 1.2, counter_hard = 0.1, shoot_follow = 0.05, shoot_after_hit = 0.05, clinch_after_hit = 0.2, clinch_rate = 0.3,
		dive = 0.8, dive_hard = 0.8, sprawl_mul = 1.15,
		clinch = { brk = 0.2, trip = 1.8, legs = 1.6, strike = 0.8, knee = 0.5, elbow = 0.2, idle = 0.8, cage = 0.6, turn = 2.0, grip = 0.15, deny = 0.9 },
		top = { guard = 2.5, half_guard = 3.0, side_control = 3.0, mount = 3.0, back = 3.0,
			gnp = 1.2, elbow = 0.35, body = 0.2, standup = 0.0, idle = 0.4, deny = 0.95, deny_hard = 0.95, choke_min = 20.0, finish_back = 1.5,
			subs = { &"side_control": 0.9, &"mount": 1.0 }, armbar = 0.55, ankle = 0.35 },
		bottom = { deny = 1.15, escape = 1.5, getup = 1.0, sweep = 3.2, up_punch = 0.8, sub = 1.0, idle = 0.6, speed = 1.0, reserve = 0.5, cover = 0.0, triangle = 0.5, neck = 0.45 },
		outside = 1.5, outside_hard = 1.5, pressure = false, circle = 0.45, aggression = 0.85, aggression_easy = 0.85, aggression_hard = 0.85,
		guard_mul = 1.1, block_mul = 1.15, evade_mul = 1.0, stamina_reserve = 22.0,
		combos = [
			{ w = 1.5, s = [&"jab"], b = [false] },
			{ w = 1.5, s = [&"leg_kick"], b = [false] },
			{ w = 3.0, s = [&"jab", &"cross"], b = [false, false] },
			{ w = 1.5, s = [&"jab", &"cross"], b = [false, true] },
			{ w = 1.0, s = [&"body_kick"], b = [false] },
			{ w = 2.0, s = [&"jab", &"cross", &"lead_hook"], b = [false, false, false] },
			{ w = 1.5, s = [&"cross", &"lead_hook"], b = [false, false] },
			{ w = 1.2, s = [&"front_kick"], b = [false] },
			{ w = 0.8, s = [&"lead_hook", &"elbow"], b = [false, false] },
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
