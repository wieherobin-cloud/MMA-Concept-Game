class_name AIDuel
extends RefCounted
## Headless AI-vs-AI fight with the same step order as Game._physics_process, without any
## nodes or rendering. Used by the tests and by tests/ai_league.gd for balancing. By default one
## endless round; with `rounds` set (run_rounds) the whole fight up to the judges' decision.

const DT := 1.0 / 60.0
const START_SEPARATION := FightManager.START_SEPARATION
## Points decisions: each second on top in a ground position is worth this many score points
## (score = 2 x (head + body) + legs), weighted by CONTROL_WEIGHT of the position.
const CONTROL_POINTS := 0.5
const CONTROL_WEIGHT := {
	&"guard": 0.5, &"half_guard": 0.75, &"side_control": 1.0, &"mount": 1.0, &"back": 1.0,
}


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
## Rounds, clock and judges, or null for one endless round.
var rounds: FightManager = null
var bounds := OctagonBounds.new(Arena.CAGE_INRADIUS)
var time := 0.0
var _seed := 0
## Counted per attacker index: clean hits, blocked strikes, strikes thrown, knockdowns scored.
var landed := PackedInt32Array([0, 0])
var blocked := PackedInt32Array([0, 0])
var thrown := PackedInt32Array([0, 0])
var knockdowns := PackedInt32Array([0, 0])
## Phase 5, per attacker index: takedowns landed (shoot, trip or dive), clinches entered,
## sprawls, sweeps, chokes locked, submissions won.
var takedowns := PackedInt32Array([0, 0])
var clinches := PackedInt32Array([0, 0])
var sprawls := PackedInt32Array([0, 0])
var sweeps := PackedInt32Array([0, 0])
var chokes := PackedInt32Array([0, 0])
var submissions := PackedInt32Array([0, 0])
## The position duel, per fighter: transitions of the opponent blocked, of these timed (counter
## window), and transitions of his own that went through.
var blocks := PackedInt32Array([0, 0])
var timed_blocks := PackedInt32Array([0, 0])
var transitions := PackedInt32Array([0, 0])
## Seconds spent in any grapple state / on the ground.
var grapple_time := 0.0
var ground_time := 0.0
## Weighted seconds on top per fighter (see CONTROL_WEIGHT).
var control := PackedFloat32Array([0.0, 0.0])


func _init(id_a: StringName, level_a: int, id_b: StringName, level_b: int, seed: int) -> void:
	a = Combatant.new(id_a)
	b = Combatant.new(id_b)
	ai_a = AIController.new(id_a, level_a, seed * 2 + 1)
	ai_b = AIController.new(id_b, level_b, seed * 2 + 2)
	_seed = seed
	combat.reset(a, b, seed)
	a.movement.reset(-START_SEPARATION / 2.0, 0.0, PI / 2.0)
	b.movement.reset(START_SEPARATION / 2.0, 0.0, -PI / 2.0)


func step() -> void:
	time += DT
	var stopped := combat.fight_over or not combat.in_play
	ai_a.step(DT, a, b, bounds, a.intent, stopped)
	ai_b.step(DT, b, a, bounds, b.intent, stopped)
	if rounds:
		rounds.pre_step(a, b)
	combat.pre_step(DT, a, b)
	if rounds:
		rounds.move(DT, a, b)
	else:
		a.movement.step(DT, a.intent, b.movement.x, b.movement.z, a.modifiers)
		b.movement.step(DT, b.intent, a.movement.x, a.movement.z, b.modifiers)
	for i in 2:
		FighterMovement.separate_fighters(a.movement, b.movement)
		bounds.constrain(a.movement)
		bounds.constrain(b.movement)
	combat.post_step(DT, a, b)
	if rounds:
		rounds.step(DT, combat, a, b)
		if rounds.event == FightManager.ROUND:
			ai_a.next_round(round_seed(_seed * 2 + 1, rounds.round_no))
			ai_b.next_round(round_seed(_seed * 2 + 2, rounds.round_no))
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
		elif e.attacker < 0:
			continue
		elif e.type == &"takedown":
			takedowns[e.attacker] += 1
		elif e.type == &"clinch":
			clinches[e.attacker] += 1
		elif e.type == &"sprawl":
			sprawls[1 - e.attacker] += 1  # attacker = the shooter
		elif e.type == &"sweep":
			sweeps[e.attacker] += 1
			transitions[e.attacker] += 1
		elif e.type == &"position":
			transitions[e.attacker] += 1
		elif e.type == &"denied":
			blocks[e.attacker] += 1
			if e.counter:
				timed_blocks[e.attacker] += 1
		elif e.type == &"choke":
			chokes[e.attacker] += 1
		elif e.type == &"submission":
			submissions[e.attacker] += 1
	if combat.grapple.active():
		grapple_time += DT
		if combat.grapple.on_ground():
			ground_time += DT
			var g := combat.grapple
			if g.top >= 0:
				control[g.top] += DT * float(CONTROL_WEIGHT.get(g.state, 0.0))


## Run until KO/TKO/submission or `max_seconds`. Returns the winner (0 / 1), or -1 for no finish.
func run(max_seconds: float) -> int:
	while not combat.fight_over and time < max_seconds:
		step()
	return combat.winner if combat.fight_over else -1


## The whole fight: `p_rounds` rounds with breaks (skipped as soon as possible) and a decision
## at the end if nobody finishes it. Returns the winner, -1 for a draw.
func run_rounds(p_rounds: int = FightManager.ROUNDS, p_seconds: float = FightManager.ROUND_SECONDS) -> int:
	rounds = FightManager.new()
	rounds.rounds = p_rounds
	rounds.round_seconds = p_seconds
	while not combat.fight_over:
		step()
		rounds.skip()
	return combat.winner


## Seed of an AI in a round: another one in each, the first round keeps the seed of the fight.
static func round_seed(seed: int, round_no: int) -> int:
	return seed + (round_no - 1) * 1000003


## Winner on points when there was no finish: more total health left (head and body count
## double), plus CONTROL_POINTS per weighted second on top. -1 on an exact draw.
func points_winner() -> int:
	var pa := _score(a.health) + CONTROL_POINTS * control[0]
	var pb := _score(b.health) + CONTROL_POINTS * control[1]
	if absf(pa - pb) < 1e-3:
		return -1
	return 0 if pa > pb else 1


static func _score(h: HealthZones) -> float:
	return 2.0 * (h.head + h.body) + h.leg_l + h.leg_r
