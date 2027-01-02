class_name GrappleData
extends RefCounted
## Phase 5 grappling numbers (docs/phase5_grappling.md, section 3). Static data only.
## `att(x)` in the formulas below means attributes[x] / 100. Every chance is clamped to
## [CHANCE_MIN, CHANCE_MAX] before it is rolled.

const CHANCE_MIN := 0.05
const CHANCE_MAX := 0.95

# --- Clinch ---------------------------------------------------------------------
## Clinch attempt: centre distance limit, reach time, chance 0.6 + (att(wrestling) - opp) x 0.6.
const CLINCH_RANGE := 0.95
const CLINCH_REACH_TIME := 0.25
const CLINCH_BASE := 0.6
const CLINCH_MUL := 0.6
const WHIFF_TIME := 0.25
## Guard weight cap while reaching for the clinch (the guard mostly stays up).
const CLINCH_REACH_GUARD := 0.8
const CLINCH_COST := 4.0
## Clinch break: chance 0.55 + (att(wrestling) - opp) x 0.8, held fighter -0.1.
const BREAK_TIME := 0.3
const BREAK_BASE := 0.55
const BREAK_MUL := 0.8
const BREAK_HELD_PENALTY := 0.1
const BREAK_COST := 5.0
const BREAK_COOLDOWN := 1.0
## Centre distance after a clinch break.
const BREAK_DISTANCE := 1.0
## The referee separates them after CLINCH_IDLE_TIME without a clean hit, a turn or a new pin on
## the fence, and in any case CLINCH_MAX_TIME after the clinch or the last change of grip.
const CLINCH_IDLE_TIME := 12.0
const CLINCH_MAX_TIME := 30.0
## Centre distance of the two fighters in the clinch.
const CLINCH_DISTANCE := 0.6
## Speed (m/s) with which the winner lets go of a man he knocked down out of the clinch.
const LET_GO := 3.2
## Until then he does not walk back in while he still holds the direction he pushed in (s).
const LET_GO_TIME := 0.5

# --- Clinch: pushing and the cage (docs/clinch_kaefig.md) --------------------------
## Speed (m/s) of the pair when one fighter of strength 1 pushes against nobody, and how fast it
## gets there (1/s). Strength = PUSH_BASE + PUSH_MUL x att(wrestling), x PUSH_CONTROL with the
## better grip, x PUSH_STRIKING during an own strike, x the legs that are left (StaminaSystem.MOVE).
const PUSH_SPEED := 1.5
const PUSH_RATE := 5.0
const PUSH_BASE := 0.55
const PUSH_MUL := 0.5
const PUSH_CONTROL := 1.1
const PUSH_STRIKING := 0.5
## Pulling him along backwards is slower than driving forwards.
const PULL_MUL := 0.55
## The one who drives turns the pair until he pushes straight ahead (rad/s at full push).
const PUSH_TURN := 2.2
## Stamina per second for pushing, and for standing pinned while the other one leans in.
const PUSH_DRAIN := 1.5
const PINNED_DRAIN := 2.5
## Distance (m) of a pinned fighter's centre from the fence, and from which on he is free again.
const CAGE_GAP := 0.34
const CAGE_FREE := 0.6
## How squarely his back must face the fence to be pinned (cosine), and how fast he is squared up
## to it then (1/s).
const CAGE_ALIGN := 0.55
const CAGE_SQUARE_RATE := 6.0
## Push towards the fence that pins / that counts as leaning in.
const CAGE_PRESS := 0.15
## Along the fence the pair slides this much slower.
const CAGE_SLIDE := 0.35
## Strikes: the one pressing has the better base and the pinned head has nowhere to go.
const PRESS_STRIKE_MUL := 1.2
const PINNED_STRIKE_MUL := 0.85
## Trip against / from the fence, break with the back on it.
const PRESS_TRIP_BONUS := 0.12
const PINNED_TRIP_PENALTY := 0.2
const PINNED_BREAK_PENALTY := 0.2
## Centre distance after a break at the fence.
const CAGE_BREAK_DISTANCE := 0.8

