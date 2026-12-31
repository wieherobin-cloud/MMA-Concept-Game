class_name FighterCombatState
extends RefCounted
## Per-fighter combat state, owned and advanced by CombatSystem (StrikeSystem,
## StaminaSystem, DefenseSystem). Holds the current strike, the buffered next strike, stun
## timers, guard weight, stamina and last-hit info for the animation. Previous-step copies
## of the time-like values are kept so get_anim_state() can interpolate between steps.

## How long (s) a received hit stays visible to the animation (hit_zone non-empty).
const HIT_MEMORY := 1.0
## `def` while no strike is in progress (read-only, shared).
const NO_DEF := {}

## FighterAttributes attribute sub-dictionary (punch_power, ...).
var attributes: Dictionary
var stamina: float = StaminaSystem.MAX
var max_stamina: float = StaminaSystem.MAX

# --- Current strike -----------------------------------------------------------
## Current strike id, &"" when idle.
var strike: StringName = &""
## StrikeData.STRIKES[strike], or NO_DEF when idle.
var def: Dictionary = NO_DEF
## &"startup" / &"active" / &"recovery".
var phase: StringName = &"startup"
## &"head" / &"body".
var level: StringName = &"head"
## Seconds since the current strike started (end of this step).
var elapsed: float = 0.0
## `elapsed` at the end of the previous step (0 if the strike started this step).
var prev_elapsed: float = 0.0
## Phase duration multiplier fixed at strike start (attribute speed x fatigue).
var time_scale: float = 1.0
## Force left in it, fixed at its start as well (StaminaSystem.POWER).
var power: float = 1.0
## The current strike already connected (hit or blocked); each strike hits at most once.
var has_hit: bool = false
## Share of the active phase after which it connected (end of that step), -1 = not yet, and
## whether it was blocked: for the animation and the hurt proxy (StrikeContact).
var contact_share: float = -1.0
var hit_guard: bool = false
## The strike before it as it was when it was cut off (by a hit, by the next strike) or ended, and
## the seconds since: the body needs a moment to leave it (HurtProxy).
var cut_strike: StringName = &""
var cut_level: StringName = &"head"
var cut_elapsed: float = 0.0
var cut_scale: float = 1.0
var cut_hit: bool = false
var cut_share: float = -1.0
var cut_guard: bool = false
var cut_age: float = 0.0
## A head strike touched the torso but not (yet) the head. Resolved as a reduced &"body" hit
## at the end of the active phase unless the head is hit first.
var fallback_pending: bool = false
var fallback_pos: Vector3 = Vector3.ZERO

# --- Buffered next strike -----------------------------------------------------
var queued: StringName = &""
var queued_body_level: bool = false
var queued_age: float = 0.0

# --- Stun / defence / stamina timers ------------------------------------------
var hitstun: float = 0.0
var blockstun: float = 0.0
## Seconds until stamina regen may start.
var regen_delay: float = 0.0
var guard: float = 0.0
var prev_guard: float = 0.0

# --- Head movement (EvadeSystem) and momentum ---------------------------------
## Current evade (EvadeSystem.KINDS) or &"", and its time (s) with the previous-step copy.
var evade: StringName = &""
var evade_time: float = 0.0
var prev_evade_time: float = 0.0
var evade_cooldown: float = 0.0
## The current evade made a strike miss.
var evade_hit: bool = false
var queued_evade: StringName = &""
var queued_evade_age: float = 0.0
## Seconds left to answer an evaded strike with a counter.
var counter_window: float = 0.0
## The current strike was started in that window.
var evade_counter: bool = false
## The current strike would have hit without the defender's evade.
var dodged: bool = false
## Forward speed (m/s) this step, and the momentum of the current strike fixed at its start:
## > 0 stepping in, < 0 backing up, 0 standing (StrikeSystem.momentum_for).
var forward_speed: float = 0.0
var momentum: float = 0.0
## Same strike thrown in a row (StrikeSystem.staleness): its id, count and seconds since.
var repeat_id: StringName = &""
var repeat_count: int = 0
var repeat_age: float = 0.0
## Staleness (0, 1, 2 ...) of the current strike, fixed at its start.
var stale: int = 0
## Rhythm (StrikeSystem): strikes since the last pause, seconds without a strike, side of the
## last strike (0 left, 1 right, -1 none), and whether this one started from the wrong side.
var burst: int = 0
var rest: float = 0.0
var last_side: int = -1
var stuck: bool = false
## Clean hits taken in quick succession: each one stuns shorter (CombatSystem.CHAIN_STUN).
var stun_chain: int = 0
## Seconds left off balance after a strike was slipped: no strike, guard or evade.
var off_balance: float = 0.0

