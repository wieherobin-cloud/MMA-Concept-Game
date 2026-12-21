class_name CombatEvent
extends RefCounted
## Combat event emitted by CombatSystem in the step it happened. Instances are pooled
## by the CombatSystem and are only valid until the next pre_step(); copy what you keep.

## &"hit", &"blocked", or a Phase 3 state change of the defender (the fighter that was
## not `attacker`): &"rocked", &"body_hurt", &"knockdown", &"ko", &"tko". State-change events
## follow the hit that caused them in the same step and copy its fields.
var type: StringName = &"hit"
## Index of the attacker in the pair passed to CombatSystem (0 = a, 1 = b).
var attacker: int = 0
var strike: StringName = &"jab"
## &"head", &"body" or &"legs".
var zone: StringName = &"head"
## Health damage dealt (after all modifiers).
var damage: float = 0.0
## Stamina removed from the defender.
var stamina_damage: float = 0.0
## Hit the opponent while they were in a strike's startup.
var counter: bool = false
## World-space impact point.
var position: Vector3 = Vector3.ZERO


func copy_from(o: CombatEvent) -> CombatEvent:
	type = o.type
	attacker = o.attacker
	strike = o.strike
	zone = o.zone
	damage = o.damage
	stamina_damage = o.stamina_damage
	counter = o.counter
	position = o.position
	return self