## Turn (left or right, blocked like the transitions on the ground): off the fence, the other one
## ends up on it; away from the fence the held fighter takes over the better grip.
## 0.55 + (clinch skill - opponent's) x 0.6, - TURN_PRESSED while he leans in.
const TURN_TIME := 0.95
const TURN_BASE := 0.55
const TURN_MUL := 0.6
const TURN_PRESSED := 0.12
## The pair swings round this fast on average (rad/s; swing_way), after rocking this far (rad) as the
## turn is set up.
const SWING_RATE := 5.0
const TURN_ROCK := 0.22

# --- Takedowns ------------------------------------------------------------------
const SHOOT_RANGE := 1.5
const SHOOT_TIME := 0.4
## Lunge speed (m/s) of the shooter and the centre distance where it stops (never closer
## than the bodies allow, 2 x FighterMovement.BODY_RADIUS).
const SHOOT_SPEED := 3.0
const SHOOT_STOP := 0.55
## Centre distance at the end of the shoot needed for the takedown roll.
const SHOOT_FINISH_RANGE := 0.8
const SPRAWL_TIME := 0.6
const SPRAWL_MUL := 0.3
## Chance 0.35 + (att(wrestling) - opp.att(takedown_defense)) x 0.9 + modifiers.
const TAKEDOWN_BASE := 0.35
const TAKEDOWN_MUL := 0.9
const TAKEDOWN_HURT_BONUS := 0.3
const TAKEDOWN_OPP_FATIGUE := 0.15
const TAKEDOWN_OWN_FATIGUE := 0.15
const TAKEDOWN_TIME := 0.9
## Takedown landing: half guard if shooter wrestling - defender ground_control >= this
## (attribute points), otherwise guard (a strong guard player keeps the takedown in guard).
const HALF_GUARD_MARGIN := 10.0
const SLAM_DAMAGE := 4.0
const SLAM_STAMINA := 8.0
const STUFFED_TIME := 0.7
const STUFFED_STAMINA := 10.0
const SHOOT_COST := 12.0
## Trip from the clinch.
const TRIP_TIME := 0.35
const TRIP_CONTROL_BONUS := 0.25
const TRIP_STUFFED_TIME := 0.5
const TRIP_COST := 10.0
## Leg attack at the fence (takedown button while pressing him against it): he drops to both thighs, pulls
## them off the mat and to a side. A transition like the turn: announced, blocked with the same direction.
## takedown_chance + LEGS_BONUS; costs LEGS_COST on top of ACTION_COST.
const LEGS_TIME := 1.15
const LEGS_BONUS := 0.3
const LEGS_COST := 4.0
## The fall: length (s), and how far round (rad) to the announced side he goes down, along the fence.
const LEGS_FALL_TIME := 1.0
const LEGS_ROUND := 1.0
## Follow-up dive on a downed opponent.
## Both press the same takedown / clinch button in the same step: a wins with
## 0.5 + (att(wrestling) - opp) x 1.0.
const SCRAMBLE_BASE := 0.5
const SCRAMBLE_MUL := 1.0
const DIVE_RANGE := 2.0
const DIVE_TIME := 0.5
## Possible this long into the fall (s); the punch of a diving punch lands at this share of the way.
const DIVE_FALL_AFTER := 0.3
## (which then takes DIVE_PUNCH_LEN times as long: he settles after it).
const DIVE_PUNCH_LEN := 1.25
const DIVE_HIT := 0.72
## The one who dives covers the whole way himself: from further away it takes longer (mean speed, m/s).
const DIVE_SPEED := 4.0
## A fighter dived on while he is on his knees lands on his back, his hips this far behind (m).
const DIVE_KNOCK_BACK := 0.5

# --- Ground positions -----------------------------------------------------------
const GROUND_STATES: Array[StringName] = [&"guard", &"half_guard", &"side_control", &"mount", &"back"]
## Next rung for the top fighter (advance). In &"back" the advance starts the choke instead
## (the takedown button starts the submission in every position that has one, see SUBS).
const ADVANCE_TO := {
	&"guard": &"half_guard", &"half_guard": &"side_control", &"side_control": &"mount", &"mount": &"back",
}
## One rung down for the bottom fighter (escape). Guard has no escape (get up or sweep).
const ESCAPE_TO := {
	&"half_guard": &"guard", &"side_control": &"guard", &"mount": &"half_guard", &"back": &"guard",
}
## Base lengths of the transitions (skill and tiredness: GrappleSystem.transition_time).
const ADVANCE_TIME := 1.0
const ESCAPE_TIME := 1.0
const SWEEP_TIME := 1.0
const GETUP_TIME := 1.1
## Top disengages (always succeeds).
const DISENGAGE_TIME := 0.5

