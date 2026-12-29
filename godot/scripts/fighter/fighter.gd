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
## Redness, bruises and sweat (render only): Game feeds the hits, the skin shows them.
var marks := FightMarks.new()
var _anim_state := CombatAnimState.new()
var _opp: Fighter = null
## In the clinch: his body as it was drawn last (HurtProxy points), and whether the rig holds a newer pose
## that the other fighter has not seen yet.
var _drawn := PackedVector3Array()
var _posed := false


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
	visual.setup(def, corner)


## Full health and stamina, no strike in progress.
func reset_combat() -> void:
	health.reset()
	commands.strike = &""
	combat.reset()
	modifiers.reset()
	marks.reset()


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
	_fill_opponent(alpha, x, z, yaw)
	if combat.g_state == &"clinch" and visual.rig != null:
		visual.rig.body_points(_drawn)
	else:
		_drawn.clear()
	_posed = true
	_anim_state.self_pos = Vector3(x, 0.0, z)
	_anim_state.self_yaw = yaw
	_anim_state.cage_inradius = GrappleData.CAGE_INRADIUS
	visual.update_visual(delta, m.local_forward_speed(), m.local_right_speed(), _anim_state)
	marks.update(delta, combat.stamina / combat.max_stamina)
	visual.show_marks(marks)


## Opponent in this fighter's local frame (CombatAnimState.opp_*), for visual contact only.
## The opponent is the other Fighter under the same parent (found once, re-found if freed).
func _fill_opponent(alpha: float, x: float, z: float, yaw: float) -> void:
	if not is_instance_valid(_opp) or _opp.is_queued_for_deletion():
		_opp = null
		var p := get_parent()
		if p != null:
			for n in p.get_children():
				if n != self and n is Fighter and not n.is_queued_for_deletion():
					_opp = n
					break
	var a := _anim_state
	a.opp_valid = _opp != null
	if _opp == null:
		a.opp_grapple_action = &""
		return
	var om := _opp.movement
	var ox := om.prev_x + (om.x - om.prev_x) * alpha
	var oz := om.prev_z + (om.z - om.prev_z) * alpha
	var oyaw := om.prev_yaw + wrapf(om.yaw - om.prev_yaw, -PI, PI) * alpha
	var dx := ox - x
	var dz := oz - z
	var c := cos(yaw)
	var s := sin(yaw)
	a.opp_pos = Vector3(dx * c - dz * s, 0.0, dx * s + dz * c)
	a.opp_yaw = wrapf(oyaw - yaw, -PI, PI)
	a.opp_height = _opp.height_scale
	var oc := _opp.combat
	a.opp_guard = oc.prev_guard + (oc.guard - oc.prev_guard) * alpha
	a.opp_evade = EvadeSystem.weight(oc.prev_evade_time + (oc.evade_time - oc.prev_evade_time) * alpha) \
			if oc.evade != &"" else 0.0
	if oc.g_state == &"clinch" and _opp._posed and _opp._drawn.size() == HurtProxy.COUNT:
		# (He has his new pose already, but not the one the body collision leaves: the one drawn last.)
		a.opp_body = _opp._drawn.duplicate()
	elif oc.down_state == &"" and (oc.g_state == &"" or oc.g_state == &"clinch") and _opp.visual.rig != null:
		_opp.visual.rig.body_points(a.opp_body)
	_opp._posed = false
	if (oc.down_state != &"" or oc.g_state == &"takedown") and _opp.visual.rig != null:
		_opp.visual.rig.body_points(a.opp_down)
		var lying := _opp.visual.animator.root_xf
		for k in a.opp_down.size():
			a.opp_down[k] = lying * a.opp_down[k]
	elif not a.opp_down.is_empty() and oc.g_state == &"":
		a.opp_down.clear()
	a.opp_grapple_action = oc.g_action
	a.opp_grapple_action_time = oc.prev_g_action_time + (oc.g_action_time - oc.prev_g_action_time) * alpha \
			if oc.g_action != &"" else 0.0
	a.opp_grapple_action_len = oc.g_action_len
	a.opp_grapple_action_ok = oc.g_action_ok
	a.opp_grapple_dir = oc.g_dir
	a.opp_clinch_push = oc.g_push


# --- HUD view (duck-typed by Hud.update_combat) -------------------------------
var stamina: float:
	get:
		return combat.stamina

var max_stamina: float:
	get:
		return combat.max_stamina


func block_weight() -> float:
	return combat.block_weight()