# --- Last hit received (animation) --------------------------------------------
var last_hit_zone: StringName = &""
var last_hit_age: float = 0.0
var prev_last_hit_age: float = 0.0
var last_hit_strength: float = 0.0
var last_hit_side: float = 0.0
var last_hit_blocked: bool = false
## Strike id of that hit, whether it was a counter and the leg it hit (0 lead / 1 rear, -1 not
## a leg hit); set by CombatSystem with the fields above (strike-specific hit reactions).
var last_hit_strike: StringName = &""
var last_hit_counter: bool = false
## Clean hits taken so far (CombatSystem / GrappleSystem): picks the hit-reaction variant
## (HitReactions), so the simulation (hurt volumes) knows which one is showing.
var last_hit_seq: int = 0
var last_hit_leg: int = -1
## That clean body hit was a liver shot (DamageSystem body-shot stun, liver tier).
var last_hit_liver: bool = false
## How squarely the last clean head strike landed, 0..1 (HitDetection.head_flush).
var last_hit_flush: float = 0.0

# --- Phase 3 damage state (DamageSystem) ---------------------------------------
## Short-term head trauma; see DamageSystem.
var daze: float = 0.0
## Seconds until daze starts to recover.
var daze_delay: float = 0.0
## Seconds left doubled over after a hurting body shot.
var body_hurt: float = 0.0
## Seconds after a body hurt during which it cannot happen again.
var body_hurt_cooldown: float = 0.0
## Hurt side (0 liver, 1 right, 2 left) and reaction variant of that shot (HurtProxy), -1 = none yet.
var body_hurt_side: int = -1
var body_hurt_var: int = 0
var body_hurt_by: int = 0
## Seconds left of a body-shot stun (DamageSystem.on_clean_hit): cannot strike or block, slowed.
var stun: float = 0.0
## Length of the current / last stun (s), for the animation.
var stun_len: float = 0.0
## Seconds after a stun ends during which it cannot happen again (no stun-lock).
var stun_cooldown: float = 0.0
## Stun rolls made so far (part of the deterministic roll hash).
var stun_rolls: int = 0
var knockdowns: int = 0
## Seconds left after getting up in which nothing knocks him down again.
var getup_guard: float = 0.0
## Head health reached 0 (and he was rocked for it).
var head_out: bool = false
## Clean head hits in a row on the empty head without an answer from him, on the feet
## (DamageSystem, the referee), and the seconds left until the count runs out.
var unanswered: int = 0
var unanswered_left: float = 0.0
## &"" standing, &"falling", &"down", &"getting_up".
var down_state: StringName = &""
var down_timer: float = 0.0
var prev_down_timer: float = 0.0
## How long this knockdown keeps the fighter on the ground (s).
var down_duration: float = 0.0
var fall_kind: StringName = &"back"
var fall_side: float = 0.0
## Zone of the hit that put him down (it decides how he lies; last_hit_zone moves on with later hits).
var last_down_zone: StringName = &""
# --- Striking a downed fighter (FollowUpSystem) -------------------------------------------
## &"" none, &"over" bent over him, &"astride", &"off" getting off him.
var fu_stance: StringName = &""
## Running follow-up (FollowUpData.MOVES) or &"", its time, impact, length, arm / leg (0 left, 1
## right), target zone, whether the impact is past, and a count that changes with every new move.
var fu_strike: StringName = &""
var fu_time: float = 0.0
var prev_fu_time: float = 0.0
var fu_windup: float = 0.0
var fu_len: float = 0.0
var fu_side: int = 0
var fu_zone: StringName = &"head"
var fu_landed: bool = false
var fu_seq: int = 0
## Where he will stand: x, yaw, z.
var fu_spot: Vector3 = Vector3.ZERO
var ko: bool = false
## A leg that has already given way once.
var leg_out_l: bool = false
var leg_out_r: bool = false
## Won the fight; celebrate_timer counts from the end of the fight.
var won: bool = false
var celebrate_timer: float = 0.0
## Lost the fight (render only, never read by the simulation): CombatAnimState.lost.
var lost: bool = false
## The fight is not on (render only): from the bell to the next round and after the last bell he
## walks and stands at ease (CombatAnimState.at_ease).
var resting: bool = false
## Animation values refreshed every step by DamageSystem.step (need health).
## Rocked this step (DamageSystem.is_rocked), for code that has no health at hand.
var rocked: bool = false
var rocked_anim: float = 0.0
## Seconds since the wobble (rocked_anim) began, and where in its round (HurtProxy.ROCK_LOOP) it
## did: the drawn body and the hurt volumes sway together.
var rocked_time: float = 0.0
var prev_rocked_time: float = 0.0
var rocked_from: float = 0.0
var limp_anim: float = 0.0
var limp_leg: int = 0
## Phase 5: clean hits in a row on the ground while helpless (DamageSystem), and the seconds
## left until the count runs out.
var ground_hurt: int = 0
var ground_hurt_left: float = 0.0