# --- The position duel ------------------------------------------------------------
# A transition (advance, escape, sweep, get-up) goes in a direction the opponent can see and
# block by holding the same direction (CombatCommands.deny). See the contract, section 3.
## Directions of CombatCommands.grapple_dir / deny: as seen on the screen, the same for both.
const LEFT := &"left"
const RIGHT := &"right"
const UP := &"up"
const DOWN := &"down"
## Transitions and their base length. advance / escape go left or right (the fighter's
## choice), a get-up goes up and a sweep down.
const TRANSITIONS := {
	&"advance": ADVANCE_TIME, &"escape": ESCAPE_TIME, &"sweep": SWEEP_TIME, &"getup": GETUP_TIME,
	&"turn": TURN_TIME, &"legs": LEGS_TIME,
}
## Length x (1.5 - 0.6 x skill), up to 25 % longer when tired (StaminaSystem.fatigue_level).
const SKILL_TIME_BASE := 1.5
const SKILL_TIME_MUL := 0.6
const FATIGUE_TIME := 0.25
## A block stops the transition from DENY_FROM seconds after its start (it visibly begins)
## until DENY_UNTIL of its length, once it has been held for DENY_HOLD seconds.
const DENY_FROM := 0.25
const DENY_UNTIL := 0.72
const DENY_HOLD := 0.1
## Holding a block costs stamina per second, stopping a transition with it costs this much
## (nothing when it was timed: taken up after the transition started). Too tired: no block.
const DENY_DRAIN := 3.0
const DENY_COST := 2.0
const DENY_MIN_STAMINA := 3.0
## The blocked fighter: extra stamina, and off balance (no action, no block, no cover) for
## this long after a normal block, a timed block and a transition that was held by strength.
const DENIED_COST := 4.0
const DENIED_TIME := 0.5
const COUNTERED_TIME := 0.75
const HELD_TIME := 0.45
## After a timed block: this long the blocker's own next transition is a counter: free,
## faster and harder to hold.
const COUNTER_WINDOW := 0.9
const COUNTER_TIME_MUL := 0.7
const COUNTER_BONUS := 0.2
## Transition against a block held in the wrong direction / while the opponent strikes.
const WRONG_SIDE_BONUS := 0.15
const BUSY_BONUS := 0.1
## A press during the own transition follows up at once when it goes through: a little faster
## than a fresh one, for some extra stamina.
const CHAIN_TIME_MUL := 0.85
const CHAIN_COST := 2.0
## A press during the own strike or while off balance is kept this long.
const PRESS_BUFFER := 0.25

# Chance that an unblocked transition gets through, decided at DENY_UNTIL. Skill on top =
# att(ground_control), on the bottom = the mean of ground_control and submission_attack.
## advance: 0.72 + (top skill - bottom skill) x 0.5 + 0.1 if the bottom covers up - 0.1 in guard.
const ADVANCE_BASE := 0.72
const ADVANCE_MUL := 0.5
const ADVANCE_COVER_BONUS := 0.1
const ADVANCE_GUARD_PENALTY := 0.1
## Taking the back (mount -> back) is a submission skill:
## + BACK_TAKE_SUB_MUL x (att(submission_attack) - SINK_SKILL_REF).
const BACK_TAKE_SUB_MUL := 1.0
## escape: 0.62 + (bottom skill - top skill) x 0.5 - POSITION_HOLD[state].
const ESCAPE_BASE := 0.62
const ESCAPE_MUL := 0.5
const POSITION_HOLD := {
	&"half_guard": 0.0, &"side_control": 0.05, &"mount": 0.15, &"back": 0.2,
}
## Escaping the back also gets harder with the top's choke threat:
## hold += BACK_HOLD_SUB_MUL x att(top submission_attack).
const BACK_HOLD_SUB_MUL := 0.15
## Escapes never drop below this, so a weaker fighter under a strong top still
## gets out now and then instead of being held until the finish.
const ESCAPE_MIN := 0.3
## sweep: 0.5 + (bottom skill - top skill) x 0.5 + 0.1 from guard.
const SWEEP_BASE := 0.5
const SWEEP_MUL := 0.5
const SWEEP_GUARD_BONUS := 0.1
## Where the new top lands after a sweep from guard / from half guard.
const SWEEP_TO := {&"guard": &"half_guard", &"half_guard": &"guard"}
## After a successful sweep neither fighter can start a sweep for this long (no sweep loops).
const SWEEP_COOLDOWN := 2.0
## getup: 0.6 + (att(takedown_defense) - opp.att(ground_control)) x 0.5.
const GETUP_BASE := 0.6
const GETUP_MUL := 0.5
## Getting up under a submission specialist risks the back:
## - GETUP_SUB_MUL x (att(top submission_attack) - SINK_SKILL_REF).
const GETUP_SUB_MUL := 0.3
## Stamina for a position action: actor / the other fighter (without stopping his recovery).
const ACTION_COST := 8.0
const SCRAMBLE_COST := 1.0
const STANDUP_TIME := 0.8
## Centre distance after a stand-up.
const STANDUP_DISTANCE := 1.0
## Referee stand-up after this long on the ground without a landed strike or position change.
const STALL_TIME := 15.0
## ...and this long after the bell at the end of a round: first they let go.
const BELL_STANDUP_DELAY := 0.45

