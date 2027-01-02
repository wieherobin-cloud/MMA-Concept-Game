extends TestCase
## Phase 5 HUD / input: grapple key bindings, position label, choke meter, grapple event feed
## and the submission result banner.


class Ev extends RefCounted:
	var type: StringName = &"hit"
	var attacker := 0
	var strike: StringName = &""
	var damage := 0.0
	var counter := false


func _key(k: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.pressed = true
	return ev


func _hud() -> Hud:
	# Built outside the tree: the runner's _initialize runs before the root is ready, so
	# _ready() is called by hand (it only builds child nodes).
	var h := Hud.new()
	h._ready()
	return h


func _visible_popups(h: Hud, plate: int) -> Array[String]:
	var out: Array[String] = []
	for p: Hud.HitPopup in (h._plates[plate] as Hud.Plate).popups:
		if p.age >= 0.0:
			out.append("%s|%s" % [p.tag.text if p.tag_panel.visible else "", p.name_label.text])
	return out


func test_grapple_bindings() -> void:
	InputSetup.register_actions()
	var cases := {
		KEY_E: &"grapple_clinch", KEY_F: &"grapple_takedown", KEY_G: &"grapple_advance",
		KEY_KP_DIVIDE: &"p2_grapple_clinch", KEY_KP_MULTIPLY: &"p2_grapple_takedown",
		KEY_KP_SUBTRACT: &"p2_grapple_advance",
	}
	for k: int in cases:
		assert_true(InputMap.event_is_action(_key(k as Key), cases[k]), "%s -> %s" % [k, cases[k]])
	# No key is bound to two actions.
	var seen := {}
	for a: StringName in InputSetup.action_names():
		for ev: InputEvent in InputMap.action_get_events(a):
			if ev is InputEventKey:
				var ke := ev as InputEventKey
				var id := "%d/%d" % [ke.physical_keycode, ke.location]
				assert_false(seen.has(id), "%s bound to %s and %s" % [id, seen.get(id), a])
				seen[id] = a


func test_grapple_label_text() -> void:
	assert_eq(Hud.grapple_label(&"clinch", &"red"), "CLINCH")
	assert_eq(Hud.grapple_label(&"cage", &"red"), "CAGE  ·  RED")
	assert_eq(Hud.grapple_label(&"takedown", &"blue"), "TAKEDOWN")
	assert_eq(Hud.grapple_label(&"guard", &"red"), "GUARD  ·  RED TOP")
	assert_eq(Hud.grapple_label(&"mount", &"blue"), "MOUNT  ·  BLUE TOP")
	assert_eq(Hud.grapple_label(&"back", &"red"), "BACK CONTROL  ·  RED")
	assert_eq(Hud.grapple_label(&"half_guard", &""), "HALF GUARD")


func test_update_grapple_label_and_choke() -> void:
	var h := _hud()
	h.update_grapple(&"", &"", 0.0)
	assert_false(h._pos_panel.visible, "hidden when free")
	assert_false(h._choke_panel.visible, "no choke meter")
	h.update_grapple(&"mount", &"blue", 0.0)
	assert_true(h._pos_panel.visible)
	assert_eq(h._pos_label.text, "MOUNT  ·  BLUE TOP")
	# Unchanged values: the label text object is not rebuilt.
	h._pos_label.text = "sentinel"
	h.update_grapple(&"mount", &"blue", 0.0)
	assert_eq(h._pos_label.text, "sentinel", "cached, no update without change")
	h.update_grapple(&"back", &"red", 0.4)
	assert_eq(h._pos_label.text, "BACK CONTROL  ·  RED")
	assert_true(h._choke_panel.visible, "choke meter while choke > 0")
	assert_eq(h._choke_bar._fill_pm, 400)
	h.update_grapple(&"back", &"red", 0.9)
	assert_eq(h._choke_bar._fill_pm, 900)
	assert_true(h._g_tap_hot, "TAP highlighted near the tap")
	h.update_grapple(&"back", &"red", 0.0)
	assert_false(h._choke_panel.visible, "meter hidden once the choke is broken")
	h.update_grapple(&"", &"", 0.0)
	assert_false(h._pos_panel.visible)
	h.free()


func test_ground_strike_names_and_grapple_feed() -> void:
	var h := _hud()
	var e := Ev.new()
	for id: StringName in [&"g_punch", &"g_elbow", &"g_body", &"g_up_punch", &"knee", &"short_punch", &"c_elbow"]:
		assert_true(Hud.STRIKE_NAMES.has(id), String(id))
	e.strike = &"g_punch"
	e.damage = 5.5
	h.show_combat_event(e, &"red")
	assert_eq(_visible_popups(h, 1), ["|G&P"] as Array[String], "hit shows under the defender")

	var h2 := _hud()
	e.type = &"takedown"
	e.strike = &"guard"
	h2.show_combat_event(e, &"red")
	assert_eq(_visible_popups(h2, 1), ["RED|TAKEDOWN"] as Array[String])
	assert_eq(_visible_popups(h2, 0), [] as Array[String])
	# Sprawl: attacker = shooter (red), credit goes to blue, line under red.
	e.type = &"sprawl"
	e.strike = &""
	h2.show_combat_event(e, &"red")
	assert_eq(_visible_popups(h2, 0), ["BLUE|SPRAWL"] as Array[String])
	# Position event shows the new state.
	e.type = &"position"
	e.strike = &"mount"
	e.attacker = 1
	h2.show_combat_event(e, &"blue")
	assert_true(_visible_popups(h2, 0).has("BLUE|MOUNT"))
	# Referee stand-up goes to both feeds; submission / rocked are ignored.
	var h3 := _hud()
	e.type = &"standup"
	e.attacker = -1
	h3.show_combat_event(e, &"blue")
	assert_eq(_visible_popups(h3, 0), ["REF|STAND-UP"] as Array[String])
	assert_eq(_visible_popups(h3, 1), ["REF|STAND-UP"] as Array[String])
	e.attacker = 0
	for t: StringName in [&"submission", &"rocked", &"ko"]:
		e.type = t
		h3.show_combat_event(e, &"red")
	assert_eq(_visible_popups(h3, 0).size() + _visible_popups(h3, 1).size(), 2, "ignored types")
	for n: Node in [h, h2, h3]:
		n.free()


func test_submission_banner() -> void:
	assert_eq(FightBanner.method_title(&"submission"), "SUBMISSION")
	assert_eq(FightBanner.method_title(&"ko"), "KO")
	assert_eq(FightBanner.method_title(&"tko"), "TKO")
	var b := FightBanner.new()
	b._ready()
	b.show_result(&"submission", "Octopus Lima", FightBanner.BLUE, "Rear-naked choke", 192.0)
	assert_eq(b._result_method.text, "SUBMISSION")
	assert_eq(b._result_detail.text, "Submission  ·  Rear-naked choke  ·  3:12")
	assert_true(b.is_result_visible())
	b.free()


## Every hint the rules can give has a text for keyboard and pad; one line shows at a time.
func test_grapple_hints() -> void:
	var h := _hud()
	var attrs: Dictionary = FighterAttributes.ARCHETYPES[&"striker"].attributes
	var me := FighterCombatState.new(attrs)
	var op := FighterCombatState.new(attrs)
	assert_eq(GrappleHints.hint(me, op, false), &"", "nothing while just standing")
	assert_eq(GrappleHints.hint(me, op, true), &"sprawl", "announced shoot")
	op.g_action = &"shoot"
	assert_eq(GrappleHints.hint(me, op, false), &"sprawl")
	op.g_action = &""
	me.g_role = &"bottom"
	for st: Array in [[&"guard", &"guard"], [&"half_guard", &"half_guard"], [&"mount", &"escape"], [&"back", &"escape"]]:
		me.g_state = st[0]
		assert_eq(GrappleHints.hint(me, op, false), st[1])
	me.g_choke = 0.3
	assert_eq(GrappleHints.hint(me, op, false), &"choke")
	me.g_choke = 0.0
	_check_duel_hints(me, op)
	for id: StringName in Hud.HINTS:
		for pad: bool in [false, true]:
			h.set_hint(id, pad)
			assert_true(h._hint_panel.visible)
			var n := 0
			for c: Control in h._hint_panel.get_children():
				n += 1 if c.visible else 0
			assert_eq(n, 1, "one line for %s" % id)
	h.set_hint(&"", false)
	assert_false(h._hint_panel.visible)
	h.free()


## The position duel: hold the direction he moves in, while it can still be blocked and the own
## hands are free; then the counter window.
func _check_duel_hints(me: FighterCombatState, op: FighterCombatState) -> void:
	me.g_state = &"guard"
	op.g_state = &"guard"
	op.g_role = &"top"
	for d: StringName in [&"left", &"right", &"up", &"down"]:
		op.g_dir = d
		op.g_open = true
		assert_eq(GrappleHints.hint(me, op, false), StringName("block_" + d))
	op.g_open = false
	assert_eq(GrappleHints.hint(me, op, false), &"guard", "gone through: nothing left to block")
	op.g_open = true
	me.g_dir = &"up"
	assert_eq(GrappleHints.hint(me, op, false), &"guard", "both move: no hands free to block")
	me.g_dir = &""
	me.g_recover = 0.3
	assert_eq(GrappleHints.hint(me, op, false), &"guard", "off balance")
	me.g_recover = 0.0
	op.g_dir = &""
	op.g_open = false
	me.g_counter = 0.5
	assert_eq(GrappleHints.hint(me, op, false), &"counter_guard")
	me.g_state = &"mount"
	assert_eq(GrappleHints.hint(me, op, false), &"counter")
	me.g_role = &"top"
	assert_eq(GrappleHints.hint(me, op, false), &"counter")
	me.g_state = &"back"
	assert_eq(GrappleHints.hint(me, op, false), &"top_choke", "from the back the next step is the choke")


## Stopped transitions in the feed: the corner that stopped it, under the plate of the other.
func test_denied_and_held_in_the_feed() -> void:
	var h := _hud()
	var e := Ev.new()
	e.type = &"denied"
	e.attacker = 1
	e.strike = &"advance"
	h.show_combat_event(e, &"blue")
	e.counter = true
	e.strike = &"sweep"
	h.show_combat_event(e, &"blue")
	e.type = &"held"
	e.counter = false
	e.strike = &"getup"
	h.show_combat_event(e, &"blue")
	assert_eq(_visible_popups(h, 0), ["BLUE|PASS BLOCKED", "BLUE|SWEEP COUNTERED", "BLUE|GET-UP HELD"] as Array[String])
	assert_eq(_visible_popups(h, 1), [] as Array[String])
	h.free()


## Arrows, shields and the counter ring show only while there is something to show, and stay
## inside the screen wherever the fighters are.
func test_ground_duel_view() -> void:
	var h := _hud()
	var v := h._duel
	v.size = Vector2(1920, 1080)
	var attrs: Dictionary = FighterAttributes.ARCHETYPES[&"striker"].attributes
	var r := FighterCombatState.new(attrs)
	var b := FighterCombatState.new(attrs)
	var mid := Vector2(960, 560)
	h.update_ground_duel(true, mid, r, b, 1, 0.016)
	assert_false(v.is_showing(), "nobody moves")
	r.g_dir = &"left"
	r.g_open = true
	r.g_action = &"advance"
	r.g_action_len = 1.0
	r.g_action_time = 0.5 * GrappleData.DENY_UNTIL
	h.update_ground_duel(true, mid, r, b, 1, 0.016)
	assert_true(v.is_showing(), "arrow")
	assert_near(v._fill[0], 0.5, 0.001, "half of the time to block is over")
	assert_true(v.spot(&"left").x < mid.x and v.spot(&"right").x > mid.x)
	assert_true(v.spot(&"up").y < mid.y and v.spot(&"down").y > mid.y)
	# Both to the same side: the second arrow (with its name) gets a place of its own.
	b.g_dir = &"left"
	b.g_open = true
	b.g_action = &"escape"
	b.g_action_len = 1.0
	h.update_ground_duel(true, mid, r, b, 1, 0.016)
	assert_eq([v._lane[0], v._lane[1]], [0, 1])
	assert_gt(v.spot(&"left", 1).y - v.spot(&"left", 0).y, 2.0 * GroundDuelView.ARROW + 30.0)
	b.g_dir = &""
	b.g_open = false
	b.g_action = &""
	# The transition is over: its arrow lingers for a moment, then everything is gone.
	r.g_dir = &""
	v.ended(0, GroundDuelView.BLOCKED)
	h.update_ground_duel(true, mid, r, b, 1, 0.016)
	assert_true(v.is_showing(), "ghost")
	h.update_ground_duel(true, mid, r, b, 1, GroundDuelView.GHOST_TIME)
	assert_false(v.is_showing())
	# The counter ring is for people only.
	b.g_counter = 0.5
	h.update_ground_duel(true, mid, r, b, 1, 0.016)
	assert_false(v.is_showing(), "blue is the AI")
	h.update_ground_duel(true, mid, r, b, 3, 0.016)
	assert_true(v.is_showing())
	h.update_ground_duel(false, mid, r, b, 3, 0.016)
	assert_false(v.is_showing(), "not on the ground")
	# Fighters at the edge of the picture.
	for c: Vector2 in [Vector2(-300, -100), Vector2(2300, 1500)]:
		h.update_ground_duel(true, c, r, b, 1, 0.016)
		for d: StringName in [&"left", &"right", &"up", &"down"]:
			assert_true(Rect2(0, 0, 1920, 1080).grow(-GroundDuelView.ARROW).has_point(v.spot(d)), "%s at %s" % [d, c])
	h.free()


func test_clinch_hints_follow_the_fence_and_the_turn() -> void:
	var me := FighterCombatState.new(FighterAttributes.ARCHETYPES[&"striker"].attributes)
	var op := FighterCombatState.new(FighterAttributes.ARCHETYPES[&"striker"].attributes)
	for s: FighterCombatState in [me, op]:
		s.g_state = &"clinch"
	me.g_role = &"control"
	op.g_role = &"held"
	assert_eq(GrappleHints.hint(me, op, false), &"clinch")
	assert_eq(GrappleHints.hint(op, me, false), &"clinch_held")
	me.g_cage = &"pressing"
	op.g_cage = &"pinned"
	assert_eq(GrappleHints.hint(me, op, false), &"cage_press")
	assert_eq(GrappleHints.hint(op, me, false), &"cage_pinned")
	op.g_action = &"turn"
	op.g_dir = &"left"
	op.g_open = true
	assert_eq(GrappleHints.hint(me, op, false), &"block_left")
	op.g_action = &""
	op.g_dir = &""
	op.g_open = false
	# The leg attack: he can block it, later there is nothing left to press for either.
	me.g_action = &"legs"
	me.g_dir = &"right"
	me.g_open = true
	assert_eq(GrappleHints.hint(op, me, false), &"block_right")
	assert_eq(GrappleHints.hint(me, op, false), &"")
	me.g_open = false
	assert_eq(GrappleHints.hint(op, me, false), &"")
	assert_true(Hud.GRAPPLE_MOVE_NAMES.has(&"legs") and GroundDuelView.MOVE_NAMES.has(&"legs"))
	for id: StringName in [&"clinch", &"clinch_held", &"cage_press", &"cage_pinned"]:
		assert_true(Hud.HINTS.has(id), id)
