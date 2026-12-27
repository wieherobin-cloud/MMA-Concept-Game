class_name StrikeData
extends RefCounted
## Strike definitions (port of src/combat/StrikeData.ts). Key bindings live in
## InputSetup (HUD), not here.
##
## Fighter-local points (`from`, `to`): Vector3(x = + fighter's LEFT, y = height in m for a
## 1.0 height scale, z = + forward). Fighters fight orthodox: the LEFT hand/leg leads.
##
## Fields per strike:
## - id, name, kind (&"punch"/&"kick"), limb (&"hand_l"/&"hand_r"/&"foot_l"/&"foot_r":
##   the animation extends this limb along the path), path (&"straight"/&"hook"/
##   &"uppercut"/&"kick": pose family for the animation)
## - startup, active, recovery: phase durations (s) at full stamina (scaled by attribute
##   speed and fatigue)
## - from, to: the hit-sphere centre travels linearly from `from` to `to` during the active
##   phase (head level); body-level punches add `body_drop` (negative) to y
## - hit_radius; zone the strike targets at head level (body-level punches target &"body");
##   can_target_body: whether the body-level modifier applies (punches except the uppercut)
## - damage: base health damage before attribute / defence / fatigue / block modifiers
## - stamina_cost: stamina to throw (before the attribute modifier)
## - hitstun, blockstun: defender stun in seconds
## - move_speed_mul: movement speed multiplier while throwing
## - cancel_window: last part of recovery (s) during which a buffered next strike may start
##   early (combo cancel); 0 = no cancel
## - optional: knockback (multiplier, default 1); lunge (m/s the body is carried forward from
##   LUNGE_FROM of the startup until the strike lands or the target is in reach); airborne
##   (both feet leave the mat, FighterAnimator)
## - limb &"elbow_r": the hit sphere is the elbow, not the glove
##
## Initial tuning. Reach (`to` z) is measured from the fighter's centre; two fighters at the
## 0.68 m minimum separation are well inside punch range, the striker's preferred range
## (1.8 m) is just outside a jab and inside a kick when stepping in.
## Head height ~1.68 m, torso ~1.0-1.45 m, legs 0.05-0.85 m.

const STRIKE_IDS: Array[StringName] = [
	&"jab", &"cross", &"lead_hook", &"rear_hook", &"uppercut", &"leg_kick", &"body_kick", &"head_kick",
	&"superman", &"elbow", &"front_kick", &"spin_kick",
]

## How far the hips follow when the contact stops a strike short: straight kicks keep the leg
## long and stay back, everything else folds the limb.
const CONTACT_HIP := 0.4
const CONTACT_HIP_STRAIGHT := 0.55
## Share of the startup after which a lunge begins.
const LUNGE_FROM := 0.35