# --- Grapple strikes ------------------------------------------------------------
## Timed strikes without hit spheres: each lands at `windup` and ends at windup + recovery.
const STRIKES := {
	&"g_punch": {id = &"g_punch", windup = 0.18, recovery = 0.25, zone = &"head", damage = 5.5},
	&"g_elbow": {id = &"g_elbow", windup = 0.30, recovery = 0.35, zone = &"head", damage = 8.0},
	&"g_body": {id = &"g_body", windup = 0.2, recovery = 0.25, zone = &"body", damage = 5.0},
	&"g_up_punch": {id = &"g_up_punch", windup = 0.2, recovery = 0.3, zone = &"head", damage = 3.0},
	&"knee": {id = &"knee", windup = 0.25, recovery = 0.3, zone = &"body", damage = 5.0},
	&"short_punch": {id = &"short_punch", windup = 0.15, recovery = 0.25, zone = &"head", damage = 4.5},
	&"c_elbow": {id = &"c_elbow", windup = 0.26, recovery = 0.34, zone = &"head", damage = 6.0},
}
const POSITION_STRIKE_MUL := {
	&"guard": 0.5, &"half_guard": 0.65, &"side_control": 0.8, &"mount": 1.05, &"back": 0.75, &"clinch": 1.0,
}
const STRIKE_COST := 3.0
## Head health lost per damage of a clinch or ground strike, like CombatSystem.HEAD_WEAR on the feet: the
## daze and the referee's stoppage come from the full damage.
const HEAD_WEAR := 0.35
## A good guard (guard and half guard) smothers ground and pound: strikes from the top are
## x (GUARD_DEF_BASE - GUARD_DEF_MUL x att(bottom submission_defense)), at most 1.
const GUARD_DEF_BASE := 1.2
const GUARD_DEF_MUL := 0.5
## Ground bottom covering up: head damage from ground strikes x this.
const COVER_HEAD_MUL := 0.35
## Clinch strikes into a guard.
const CLINCH_BLOCK_MUL := 0.3
## Guard / cover weight from which a grapple strike counts as covered or blocked.
const COVER_THRESHOLD := 0.5

# --- Submissions (docs/aufgabegriffe.md) ------------------------------------------
## The first submission of a position (SUBS, by state) and the others (MORE_SUBS, by id).
## - role: who applies it; name: as shown at the end of the fight
## - sink: added to the chance to lock it (sink_chance)
## - rate: progress and what a press of the defence takes back x this (the choke from the back is the
##   reference): quicker to an end, whichever way it goes
## - time: length of the reach x this
## - recover: off balance (s) when it does not lock or is broken: the price of the gamble
const SUBS := {
	&"back": { id = &"rnc", role = &"top", name = "Rear-naked choke", sink = 0.0, rate = 1.0, time = 1.0, recover = 0.0 },
	&"side_control": { id = &"americana", role = &"top", name = "Americana", sink = -0.15, rate = 1.3, time = 1.4, recover = 0.6 },
	&"mount": { id = &"arm_triangle", role = &"top", name = "Arm triangle", sink = -0.1, rate = 1.15, time = 1.4, recover = 0.6 },
	&"guard": { id = &"guillotine", role = &"bottom", name = "Guillotine", sink = -0.15, rate = 1.25, time = 1.4, recover = 0.6 },
}

