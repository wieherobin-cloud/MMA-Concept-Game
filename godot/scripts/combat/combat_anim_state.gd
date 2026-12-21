class_name CombatAnimState
extends RefCounted
## What the animation layer needs each RENDER frame. Filled by
## FighterCombatState.get_anim_state(out, alpha) without allocation; values are
## interpolated between the last two simulation steps with `alpha`.

## Strike being performed, or &"" for none.
var strike: StringName = &""
## &"head" or &"body".
var level: StringName = &"head"
## Seconds since the strike started (interpolated). Phase boundaries come from
## StrikeData.STRIKES[strike] x strike_time_scale.
var strike_time: float = 0.0
## Effective duration multiplier applied to the strike's timings (fatigue makes strikes slower, > 1).
var strike_time_scale: float = 1.0
## Guard weight 0..1 (ramps up/down in the simulation).
var block: float = 0.0
## Last hit received: zone (&"head"/&"body"/&"legs") or &"" if none recent.
var hit_zone: StringName = &""
## Seconds since that hit (interpolated).
var hit_age: float = 0.0
## 0..1 strength of that hit (damage relative to a heavy strike).
var hit_strength: float = 0.0
## Which side the hit came from in the DEFENDER's local frame: +1 from their left,
## -1 from their right, 0 straight.
var hit_side: float = 0.0
## True if that hit was blocked.
var hit_blocked: bool = false

# --- Phase 3: damage states (see DamageSystem) ---------------------------------
## 0..1 wobble intensity while rocked (heavy short-term head trauma). Fades out as the
## fighter recovers.
var rocked: float = 0.0
## 0..1 doubled over after a hurting body shot.
var body_hurt: float = 0.0
## 0..1 limp from leg damage; `limp_leg` is the worse leg (0 = left/lead, 1 = right/rear).
var limp: float = 0.0
var limp_leg: int = 0
## &"" standing, &"falling" (DamageSystem.FALL_TIME s), &"down" (lying, open-ended),
## &"getting_up" (DamageSystem.GETUP_TIME s). After a KO the fighter stays &"down".
var down_state: StringName = &""
## Seconds since the current down_state started (interpolated).
var down_time: float = 0.0
## Knocked out: limp on the ground, never gets up.
var ko: bool = false
## &"back" (head knockdown / KO: falls backwards) or &"front" (body or leg knockdown:
## collapses forwards onto knees and hands, then to the side).
var fall_kind: StringName = &"back"
## -1..1 lateral component of the fall in the fighter's local frame (+ = fighter's left).
var fall_side: float = 0.0
## 0..1 winner's celebration after the fight ended (arms up).
var celebrate: float = 0.0