const STRIKES := {
	&"jab": {
		id = &"jab", name = "Jab", kind = &"punch", limb = &"hand_l", path = &"straight",
		startup = 0.1, active = 0.06, recovery = 0.18,
		from = Vector3(0.14, 1.5, 0.45), to = Vector3(0.08, 1.6, 1.05), hit_radius = 0.09,
		zone = &"head", can_target_body = true, body_drop = -0.38,
		damage = 4.0, stamina_cost = 2.5, hitstun = 0.18, blockstun = 0.12, move_speed_mul = 0.7, cancel_window = 0.1,
	},
	&"cross": {
		id = &"cross", name = "Cross", kind = &"punch", limb = &"hand_r", path = &"straight",
		startup = 0.14, active = 0.06, recovery = 0.24,
		from = Vector3(-0.14, 1.5, 0.4), to = Vector3(0.0, 1.6, 1.1), hit_radius = 0.09,
		zone = &"head", can_target_body = true, body_drop = -0.38,
		damage = 8.0, stamina_cost = 4.5, hitstun = 0.25, blockstun = 0.16, move_speed_mul = 0.55, cancel_window = 0.12,
	},
	&"lead_hook": {
		id = &"lead_hook", name = "Lead hook", kind = &"punch", limb = &"hand_l", path = &"hook",
		startup = 0.16, active = 0.07, recovery = 0.28,
		from = Vector3(0.5, 1.58, 0.55), to = Vector3(-0.05, 1.6, 0.85), hit_radius = 0.1,
		zone = &"head", can_target_body = true, body_drop = -0.4,
		damage = 10.0, stamina_cost = 5.5, hitstun = 0.3, blockstun = 0.18, move_speed_mul = 0.45, cancel_window = 0.12,
	},
	&"rear_hook": {
		id = &"rear_hook", name = "Rear hook", kind = &"punch", limb = &"hand_r", path = &"hook",
		startup = 0.19, active = 0.07, recovery = 0.32,
		from = Vector3(-0.5, 1.58, 0.5), to = Vector3(0.05, 1.6, 0.85), hit_radius = 0.1,
		zone = &"head", can_target_body = true, body_drop = -0.4,
		damage = 12.0, stamina_cost = 6.5, hitstun = 0.32, blockstun = 0.2, move_speed_mul = 0.4, cancel_window = 0.1,
	},
	&"uppercut": {
		id = &"uppercut", name = "Uppercut", kind = &"punch", limb = &"hand_r", path = &"uppercut",
		startup = 0.17, active = 0.07, recovery = 0.3,
		from = Vector3(-0.06, 1.15, 0.55), to = Vector3(0.0, 1.62, 0.78), hit_radius = 0.1,
		zone = &"head", can_target_body = false, body_drop = 0.0,
		damage = 11.0, stamina_cost = 6.0, hitstun = 0.32, blockstun = 0.2, move_speed_mul = 0.4, cancel_window = 0.1,
	},
	&"leg_kick": {
		id = &"leg_kick", name = "Leg kick", kind = &"kick", limb = &"foot_r", path = &"kick",
		startup = 0.24, active = 0.08, recovery = 0.34,
		from = Vector3(-0.55, 0.42, 0.55), to = Vector3(0.15, 0.45, 1.05), hit_radius = 0.11,
		zone = &"legs", can_target_body = false, body_drop = 0.0,
		damage = 7.0, stamina_cost = 8.0, hitstun = 0.28, blockstun = 0.18, move_speed_mul = 0.25, cancel_window = 0.0,
	},
	&"body_kick": {
		id = &"body_kick", name = "Body kick", kind = &"kick", limb = &"foot_r", path = &"kick",
		startup = 0.3, active = 0.08, recovery = 0.4,
		from = Vector3(-0.6, 1.05, 0.6), to = Vector3(0.1, 1.15, 1.15), hit_radius = 0.12,
		zone = &"body", can_target_body = false, body_drop = 0.0,
		damage = 13.0, stamina_cost = 11.0, hitstun = 0.36, blockstun = 0.24, move_speed_mul = 0.2, cancel_window = 0.0,
	},
	&"head_kick": {
		id = &"head_kick", name = "Head kick", kind = &"kick", limb = &"foot_r", path = &"kick",
		startup = 0.38, active = 0.08, recovery = 0.48,
		from = Vector3(-0.6, 1.45, 0.6), to = Vector3(0.1, 1.65, 1.2), hit_radius = 0.12,
		zone = &"head", can_target_body = false, body_drop = 0.0,
		damage = 20.0, stamina_cost = 14.0, hitstun = 0.45, blockstun = 0.3, move_speed_mul = 0.15, cancel_window = 0.0,
	},
	# Leaping cross: closes the distance, slow and open when it misses.
	&"superman": {
		id = &"superman", name = "Superman punch", kind = &"punch", limb = &"hand_r", path = &"straight",
		startup = 0.32, active = 0.07, recovery = 0.42,
		from = Vector3(-0.14, 1.55, 0.45), to = Vector3(0.0, 1.62, 1.12), hit_radius = 0.1,
		zone = &"head", can_target_body = false, body_drop = 0.0,
		damage = 14.0, stamina_cost = 10.0, hitstun = 0.36, blockstun = 0.24, move_speed_mul = 0.6, cancel_window = 0.0,
		knockback = 1.5, lunge = 3.4, airborne = true,
	},
	# Rear elbow: very short, fast and heavy.
	&"elbow": {
		id = &"elbow", name = "Elbow", kind = &"punch", limb = &"elbow_r", path = &"elbow",
		startup = 0.14, active = 0.07, recovery = 0.3,
		from = Vector3(-0.36, 1.5, 0.3), to = Vector3(-0.02, 1.58, 0.62), hit_radius = 0.09,
		zone = &"head", can_target_body = false, body_drop = 0.0,
		damage = 12.0, stamina_cost = 6.0, hitstun = 0.3, blockstun = 0.18, move_speed_mul = 0.45, cancel_window = 0.1,
	},
	# Push kick to the body: little damage, long, shoves the opponent out of range.
	&"front_kick": {
		id = &"front_kick", name = "Front kick", kind = &"kick", limb = &"foot_r", path = &"front",
		startup = 0.24, active = 0.08, recovery = 0.36,
		from = Vector3(-0.12, 0.95, 0.55), to = Vector3(-0.03, 1.12, 1.22), hit_radius = 0.11,
		zone = &"body", can_target_body = false, body_drop = 0.0,
		damage = 8.0, stamina_cost = 7.5, hitstun = 0.3, blockstun = 0.2, move_speed_mul = 0.3, cancel_window = 0.0,
		knockback = 4.0,
	},
	# Spinning back kick to the body: long wind-up, the back is turned, brutal when it lands.
	&"spin_kick": {
		id = &"spin_kick", name = "Spinning back kick", kind = &"kick", limb = &"foot_r", path = &"spin",
		startup = 0.44, active = 0.08, recovery = 0.52,
		from = Vector3(0.0, 0.98, 0.5), to = Vector3(0.0, 1.12, 1.2), hit_radius = 0.12,
		zone = &"body", can_target_body = false, body_drop = 0.0,
		damage = 19.0, stamina_cost = 14.0, hitstun = 0.42, blockstun = 0.3, move_speed_mul = 0.2, cancel_window = 0.0,
		knockback = 2.2, lunge = 0.6,
	},
}