## - side: pressed with this direction, where the same button has a first one already
const MORE_SUBS := {
	&"armbar": { id = &"armbar", state = &"mount", role = &"top", side = RIGHT, name = "Armbar", sink = -0.2, rate = 1.6, time = 2.2, recover = 1.1 },
	&"triangle": { id = &"triangle", state = &"guard", role = &"bottom", side = RIGHT, name = "Triangle", sink = -0.15, rate = 1.15, time = 2.0, recover = 0.9 },
	&"ankle_lock": { id = &"ankle_lock", state = &"guard", role = &"top", side = &"", name = "Ankle lock", sink = -0.2, rate = 1.45, time = 2.15, recover = 1.0 },
}

# The standing guillotine: the answer to a shot (advance while the shooter comes in, or once he is
# stuffed). It locks at once or not at all; then both go down into the guard, he with his head caught.
## Centre distance for it, and what it costs to try while the shot is still coming.
const NECK_RANGE := 1.0
const NECK_EARLY := 0.25
const NECK_BONUS := 0.05
const NECK_COST := 6.0
const NECK_MISS_TIME := 0.5
## A press during the own sprawl waits this long for the shooter to be stuffed.
const NECK_WAIT := 0.45
const PULL_TIME := 1.25

# The numbers below started as the rear-naked choke's and hold for all of them.
const NO_SUB := {}
const CHOKE_SINK_TIME := 0.6
## Sink: 0.5 + (att(submission_attack) - opp.att(submission_defense)) x 0.8, -0.2 if blocked.
const SINK_BASE := 0.5
const SINK_MUL := 0.8
const SINK_BLOCK_PENALTY := 0.2
const SINK_FAIL_COOLDOWN := 3.0
## Submission skill: sink chance += SINK_SKILL_MUL x (att(submission_attack) - SINK_SKILL_REF),
## sink time x (SINK_TIME_BASE - SINK_TIME_MUL x att(submission_attack)).
const SINK_SKILL_MUL := 0.4
const SINK_SKILL_REF := 0.5
const SINK_TIME_BASE := 1.3
const SINK_TIME_MUL := 0.5
const CHOKE_START := 0.22
## choke/s = 0.18 x (0.5 + att(submission_attack) x 0.6) x (1.3 - 0.6 x opp stamina / max).
const CHOKE_RATE := 0.18
const CHOKE_ATTACK_BASE := 0.5
const CHOKE_ATTACK_MUL := 0.6
const CHOKE_STAMINA_BASE := 1.3
const CHOKE_STAMINA_MUL := 0.6
## The duel gets quicker the longer the hold is on: after a moment to react (HOLD s) everything in it, the
## progress, what a press takes back and what both pay for it, grows by RISE per second up to MAX times.
## So it is decided in 4 to 8 s, while the balance of the two sides stays as it was.
const SUB_PACE_HOLD := 1.0
const SUB_PACE_RISE := 0.5
const SUB_PACE_MAX := 3.0
## Choke rate multiplier while the bottom holds block (hand fighting).
const CHOKE_BLOCK_MUL := 0.7
## Each hand-fighting press: choke -= 0.042 x (0.4 + att(submission_defense)) x StaminaSystem.GRIP,
## costs 2.8 stamina.
const HAND_FIGHT_RELIEF := 0.042
const HAND_FIGHT_BASE := 0.4
const HAND_FIGHT_COST := 2.8
## Length of the &"hand_fight" animation action (restarts on every press).
const HAND_FIGHT_TIME := 0.3
const CHOKE_TOP_DRAIN := 2.0
const CHOKE_BREAK_COOLDOWN := 4.0
const CHOKE_BREAK_COST := 10.0

