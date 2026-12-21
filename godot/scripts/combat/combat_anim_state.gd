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
