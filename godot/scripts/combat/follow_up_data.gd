class_name FollowUpData
extends RefCounted
## Striking a fighter who falls or lies on the mat (docs/nachsetzen.md). Static data only.
## Balance assumptions, measured with tests/follow_up_report.gd.

## Strikes: impact at `windup`, over at windup + recovery. `zone` for punches is the head, or the
## body while the body key is held. No strike goes to the head with a foot and none comes straight down
## on the back of the head (unified rules).
const MOVES := {
	&"fu_straight": {id = &"fu_straight", name = "Follow-up punch", windup = 0.22, recovery = 0.24, damage = 6.5, cost = 4.0, kind = &"punch"},
	&"fu_hook": {id = &"fu_hook", name = "Follow-up hook", windup = 0.26, recovery = 0.28, damage = 8.0, cost = 5.0, kind = &"punch"},
	&"fu_upper": {id = &"fu_upper", name = "Follow-up uppercut", windup = 0.26, recovery = 0.3, damage = 8.5, cost = 5.5, kind = &"punch"},
	&"fu_hammer": {id = &"fu_hammer", name = "Hammerfist", windup = 0.24, recovery = 0.24, damage = 7.0, cost = 4.0, kind = &"punch"},
	&"fu_elbow": {id = &"fu_elbow", name = "Dropping elbow", windup = 0.36, recovery = 0.42, damage = 10.0, cost = 6.5, kind = &"elbow"},
	&"fu_kick": {id = &"fu_kick", name = "Kick on the ground", windup = 0.32, recovery = 0.36, damage = 8.5, cost = 8.0, kind = &"kick"},
	&"fu_upkick": {id = &"fu_upkick", name = "Upkick", windup = 0.24, recovery = 0.4, damage = 7.0, cost = 8.0, kind = &"kick"},
	&"fu_dive": {id = &"fu_dive", name = "Diving punch", windup = 0.0, recovery = 0.0, damage = 11.0, cost = 10.0, kind = &"punch"},
}
## A strike that catches him before he has landed.
const CATCH_MUL := 1.1
## Each further clean hit in the same knockdown is worth this share less, down to the minimum.
const SERIES_LOSS := 0.1
const SERIES_MIN := 0.6
## Covering up on the mat: head damage x this; possible this long after the landing (s), and it
## costs time: he gets up later by this share of the time he covers, at most COVER_MAX s.
const COVER_MUL := 0.3
const COVER_AFTER := 0.35
const COVER_SLOW := 0.4
const COVER_MAX := 1.2
## Getting up he can still be caught for this long (s).
const GETUP_OPEN := 0.35
## The next strike may start after this share of the recovery; without one he straightens up after REST s.
const CHAIN := 0.5
const REST := 0.35
## Way (m) he covers on his own to get at him, its speed (m/s), and how long it takes at the most (s).
const REACH := 1.75
const SPEED := 2.9
const MAX_WINDUP := 0.62
## A target this much further off (m) than planned is missed.
const MISS := 0.32
## Standing off the target (m), low / high target, kicks.
const OFF_LOW := 0.5
const OFF_HIGH := 0.68
const OFF_KICK := 0.72
## Astride him: hips this far (m) behind his head, coming from his feet within this angle (cosine).
const ASTRIDE_BACK := 0.5
const ASTRIDE_COS := 0.6
## Distance (m) from where the other one gets up, to which he steps back.
const CLEAR := 0.95
## Upkick: range from the hips (m), earliest after the landing (s), way he is kicked back (m) and stun (s).
const UPKICK_RANGE := 1.2
const UPKICK_AFTER := 0.5
const UPKICK_PUSH := 0.6
const UPKICK_STUN := 0.45
const UPKICK_COOLDOWN := 1.2

const STANDING := {
	&"jab": &"fu_straight", &"cross": &"fu_straight", &"lead_hook": &"fu_hook", &"rear_hook": &"fu_hook",
	&"uppercut": &"fu_upper", &"elbow": &"fu_elbow", &"superman": &"fu_dive",
	&"leg_kick": &"fu_kick", &"body_kick": &"fu_kick", &"head_kick": &"fu_kick", &"front_kick": &"fu_kick", &"spin_kick": &"fu_kick",
}


## Follow-up for a strike key against a fighter who lies like `lie` (FollowUpSystem.lie_of), with his
## head `head_y` m above the mat when it lands.
static func map(strike: StringName, lie: StringName, head_y: float) -> StringName:
	var id: StringName = STANDING.get(strike, &"")
	if id == &"fu_upper" and head_y < 0.45:
		return &"fu_hammer"  # nothing to get under
	if id == &"fu_elbow" and (lie == &"knees" or head_y > 0.45):
		return &"fu_hook"  # it would come down on the back of the head
	return id
