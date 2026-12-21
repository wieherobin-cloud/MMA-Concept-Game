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
## The current strike already connected (hit or blocked); each strike hits at most once.
var has_hit: bool = false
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

# --- Last hit received (animation) --------------------------------------------
var last_hit_zone: StringName = &""
var last_hit_age: float = 0.0
var prev_last_hit_age: float = 0.0
var last_hit_strength: float = 0.0
var last_hit_side: float = 0.0
var last_hit_blocked: bool = false

# --- Phase 3 damage state (DamageSystem) ---------------------------------------
## Short-term head trauma; see DamageSystem.
var daze: float = 0.0
## Seconds until daze starts to recover.
var daze_delay: float = 0.0
## Seconds left doubled over after a hurting body shot.
var body_hurt: float = 0.0
## Seconds after a body hurt during which it cannot happen again.
var body_hurt_cooldown: float = 0.0
var knockdowns: int = 0
## &"" standing, &"falling", &"down", &"getting_up".
var down_state: StringName = &""
var down_timer: float = 0.0
var prev_down_timer: float = 0.0
## How long this knockdown keeps the fighter on the ground (s).
var down_duration: float = 0.0
var fall_kind: StringName = &"back"
var fall_side: float = 0.0
var ko: bool = false
## A leg that has already given way once.
var leg_out_l: bool = false
var leg_out_r: bool = false
## Won the fight; celebrate_timer counts from the end of the fight.
var won: bool = false
var celebrate_timer: float = 0.0
## Animation values refreshed every step by DamageSystem.step (need health).
## Rocked this step (DamageSystem.is_rocked), for code that has no health at hand.
var rocked: bool = false
var rocked_anim: float = 0.0
var limp_anim: float = 0.0
var limp_leg: int = 0


func _init(p_attributes: Dictionary) -> void:
	attributes = p_attributes


func reset() -> void:
	stamina = max_stamina
	strike = &""
	def = NO_DEF
	phase = &"startup"
	level = &"head"
	elapsed = 0.0
	prev_elapsed = 0.0
	time_scale = 1.0
	has_hit = false
	fallback_pending = false
	queued = &""
	queued_body_level = false
	queued_age = 0.0
	hitstun = 0.0
	blockstun = 0.0
	regen_delay = 0.0
	guard = 0.0
	prev_guard = 0.0
	last_hit_zone = &""
	last_hit_age = 0.0
	prev_last_hit_age = 0.0
	last_hit_strength = 0.0
	last_hit_side = 0.0
	last_hit_blocked = false
	daze = 0.0
	daze_delay = 0.0
	body_hurt = 0.0
	body_hurt_cooldown = 0.0
	knockdowns = 0
	down_state = &""
	down_timer = 0.0
	prev_down_timer = 0.0
	down_duration = 0.0
	fall_kind = &"back"
	fall_side = 0.0
	ko = false
	leg_out_l = false
	leg_out_r = false
	won = false
	celebrate_timer = 0.0
	rocked = false
	rocked_anim = 0.0
	limp_anim = 0.0
	limp_leg = 0


## Guard weight 0..1.
func block_weight() -> float:
	return guard


## Performing a strike, in hit/blockstun, hurt or on the ground.
func busy() -> bool:
	return strike != &"" or hitstun > 0.0 or blockstun > 0.0 or body_hurt > 0.0 or down_state != &""


func in_hitstun() -> bool:
	return hitstun > 0.0


## Fill the animation view, interpolating between the last two steps with `alpha`.
## No allocation.
func get_anim_state(out: CombatAnimState, alpha: float) -> void:
	out.strike = strike
	out.level = level
	out.strike_time = prev_elapsed + (elapsed - prev_elapsed) * alpha if strike != &"" else 0.0
	out.strike_time_scale = time_scale
	out.block = prev_guard + (guard - prev_guard) * alpha
	var age := prev_last_hit_age + (last_hit_age - prev_last_hit_age) * alpha
	out.hit_age = age
	if last_hit_zone != &"" and age < HIT_MEMORY:
		out.hit_zone = last_hit_zone
		out.hit_strength = last_hit_strength
		out.hit_side = last_hit_side
		out.hit_blocked = last_hit_blocked
	else:
		out.hit_zone = &""
		out.hit_strength = 0.0
		out.hit_side = 0.0
		out.hit_blocked = false
	out.rocked = rocked_anim
	out.body_hurt = clampf(body_hurt / 0.3, 0.0, 1.0)
	out.limp = limp_anim
	out.limp_leg = limp_leg
	out.down_state = down_state
	out.down_time = prev_down_timer + (down_timer - prev_down_timer) * alpha if down_state != &"" else 0.0
	out.ko = ko
	out.fall_kind = fall_kind
	out.fall_side = fall_side
	out.celebrate = clampf((celebrate_timer - DamageSystem.CELEBRATE_DELAY) / DamageSystem.CELEBRATE_RAMP, 0.0, 1.0) if won else 0.0
