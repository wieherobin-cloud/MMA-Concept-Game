class_name CombatEvent
extends RefCounted
## Combat event emitted by CombatSystem in the step it happened. Instances are pooled
## by the CombatSystem and are only valid until the next pre_step(); copy what you keep.

## &"hit", &"blocked", or a Phase 3 state change of the defender (the fighter that was
## not `attacker`): &"rocked", &"body_hurt", &"knockdown", &"ko", &"tko". State-change events
## follow the hit that caused them in the same step and copy its fields.
## &"evaded" (EvadeSystem): `attacker` = the fighter whose head movement made `strike` miss.
## Phase 5 (GrappleSystem, docs/phase5_grappling.md section 6), `strike` in brackets:
## &"clinch" (&""), &"clinch_break" (&""; referee: attacker -1), &"takedown" (landing state; `on_downed`),
## &"cage" (&""; attacker = the one who pressed the other against the fence), &"turn" (&"cage":
## turned off the fence and pressed the other one there, &"clinch": took over the better grip),
## &"sprawl" (&""; attacker = the shooter), &"stuffed" (&""), &"position" (new state, after an
## advance or escape), &"sweep" (new state), &"standup" (&""; referee: attacker -1),
## &"denied" (the blocked transition; attacker = the blocker, `counter` = timed: his counter
## window opens), &"held" (the transition that failed; attacker = the opponent who held it),
## &"choke" (id of the submission in GrappleData.SUBS, locked), &"choke_escape" (id; attacker = the
## defender who escaped),
## &"neck" (&"guillotine": caught the shooter's neck on his feet and pulls him into the guard),
## &"submission" (id, fight over). Grapple strikes give &"hit" / &"blocked" with
## `strike` = the grapple strike id (&"g_punch", &"g_elbow", &"g_body", &"g_up_punch", &"knee",
## &"short_punch", &"c_elbow"), followed by &"rocked", &"body_hurt", &"knockdown", &"ko" or &"tko".
var type: StringName = &"hit"
## Index of the fighter who acted in the pair passed to CombatSystem (0 = a, 1 = b), -1 for
## the referee.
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
## &"takedown" only: a dive on an opponent who was down already, so nobody was taken down.
var on_downed: bool = false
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
	on_downed = o.on_downed
	position = o.position
	return self