static func contact_hip(def: Dictionary) -> float:
	return CONTACT_HIP_STRAIGHT if straight_kick(def) else CONTACT_HIP


## Front and spinning back kick: the support foot steps with the hips.
static func straight_kick(def: Dictionary) -> bool:
	return def.path == &"front" or def.path == &"spin"


## Definition of a strike id (read-only Dictionary).
static func get_def(id: StringName) -> Dictionary:
	return STRIKES[id]


## Total strike duration at a given time scale.
static func strike_duration(def: Dictionary, time_scale: float = 1.0) -> float:
	return (float(def.startup) + float(def.active) + float(def.recovery)) * time_scale


## Effective level (&"head"/&"body") of a strike given the body-level modifier.
static func strike_level(def: Dictionary, body_level: bool) -> StringName:
	return &"body" if body_level and def.can_target_body else &"head"


## Phase (&"startup"/&"active"/&"recovery") at strike time t.
static func phase_at(def: Dictionary, time_scale: float, t: float) -> StringName:
	if t < float(def.startup) * time_scale:
		return &"startup"
	if t < (float(def.startup) + float(def.active)) * time_scale:
		return &"active"
	return &"recovery"


## 0..1 progress through the active phase at strike time t.
static func active_progress(def: Dictionary, time_scale: float, t: float) -> float:
	var p := (t - float(def.startup) * time_scale) / (float(def.active) * time_scale)
	return clampf(p, 0.0, 1.0)