# --- Fight end / layout ---------------------------------------------------------
## After a finish in a grapple state, the winner stands up after this long.
const POST_FIGHT_STANDUP_DELAY := 1.5
## Longer after a submission that has left the position: he has to untangle his legs first.
const POST_FIGHT_UNTANGLE := 0.7
## ...and takes his time (STANDUP_TIME is for two fighters getting up into the next exchange).
const POST_FIGHT_STANDUP_TIME := 1.3
## Distance (m) the winner stands from the loser after a finish on the ground.
const POST_FIGHT_DISTANCE := 1.0
const LAYOUT_RATE := 10.0
const ANCHOR_FENCE_MARGIN := 1.1
const CAGE_INRADIUS := 4.6
## Top fighter (clinch: `control`) relative to the bottom fighter (clinch: `held`) at the
## anchor: hip position = anchor + fwd x forward + lat x left, yaw = anchor yaw + yaw_off.
const LAYOUT := {
	&"clinch": {fwd = 0.6, lat = 0.0, yaw_off = PI},
	&"takedown": {fwd = 0.35, lat = 0.0, yaw_off = PI},
	&"guard": {fwd = 0.5, lat = 0.0, yaw_off = PI},
	&"half_guard": {fwd = 0.35, lat = 0.1, yaw_off = PI},
	&"side_control": {fwd = -0.3, lat = 0.45, yaw_off = -PI / 2.0},
	&"mount": {fwd = -0.05, lat = 0.0, yaw_off = PI},
	&"back": {fwd = -0.3, lat = 0.0, yaw_off = 0.0},
}

const _PUNCH_MAP := {
	&"jab": &"g_punch", &"cross": &"g_punch", &"uppercut": &"g_punch",
	&"lead_hook": &"g_elbow", &"rear_hook": &"g_elbow", &"elbow": &"g_elbow", &"superman": &"g_punch",
}


static func is_transition(action: StringName) -> bool:
	return action == &"advance" or action == &"escape" or action == &"sweep" or action == &"getup" \
			or action == &"turn" or action == &"legs"


## Part of the swing round (0..1) done after the share `x` of its time: it gets going, is fastest in the
## middle and brings him against the fence with some speed left.
static func swing_way(x: float) -> float:
	var v := clampf(x, 0.0, 1.0)
	return 0.35 * v + 0.65 * v * v * (3.0 - 2.0 * v)


## Submission fighter `role` reaches for in `state` with the direction `dir`, {} for none.
static func sub_of(state: StringName, role: StringName, dir: StringName = &"") -> Dictionary:
	for id: StringName in MORE_SUBS:
		var m: Dictionary = MORE_SUBS[id]
		if m.state == state and m.role == role and (m.side == &"" or m.side == dir):
			return m
	var d: Dictionary = SUBS.get(state, NO_SUB)
	return d if not d.is_empty() and d.role == role else NO_SUB


static func sub_by_id(id: StringName) -> Dictionary:
	if MORE_SUBS.has(id):
		return MORE_SUBS[id]
	for st: StringName in SUBS:
		if SUBS[st].id == id:
			return SUBS[st]
	return NO_SUB


## Position a submission belongs to, &"" if unknown.
static func sub_state(id: StringName) -> StringName:
	if MORE_SUBS.has(id):
		return MORE_SUBS[id].state
	for st: StringName in SUBS:
		if SUBS[st].id == id:
			return st
	return &""


## Role that applies the first submission of `state`, &"" where there is none.
static func sub_role(state: StringName) -> StringName:
	return SUBS[state].role if SUBS.has(state) else &""


static func sub_name(id: StringName) -> String:
	var d := sub_by_id(id)
	return d.name if not d.is_empty() else "Submission"


static func is_ground_state(state: StringName) -> bool:
	return state == &"guard" or state == &"half_guard" or state == &"side_control" \
			or state == &"mount" or state == &"back"


## Grapple strike for a strike key pressed in a grapple state, or &"" for none.
## `role` is &"control"/&"held" (clinch) or &"top"/&"bottom" (ground). The caller turns a
## top's punch into &"g_body" when body_level is held.
static func map_strike(state: StringName, role: StringName, strike_id: StringName) -> StringName:
	if not StrikeData.STRIKES.has(strike_id):
		return &""
	var kind: StringName = StrikeData.STRIKES[strike_id].kind
	if state == &"clinch":
		if strike_id == &"elbow":
			return &"c_elbow"
		return &"knee" if kind == &"kick" else &"short_punch"
	if not is_ground_state(state):
		return &""
	if role == &"top":
		if kind == &"kick":
			return &"g_body"
		var g: StringName = _PUNCH_MAP[strike_id]
		if g == &"g_elbow" and state == &"guard":
			return &"g_punch"  # no elbows from inside the closed guard
		return g
	if role == &"bottom" and state == &"guard" and kind == &"punch":
		return &"g_up_punch"
	return &""