# --- Phase 5 grapple view (written by GrappleSystem.post_step, read by get_anim_state) ---
## Pair-level GrappleSystem values copied per fighter, with previous-step copies of the
## time-like values for interpolation. See CombatAnimState for their meaning.
var g_state: StringName = &""
var g_role: StringName = &""
var g_time: float = 0.0
var prev_g_time: float = 0.0
var g_prev_state: StringName = &""
var g_prev_role: StringName = &""
var g_action: StringName = &""
var g_action_time: float = 0.0
var prev_g_action_time: float = 0.0
var g_action_len: float = 0.0
var g_action_ok: bool = false
## The position duel (GrappleSystem): direction of the own running transition (&"" none) and
## whether it can still be blocked, the direction this fighter blocks, the seconds left of his
## counter window, and the seconds he is off balance after a stopped transition.
var g_dir: StringName = &""
var g_open: bool = false
var g_deny: StringName = &""
var g_counter: float = 0.0
var g_recover: float = 0.0
## Clinch at the fence: &"pressing", &"pinned" (his back is on it) or &"" (away from the fence).
var g_cage: StringName = &""
## What is left of the swing round after a turn off the fence (1..0, + turns to the left), and how hard
## he pushes forward in the clinch (-1..1).
var g_swing: float = 0.0
var prev_g_swing: float = 0.0
var g_push: float = 0.0
var g_landing: StringName = &""
## Takedown: the dive comes with a punch.
var g_punch: bool = false
## Takedown after a leg attack at the fence: the side the legs are pulled to, seen from the attacker
## (1 left, -1 right), else 0.
var g_legs: int = 0
var g_choke: float = 0.0
var prev_g_choke: float = 0.0
var g_tapped: bool = false
## The submission that is on or being reached for (GrappleData id, his own first), and whether he applies it.
var g_sub: StringName = &""
var g_sub_mine: bool = false


func _init(p_attributes: Dictionary) -> void:
	attributes = p_attributes


