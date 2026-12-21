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


## Guard weight 0..1.
func block_weight() -> float:
	return guard


## Performing a strike or in hit/blockstun.
func busy() -> bool:
	return strike != &"" or hitstun > 0.0 or blockstun > 0.0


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
