class_name Fighter
extends Node3D
## A fighter: pure simulation state (fixed 60 Hz step) plus its visual (render frame).
## Implements the "combatant" shape the CombatSystem expects (see ARCHITECTURE.md).

var def: Dictionary
var corner: StringName  # &"red" / &"blue"

var movement := FighterMovement.new()
var health := HealthZones.new()
var modifiers := MoveModifiers.new()
var commands := CombatCommands.new()
var intent := MoveIntent.new()
var combat: FighterCombatState
var attributes: Dictionary
var height_scale: float = 1.0

var visual: FighterVisual
var _anim_state := CombatAnimState.new()


func setup(definition: Dictionary, fighter_corner: StringName) -> void:
	def = definition
	corner = fighter_corner
	attributes = def.attributes
	height_scale = float(def.appearance.height)
	movement.attribute_speed_mul = FighterAttributes.movement_speed_modifier(float(attributes.movement))
	combat = FighterCombatState.new(attributes)
	name = "Fighter_%s" % String(corner)
	visual = FighterVisual.new()
	add_child(visual)
	visual.setup(def)


## Full health and stamina, no strike in progress.
func reset_combat() -> void:
	health.reset()
	commands.strike = &""
	combat.reset()
	modifiers.reset()


func fixed_update(dt: float, opponent: Fighter) -> void:
	movement.step(dt, intent, opponent.movement.x, opponent.movement.z, modifiers)


## Interpolate between the last two simulation states and advance the visual.
func render_update(alpha: float, delta: float) -> void:
	var m := movement
	var x := m.prev_x + (m.x - m.prev_x) * alpha
	var z := m.prev_z + (m.z - m.prev_z) * alpha
	var yaw := m.prev_yaw + wrapf(m.yaw - m.prev_yaw, -PI, PI) * alpha
	position = Vector3(x, 0.0, z)
	rotation = Vector3(0.0, yaw, 0.0)
	combat.get_anim_state(_anim_state, alpha)
	visual.update_visual(delta, m.local_forward_speed(), m.local_right_speed(), _anim_state)


# --- HUD view (duck-typed by Hud.update_combat) -------------------------------
var stamina: float:
	get:
		return combat.stamina

var max_stamina: float:
	get:
		return combat.max_stamina


func block_weight() -> float:
	return combat.block_weight()