func reset() -> void:
	max_stamina = StaminaSystem.MAX
	stamina = max_stamina
	strike = &""
	def = NO_DEF
	phase = &"startup"
	level = &"head"
	elapsed = 0.0
	prev_elapsed = 0.0
	time_scale = 1.0
	power = 1.0
	has_hit = false
	contact_share = -1.0
	hit_guard = false
	cut_strike = &""
	cut_level = &"head"
	cut_elapsed = 0.0
	cut_scale = 1.0
	cut_hit = false
	cut_share = -1.0
	cut_guard = false
	cut_age = 0.0
	fallback_pending = false
	queued = &""
	queued_body_level = false
	queued_age = 0.0
	hitstun = 0.0
	blockstun = 0.0
	regen_delay = 0.0
	EvadeSystem.clear(self)
	evade_cooldown = 0.0
	evade_hit = false
	queued_evade = &""
	queued_evade_age = 0.0
	counter_window = 0.0
	evade_counter = false
	dodged = false
	forward_speed = 0.0
	momentum = 0.0
	repeat_id = &""
	repeat_count = 0
	repeat_age = 0.0
	stale = 0
	burst = 0
	rest = 0.0
	last_side = -1
	stuck = false
	stun_chain = 0
	off_balance = 0.0
	guard = 0.0
	prev_guard = 0.0
	last_hit_zone = &""
	last_hit_age = 0.0
	prev_last_hit_age = 0.0
	last_hit_strength = 0.0
	last_hit_side = 0.0
	last_hit_blocked = false
	last_hit_strike = &""
	last_hit_counter = false
	last_hit_leg = -1
	last_hit_seq = 0
	last_hit_liver = false
	last_hit_flush = 0.0
	stun = 0.0
	stun_len = 0.0
	stun_cooldown = 0.0
	stun_rolls = 0
	daze = 0.0
	daze_delay = 0.0
	body_hurt = 0.0
	body_hurt_cooldown = 0.0
	body_hurt_side = -1
	body_hurt_var = 0
	body_hurt_by = 0
	knockdowns = 0
	getup_guard = 0.0
	head_out = false
	unanswered = 0
	unanswered_left = 0.0
	down_state = &""
	down_timer = 0.0
	prev_down_timer = 0.0
	down_duration = 0.0
	fall_kind = &"back"
	fall_side = 0.0
	last_down_zone = &""
	fu_stance = &""
	fu_strike = &""
	fu_time = 0.0
	prev_fu_time = 0.0
	fu_landed = false
	ko = false
	leg_out_l = false
	leg_out_r = false
	won = false
	celebrate_timer = 0.0
	lost = false
	resting = false
	rocked = false
	rocked_anim = 0.0
	rocked_time = 0.0
	prev_rocked_time = 0.0
	rocked_from = 0.0
	limp_anim = 0.0
	limp_leg = 0
	ground_hurt = 0
	ground_hurt_left = 0.0
	g_state = &""
	g_role = &""
	g_time = 0.0
	prev_g_time = 0.0
	g_prev_state = &""
	g_prev_role = &""
	g_action = &""
	g_action_time = 0.0
	prev_g_action_time = 0.0
	g_action_len = 0.0
	g_action_ok = false
	g_dir = &""
	g_open = false
	g_deny = &""
	g_counter = 0.0
	g_recover = 0.0
	g_cage = &""
	g_swing = 0.0
	prev_g_swing = 0.0
	g_push = 0.0
	g_landing = &""
	g_punch = false
	g_legs = 0
	g_choke = 0.0
	prev_g_choke = 0.0
	g_tapped = false
	g_sub = &""
	g_sub_mine = false


## A minute in the corner (FightManager): strikes, stuns, daze and guard are over. Stamina, the
## knockdowns so far and legs that have given way stay as they are.
func new_round() -> void:
	var keep_max := max_stamina
	var keep_stamina := stamina
	var keep_knockdowns := knockdowns
	var keep_leg_l := leg_out_l
	var keep_leg_r := leg_out_r
	var keep_seq := last_hit_seq
	var keep_rolls := stun_rolls
	reset()
	max_stamina = keep_max
	stamina = keep_stamina
	knockdowns = keep_knockdowns
	leg_out_l = keep_leg_l
	leg_out_r = keep_leg_r
	last_hit_seq = keep_seq
	stun_rolls = keep_rolls


## Guard weight 0..1.
func block_weight() -> float:
	return guard


## Performing a strike, in hit/blockstun, hurt or on the ground.
func busy() -> bool:
	return strike != &"" or hitstun > 0.0 or blockstun > 0.0 or body_hurt > 0.0 or stun > 0.0 \
			or down_state != &""


## Zone of the hit that put him down.
func down_zone() -> StringName:
	return last_down_zone if last_down_zone != &"" else last_hit_zone


## Detail of the hit just recorded in last_hit_* (CombatSystem; standing strikes only).
func set_hit_detail(strike_id: StringName, counter: bool, leg: int) -> void:
	last_hit_strike = strike_id
	last_hit_counter = counter
	last_hit_leg = leg
	last_hit_liver = false


func in_hitstun() -> bool:
	return hitstun > 0.0


