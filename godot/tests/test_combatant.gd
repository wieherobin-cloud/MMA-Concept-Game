class_name TestCombatant
extends RefCounted
## Minimal "combatant" (see ARCHITECTURE.md) for headless combat tests.

var movement := FighterMovement.new()
var attributes: Dictionary
var health := HealthZones.new()
var modifiers := MoveModifiers.new()
var commands := CombatCommands.new()
var intent := MoveIntent.new()
var height_scale: float = 1.0
var combat: FighterCombatState


func _init(archetype: StringName = &"striker") -> void:
	attributes = FighterAttributes.ARCHETYPES[archetype].attributes
	combat = FighterCombatState.new(attributes)
