class_name AIDuel
extends RefCounted
## Headless AI-vs-AI fight with the same step order as Game._physics_process, without any
## nodes or rendering. Used by the tests and by tests/ai_league.gd for balancing.

const DT := 1.0 / 60.0
const START_SEPARATION := 3.0


## Minimal combatant (see ARCHITECTURE.md).
class Combatant:
	extends RefCounted
	var def: Dictionary
	var movement := FighterMovement.new()
	var attributes: Dictionary
	var health := HealthZones.new()
	var modifiers := MoveModifiers.new()
	var commands := CombatCommands.new()
	var intent := MoveIntent.new()
	var height_scale: float = 1.0
	var combat: FighterCombatState

	func _init(id: StringName) -> void:
		def = FighterAttributes.ARCHETYPES[id]
		attributes = def.attributes
		height_scale = float(def.appearance.height)
		movement.attribute_speed_mul = FighterAttributes.movement_speed_modifier(float(attributes.movement))
		combat = FighterCombatState.new(attributes)


var a: Combatant
var b: Combatant
var ai_a: AIController
var ai_b: AIController
var combat := CombatSystem.new()
var bounds := OctagonBounds.new(Arena.CAGE_INRADIUS)
var time := 0.0
## Counted per attacker index: clean hits, blocked strikes, strikes thrown, knockdowns scored.
var landed := PackedInt32Array([0, 0])
var blocked := PackedInt32Array([0, 0])
var thrown := PackedInt32Array([0, 0])
var knockdowns := PackedInt32Array([0, 0])


func _init(id_a: StringName, level_a: int, id_b: StringName, level_b: int, seed: int) -> void:
	a = Combatant.new(id_a)
	b = Combatant.new(id_b)
	ai_a = AIController.new(id_a, level_a, seed * 2 + 1)
	ai_b = AIController.new(id_b, level_b, seed * 2 + 2)
	a.movement.reset(-START_SEPARATION / 2.0, 0.0, PI / 2.0)
	b.movement.reset(START_SEPARATION / 2.0, 0.0, -PI / 2.0)


func step() -> void:
	time += DT
	ai_a.step(DT, a, b, bounds, a.intent, combat.fight_over)
	ai_b.step(DT, b, a, bounds, b.intent, combat.fight_over)
	combat.pre_step(DT, a, b)
	a.movement.step(DT, a.intent, b.movement.x, b.movement.z, a.modifiers)
	b.movement.step(DT, b.intent, a.movement.x, a.movement.z, b.modifiers)
	for i in 2:
		FighterMovement.separate_fighters(a.movement, b.movement)
		bounds.constrain(a.movement)
		bounds.constrain(b.movement)
	combat.post_step(DT, a, b)
	# A command that started a strike this step (elapsed == dt) counts as thrown.
	if a.combat.strike != &"" and a.combat.prev_elapsed == 0.0:
		thrown[0] += 1
	if b.combat.strike != &"" and b.combat.prev_elapsed == 0.0:
		thrown[1] += 1
	for e: CombatEvent in combat.events:
		if e.type == &"hit":
			landed[e.attacker] += 1
		elif e.type == &"blocked":
			blocked[e.attacker] += 1
		elif e.type == &"knockdown" or e.type == &"tko":
			knockdowns[e.attacker] += 1


## Run until KO/TKO or `max_seconds`. Returns the winner (0 / 1), or -1 for no finish.
func run(max_seconds: float) -> int:
	while not combat.fight_over and time < max_seconds:
		step()
	return combat.winner if combat.fight_over else -1


## Winner on points when there was no finish: more total health left (head and body count
## double). -1 on an exact draw.
func points_winner() -> int:
	var pa := _score(a.health)
	var pb := _score(b.health)
	if absf(pa - pb) < 1e-3:
		return -1
	return 0 if pa > pb else 1


static func _score(h: HealthZones) -> float:
	return 2.0 * (h.head + h.body) + h.leg_l + h.leg_r