## Fill the animation view, interpolating between the last two steps with `alpha`.
## No allocation.
func get_anim_state(out: CombatAnimState, alpha: float) -> void:
	out.strike = strike
	out.level = level
	out.strike_time = prev_elapsed + (elapsed - prev_elapsed) * alpha if strike != &"" else 0.0
	out.strike_time_scale = time_scale
	out.strike_landed = (2 if hit_guard else 1) if has_hit else 0
	out.strike_share = contact_share
	out.block = prev_guard + (guard - prev_guard) * alpha
	out.evade = evade
	out.evade_time = prev_evade_time + (evade_time - prev_evade_time) * alpha if evade != &"" else 0.0
	out.momentum = momentum if strike != &"" else 0.0
	var age := prev_last_hit_age + (last_hit_age - prev_last_hit_age) * alpha
	out.hit_age = age
	if last_hit_zone != &"" and age < HIT_MEMORY:
		out.hit_zone = last_hit_zone
		out.hit_strength = last_hit_strength
		out.hit_side = last_hit_side
		out.hit_blocked = last_hit_blocked
		out.hit_strike = last_hit_strike
		out.hit_counter = last_hit_counter
		out.hit_seq = last_hit_seq
		out.hit_leg = last_hit_leg
		out.hit_liver = last_hit_liver
	else:
		out.hit_zone = &""
		out.hit_strength = 0.0
		out.hit_side = 0.0
		out.hit_blocked = false
		out.hit_strike = &""
		out.hit_counter = false
		out.hit_seq = last_hit_seq
		out.hit_leg = -1
		out.hit_liver = false
	out.hitstun = hitstun
	out.stun = clampf(stun / 0.12, 0.0, 1.0)
	out.stun_time = stun_len - stun if stun > 0.0 else 0.0
	out.rocked = rocked_anim
	out.rocked_time = rocked_from + lerpf(prev_rocked_time, rocked_time, alpha) if rocked_anim > 0.0 else -1.0
	out.body_hurt = clampf(body_hurt / 0.3, 0.0, 1.0)
	out.limp = limp_anim
	out.limp_leg = limp_leg
	out.down_state = down_state
	out.down_time = prev_down_timer + (down_timer - prev_down_timer) * alpha if down_state != &"" else 0.0
	out.ko = ko
	out.down_zone = down_zone()
	out.fu_stance = fu_stance
	out.fu_strike = fu_strike
	out.fu_time = prev_fu_time + (fu_time - prev_fu_time) * alpha
	out.fu_windup = fu_windup
	out.fu_len = fu_len
	out.fu_side = fu_side
	out.fu_zone = fu_zone
	out.fu_seq = fu_seq
	out.fu_spot = fu_spot
	out.fall_kind = fall_kind
	out.fall_side = fall_side
	out.grapple = g_state
	out.grapple_role = g_role
	out.grapple_time = prev_g_time + (g_time - prev_g_time) * alpha if g_state != &"" else 0.0
	out.grapple_prev = g_prev_state
	out.grapple_prev_role = g_prev_role
	out.grapple_action = g_action
	out.grapple_action_time = prev_g_action_time + (g_action_time - prev_g_action_time) * alpha \
			if g_action != &"" else 0.0
	out.grapple_action_len = g_action_len
	out.grapple_action_ok = g_action_ok
	out.grapple_dir = g_dir
	out.grapple_deny = g_deny
	out.clinch_cage = g_cage
	out.clinch_swing = prev_g_swing + (g_swing - prev_g_swing) * alpha if prev_g_swing != 0.0 else g_swing
	out.clinch_push = g_push
	out.grapple_landing = g_landing
	out.grapple_punch = g_punch
	out.grapple_legs = g_legs
	out.standup_len = GrappleData.POST_FIGHT_STANDUP_TIME if won else GrappleData.STANDUP_TIME
	out.choke = prev_g_choke + (g_choke - prev_g_choke) * alpha
	out.tapped = g_tapped
	out.sub = g_sub
	out.sub_mine = g_sub_mine
	if g_role == &"bottom" and GrappleData.is_ground_state(g_state):
		out.ground_hurt = 1.0 if ko else maxf(clampf(rocked_anim, 0.0, 1.0),
				clampf(float(ground_hurt) / float(DamageSystem.GROUND_TKO_HITS - 1), 0.0, 1.0))
	else:
		out.ground_hurt = 0.0
	out.celebrate = clampf((celebrate_timer - DamageSystem.CELEBRATE_DELAY) / DamageSystem.CELEBRATE_RAMP, 0.0, 1.0) if won else 0.0
	out.lost = 1.0 if lost else 0.0
	out.at_ease = 1.0 if lost or resting else 0.0
