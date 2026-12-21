class_name MoveModifiers
extends RefCounted
## Per-step movement modifiers supplied by other systems (stamina, leg damage, attack
## commitment). CombatSystem.pre_step() overwrites them every step.

var speed_mul: float = 1.0
var accel_mul: float = 1.0
## False while committed to an attack: facing is frozen.
var can_rotate: bool = true


func reset() -> void:
	speed_mul = 1.0
	accel_mul = 1.0
	can_rotate = true
