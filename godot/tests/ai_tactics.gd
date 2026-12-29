extends SceneTree
## Player tactics against the AI (same archetype on both sides), headless: no single button may
## beat the AI, and varied, reactive play ("smart") must do better than mashing.
##   Godot --headless --path . --script res://tests/ai_tactics.gd -- striker 1 jab,hook,mash,smart
##   (archetype, level 0..2, tactics; run several at once for more)
const DT := 1.0/60.0
const N := 24
class Bot:
	extends RefCounted
	var kind: StringName
	var t := 0.0
	var next := 0.0
	var combo_i := 0
	var seen: StringName = &""
	var seen_t := 0.0
	var rng := RandomNumberGenerator.new()
	func _init(k: StringName, s: int) -> void:
		kind = k; rng.seed = s
	func step(me: Variant, op: Variant, d: float, g: Variant) -> void:
		t += DT
		var c: CombatCommands = me.commands
		c.strike = &""; c.grapple = &""; c.evade = &""; c.evade_grapple = &""; c.block = false; c.body_level = false
		me.intent.x = 0.0; me.intent.z = 0.0
		var dx: float = op.movement.x - me.movement.x
		var dz: float = op.movement.z - me.movement.z
		var l := maxf(sqrt(dx*dx+dz*dz), 0.01)
		var want := 1.05
		if kind == &"kick" or kind == &"legkick": want = 1.25
		var sgn := 1.0 if d > want else 0.0
		if kind == &"idle" or kind == &"block": sgn = 0.0
		me.intent.x = dx / l * sgn; me.intent.z = dz / l * sgn
		var hold := false
		if g.active() or g.is_shooting(1):
			# Everyone presses the same sensible button now and then.
			if t >= next and kind != &"idle":
				next = t + rng.randf_range(0.35, 0.7)
				c.grapple = &"takedown" if g.is_shooting(1) else &"advance"
				if kind == &"mash": c.grapple = &""; c.strike = &"jab"
			return
		match kind:
			&"block": c.block = true
			&"jab": if d < 1.35: c.strike = &"jab"
			&"mash": if d < 1.35 and t >= next: next = t + 0.12; c.strike = [&"jab",&"cross",&"lead_hook",&"rear_hook",&"uppercut",&"head_kick",&"body_kick",&"leg_kick",&"superman",&"elbow",&"front_kick",&"spin_kick"][rng.randi()%12]
			&"onetwo":
				if d < 1.25 and me.combat.stamina > 25 and me.combat.queued == &"" and (me.combat.strike == &"" or StrikeSystem.can_start_queued(me.combat)):
					c.strike = &"jab" if combo_i % 2 == 0 else &"cross"; combo_i += 1
			&"hook": if d < 1.15: c.strike = &"rear_hook"
			&"superman", &"elbow", &"front_kick", &"spin_kick": if d < AIStyles.reach(kind, false): c.strike = kind
			&"kick": if d < 1.4 and me.combat.stamina > 30: c.strike = &"head_kick"
			&"legkick": if d < 1.4 and me.combat.stamina > 25: c.strike = &"leg_kick"
			&"combo": if d < 1.2 and t >= next and me.combat.stamina > 30: next = t + 0.25; c.strike = [&"jab",&"cross",&"lead_hook"][int(t*4)%3]
			&"takedown": if d < 1.4 and t >= next: next = t + 0.9; c.grapple = &"takedown"
			&"slipall":
				if t >= next: next = t + 0.6; c.evade = &"duck" if rng.randf() < 0.5 else &"slip_l"
				if me.combat.counter_window > 0.0: c.strike = &"cross"
			&"smart":
				# Blocks what it sees, ducks kicks, attacks with varied combinations.
				var o: FighterCombatState = op.combat
				if o.strike != &"" and o.prev_elapsed == 0.0: seen = o.strike; seen_t = t
				if seen != &"" and t - seen_t >= 0.22:
					if o.repeat_count >= 2 or seen == &"head_kick": c.evade = &"duck" if seen != &"jab" and seen != &"cross" else &"slip_l"
					else: next = t + 0.4
					seen = &""
				c.block = t < next
				if me.combat.counter_window > 0.0: c.strike = &"cross"; c.block = false
				elif d < 1.2 and me.combat.stamina > 35 and not c.block and (combo_i % 3 != 0 or rng.randf() < 0.05):
					if me.combat.strike == &"" or StrikeSystem.can_start_queued(me.combat):
						c.strike = [&"jab", &"cross", &"lead_hook"][combo_i % 3]; combo_i += 1
			&"react", &"reactblock":
				var os: FighterCombatState = op.combat
				if os.strike != &"" and os.prev_elapsed == 0.0: seen = os.strike; seen_t = t
				if seen != &"" and t - seen_t >= 0.22:
					if kind == &"react": c.evade = &"duck"
					else: next = t + 0.5
					seen = &""
				if kind == &"reactblock": c.block = t < next
				if me.combat.counter_window > 0.0: c.strike = &"rear_hook"
				elif d < 1.2 and not c.block and rng.randf() < 0.03 and me.combat.stamina > 35: c.strike = &"cross"
func _init() -> void:
	var want := OS.get_cmdline_user_args()
	var arch := StringName(want[0])
	for lv in [int(want[1])]:
		for k in Array(want[2].split(",")).map(func(z: String) -> StringName: return StringName(z)):
			var w := 0; var ko := 0; var tt := 0.0; var land := 0; var opl := 0; var ev := 0; var thr := 0
			for s in N:
				var D := AIDuel.new(arch, lv, arch, lv, 100 + s)
				var bot := Bot.new(k, s)
				while not D.combat.fight_over and D.time < 180.0:
					D.time += DT
					var a := D.a; var b := D.b
					var d := Vector2(a.movement.x-b.movement.x, a.movement.z-b.movement.z).length()
					bot.step(a, b, d, D.combat.grapple)
					D.ai_b.step(DT, b, a, D.bounds, b.intent, D.combat.fight_over)
					D.combat.pre_step(DT, a, b)
					a.movement.step(DT, a.intent, b.movement.x, b.movement.z, a.modifiers)
					b.movement.step(DT, b.intent, a.movement.x, a.movement.z, b.modifiers)
					for i in 2:
						FighterMovement.separate_fighters(a.movement, b.movement); D.bounds.constrain(a.movement); D.bounds.constrain(b.movement)
					D.combat.post_step(DT, a, b)
					if a.combat.strike != &"" and a.combat.prev_elapsed == 0.0: thr += 1
					for e: CombatEvent in D.combat.events:
						if e.type == &"hit": if e.attacker == 0: land += 1 
						else: opl += 1
						elif e.type == &"evaded" and e.attacker == 0: ev += 1
				tt += D.time
				if D.combat.fight_over:
					ko += 1
					if D.combat.winner == 0: w += 1
			print("%-8s L%d %-10s win %3d%% finish %3d%% t %5.0f | per fight thrown %4.0f landed %4.0f taken %4.0f evaded %.1f" % [arch, lv, k, 100*w/N, 100*ko/N, tt/N, float(thr)/N, float(land)/N, float(opl)/N, float(ev)/N])
	quit()
