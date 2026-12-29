class_name HurtCloseRange
extends SceneTree
## Close-range punch table: striker attacker vs every archetype in its stance, open and
## guarding, distances 0.6..1.0 m, legacy volumes vs body volumes (same code):
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tools/hitbox/hurt_close_range.gd
## h = clean hit (head / body zone letter follows), b = blocked, - = miss.

const DT := 1.0 / 60.0
const IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const PUNCHES: Array[StringName] = [&"jab", &"cross", &"lead_hook", &"rear_hook", &"uppercut"]


static func outcome(sid: StringName, did: StringName, d: float, block: bool, body := false) -> String:
	var sys := CombatSystem.new()
	var a := TestCombatant.new(&"striker")
	var b := TestCombatant.new(did)
	b.height_scale = float(FighterAttributes.ARCHETYPES[did].appearance.height)
	a.movement.reset(-d / 2.0, 0.0, PI / 2.0)
	b.movement.reset(d / 2.0, 0.0, -PI / 2.0)
	sys.reset(a, b)
	b.commands.block = block
	for i in 15:
		sys.pre_step(DT, a, b)
		sys.post_step(DT, a, b)
	a.commands.strike = sid
	a.commands.body_level = body
	for i in 45:
		sys.pre_step(DT, a, b)
		sys.post_step(DT, a, b)
		for e in sys.events:
			if e.attacker == 0 and (e.type == &"hit" or e.type == &"blocked"):
				return String(e.type).left(1) + String(e.zone).left(1)
	return "-"


func _init() -> void:
	for leg: bool in [true, false]:
		HurtVolumes.legacy = leg
		print("== %s volumes (rows: punch; columns: d = 0.6 0.7 0.8 0.9 1.0, open | guard)" % ("LEGACY" if leg else "BODY"))
		for did in IDS:
			print("  vs %s" % did)
			for sid in PUNCHES:
				var line := "    %-10s" % sid
				for blk: bool in [false, true]:
					for di in range(6, 11):
						line += " %-2s" % outcome(sid, did, di * 0.1, blk)
					line += "  |"
				print(line)
	HurtVolumes.legacy = false
	quit()
