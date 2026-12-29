class_name FighterAttributes
extends RefCounted
## Fighter attribute data for the three fictional archetypes (port of
## src/fighter/FighterAttributes.ts). Values are the initial tuning values from the
## master specification. Static data only.

const MAX_HEALTH := 100.0

## Both corners picked the same fighter: the one in the blue corner is told apart by this hair
## colour, the second outfit (FighterVisual) and a "Blue" in his nickname.
const SECOND_HAIR := {
	&"striker": Color("#9c8058"), &"wrestler": Color("#120d0a"), &"bjj": Color("#7a4a20"),
}


## The definition of the fighter `id` in a corner, against `opponent_id`.
static func for_corner(id: StringName, corner: StringName, opponent_id: StringName) -> Dictionary:
	var def: Dictionary = ARCHETYPES[id]
	if corner != &"blue" or id != opponent_id:
		return def
	var out := def.duplicate(true)
	# Mateo "Viper" Reyes -> "Blue Viper" Reyes: no longer than the plates are made for.
	var full := String(def.name)
	out.name = "\"Blue " + full.substr(full.find("\"") + 1)
	out.appearance.hair = SECOND_HAIR[id]
	out.second_look = true
	return out


## Each entry: id, name, archetype, preferred_range (preferred striking/engagement
## distance in metres, spec 4.1), attributes, appearance (shoulder_width / bulk / height
## are multipliers on shoulder width, limb/torso thickness and overall height).
const ARCHETYPES := {
	&"striker": {
		id = &"striker",
		name = "Mateo \"Viper\" Reyes",
		archetype = "Striker",
		preferred_range = 1.8,
		attributes = {
			punch_power = 88.0, punch_speed = 90.0, kick_power = 80.0, kick_speed = 85.0, movement = 90.0,
			stamina = 85.0, recovery = 82.0, head_defense = 78.0, body_defense = 75.0, leg_defense = 75.0,
			wrestling = 48.0, takedown_defense = 60.0, ground_control = 40.0, submission_attack = 35.0,
			submission_defense = 48.0,
		},
		appearance = {
			skin = Color("#c68a5e"), hair = Color("#1a120c"), shorts = Color("#b3121d"),
			shorts_trim = Color("#f2f2f2"), gloves = Color("#111111"),
			shoulder_width = 1.0, bulk = 0.95, height = 1.0,
		},
	},
	&"wrestler": {
		id = &"wrestler",
		name = "Dmitri \"Anvil\" Volkov",
		archetype = "Wrestler",
		preferred_range = 1.2,
		attributes = {
			punch_power = 70.0, punch_speed = 68.0, kick_power = 62.0, kick_speed = 65.0, movement = 75.0,
			stamina = 90.0, recovery = 85.0, head_defense = 75.0, body_defense = 80.0, leg_defense = 75.0,
			wrestling = 94.0, takedown_defense = 92.0, ground_control = 95.0, submission_attack = 65.0,
			submission_defense = 85.0,
		},
		appearance = {
			skin = Color("#e8c3a0"), hair = Color("#4b3828"), shorts = Color("#1846b8"),
			shorts_trim = Color("#e0c040"), gloves = Color("#111111"),
			shoulder_width = 1.1, bulk = 1.12, height = 0.97,
		},
	},
	&"bjj": {
		id = &"bjj",
		name = "Rafael \"Octopus\" Lima",
		archetype = "BJJ Specialist",
		preferred_range = 1.5,
		attributes = {
			punch_power = 65.0, punch_speed = 70.0, kick_power = 60.0, kick_speed = 65.0, movement = 72.0,
			stamina = 85.0, recovery = 80.0, head_defense = 75.0, body_defense = 80.0, leg_defense = 75.0,
			wrestling = 70.0, takedown_defense = 72.0, ground_control = 90.0, submission_attack = 96.0,
			submission_defense = 95.0,
		},
		appearance = {
			skin = Color("#8d5a3b"), hair = Color("#0d0a08"), shorts = Color("#15803d"),
			shorts_trim = Color("#111111"), gloves = Color("#111111"),
			shoulder_width = 0.98, bulk = 1.0, height = 1.03,
		},
	},
}


## Sum of all attribute values (balance check).
static func attribute_total(attributes: Dictionary) -> float:
	var total := 0.0
	for v: float in attributes.values():
		total += v
	return total


## Generic attribute -> multiplier mapping used by combat (spec 5.3): 0.75 + attr/100 x 0.5.
static func attribute_modifier(v: float) -> float:
	return 0.75 + (v / 100.0) * 0.5


## Movement attribute -> speed multiplier. Deliberately narrow (~0.99-1.03) so the spec's
## absolute movement speeds stay the baseline while fast fighters feel lighter.
static func movement_speed_modifier(v: float) -> float:
	return 0.85 + (v / 100.0) * 0.2
