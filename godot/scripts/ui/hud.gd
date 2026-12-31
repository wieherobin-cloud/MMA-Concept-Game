class_name Hud extends CanvasLayer
## Broadcast-style fight HUD: fighter plates with per-zone health, stamina and guard, round
## and clock, the break between two rounds (RoundPanel), pooled hit popups, controls help (F1),
## settings bar and the performance overlay.
##
## Built in code so every node is created once in `_ready()`. Per frame, Controls are only
## touched when a displayed (quantised) value changed; the damage trail and the popup fade
## are driven by time, so they are frame-rate independent.

signal quality_selected(q: int)
## Emitted after the HUD toggled its own PerfOverlay (button or `toggle_perf` action).
signal perf_toggled
signal auto_block_toggled(on: bool)
signal p2_control_toggled(on: bool)
signal reset_requested
## Phase 4 fight setup: a fighter picked for a corner (&"red"/&"blue"), AI difficulty.
signal fighter_selected(corner: StringName, id: StringName)
signal ai_level_selected(level: int)

const MAX_HEALTH := 100.0
const TRAIL_HOLD_MS := 600.0
const TRAIL_TAU_MS := 90.0
const STAMINA_LOW := 25.0
const GUARD_ON := 0.5
const POPUP_LIFE_S := 0.8
const POPUPS_PER_SIDE := 4
const POPUP_ROWS := 3

const PLATE_W := 600.0
const NAME_SIZE := 38
const ARCH_SIZE := 14
## Width of a plate that is not name or archetype: the margins and the gap between the two.
const PLATE_PAD := 60.0
const MARGIN_X := 28.0
const MARGIN_Y := 22.0
const POPUP_TOP := 178.0
const POPUP_ROW_H := 46.0

const RED := Color(0.86, 0.13, 0.18)
const BLUE := Color(0.16, 0.39, 0.92)
const TEXT := Color(0.95, 0.95, 0.97)
const TEXT_DIM := Color(1, 1, 1, 0.58)
const STAMINA_COLOR := Color(0.96, 0.77, 0.22)
const STAMINA_LOW_COLOR := Color(0.75, 0.52, 0.15)

const ZONE_KEYS: Array[StringName] = [&"head", &"body", &"leg_l", &"leg_r"]
const ZONE_LABELS: Array[String] = ["HEAD", "BODY", "L LEG", "R LEG"]

const STRIKE_NAMES := {
	&"jab": "JAB", &"cross": "CROSS", &"lead_hook": "LEAD HOOK", &"rear_hook": "REAR HOOK",
	&"uppercut": "UPPERCUT", &"leg_kick": "LEG KICK", &"body_kick": "BODY KICK",
	&"head_kick": "HEAD KICK", &"superman": "SUPERMAN PUNCH", &"elbow": "ELBOW",
	&"front_kick": "FRONT KICK", &"spin_kick": "SPINNING KICK",
	# camelCase ids of the TS prototype, in case they leak through
	&"leadHook": "LEAD HOOK", &"rearHook": "REAR HOOK", &"legKick": "LEG KICK",
	&"bodyKick": "BODY KICK", &"headKick": "HEAD KICK",
	# Phase 5 ground / clinch strikes
	&"g_punch": "G&P", &"g_elbow": "ELBOW", &"g_body": "BODY", &"g_up_punch": "UP PUNCH",
	&"knee": "KNEE", &"short_punch": "SHORT", &"c_elbow": "ELBOW",
	# Striking the one who falls or lies there
	&"fu_straight": "FOLLOW-UP", &"fu_hook": "FOLLOW-UP HOOK", &"fu_upper": "FOLLOW-UP UPPERCUT",
	&"fu_hammer": "HAMMERFIST", &"fu_elbow": "DROPPING ELBOW", &"fu_kick": "KICK", &"fu_upkick": "UPKICK",
	&"fu_dive": "DIVING PUNCH",
}

## Phase 5 grapple states as shown in the position label under the clock.
const GRAPPLE_STATE_NAMES := {
	&"clinch": "CLINCH", &"takedown": "TAKEDOWN", &"guard": "GUARD", &"half_guard": "HALF GUARD",
	&"side_control": "SIDE CONTROL", &"mount": "MOUNT", &"back": "BACK CONTROL",
	&"standup": "STAND-UP", &"cage": "CAGE",
}
## States whose label names the top corner ("MOUNT · RED TOP"); `back` gets "· RED" only.
const GRAPPLE_TOP_STATES: Array[StringName] = [&"guard", &"half_guard", &"side_control", &"mount"]
## Grapple CombatEvent types shown as a line in the event feed. `position` / `sweep` show
## the new state (event `strike`) instead. `submission` is left to the FightBanner.
const GRAPPLE_EVENT_NAMES := {
	&"clinch": "CLINCH", &"clinch_break": "CLINCH BREAK", &"takedown": "TAKEDOWN",
	&"sprawl": "SPRAWL", &"neck": "GUILLOTINE", &"stuffed": "TD STUFFED", &"position": "POSITION", &"sweep": "SWEEP",
	&"standup": "STAND-UP", &"choke": "SUBMISSION LOCKED", &"choke_escape": "SUBMISSION ESCAPE",
	&"evaded": "SLIPPED", &"denied": "BLOCKED", &"held": "HELD",
	&"cage": "ON THE CAGE", &"turn": "TURNED AROUND",
}
## Position duel: name of the stopped transition (event `strike`) in front of "BLOCKED",
## "COUNTERED" (blocked in time) or "HELD".
const GRAPPLE_MOVE_NAMES := {
	&"submission": "SUBMISSION", &"advance": "PASS", &"escape": "ESCAPE", &"sweep": "SWEEP", &"getup": "GET-UP", &"turn": "TURN",
	&"legs": "LEG ATTACK",
}
## Event types whose `attacker` is the fighter that LOST the exchange (the shooter).
const GRAPPLE_EVENTS_CREDIT_OTHER: Array[StringName] = [&"sprawl", &"stuffed"]
const CORNER_TAGS: Array[String] = ["RED", "BLUE", "REF"]
const GRAPPLE_TOP := 74.0
## The clock turns red and pulses for this long before the bell (s).
const CLOCK_HOT := 10
const CLOCK_HOT_COLOR := Color(1.0, 0.36, 0.32)
const CHOKE_W := 360.0
const HINT_BOTTOM := 92.0

const QUALITY_NAMES: Array[String] = ["Low", "Medium", "High", "Ultra"]
const FIGHTER_IDS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const FIGHTER_LABELS: Array[String] = ["Viper Reyes (Striker)", "Anvil Volkov (Wrestler)", "Octopus Lima (BJJ)"]
const AI_LEVEL_NAMES: Array[String] = ["Easy", "Normal", "Hard"]

## Controls help: `[Key]` becomes a keycap.
const HELP_RED: Array[String] = [
	"[W][A][S][D] move   [Shift] fast",
	"[J] jab   [K] cross   [U] lead hook",
	"[I] rear hook   [O] uppercut",
	"[N] leg   [M] body   [L] head kick",
	"[H] elbow   [P] superman   [B] front   [,] spin kick",
	"hold [Q] body shots   hold [Space] block",
	"[C] slip   + direction: duck / lean back",
	"[E] clinch   [F] takedown / sprawl",
	"he is down: strike keys follow up   [P] / [G] dive",
	"clinch: move = push to the cage   [G] turn / better grip",
	"ground: [G] + [A] [D] pass / escape   ([G] fight hands)",
	"ground: hold [Space] + direction: block his move",
	"submission: on top [F] ([F] + [D] armbar)   guard bottom [G] ([G] + [D] triangle)",
	"he shoots and is stopped: [G] standing guillotine",
]
const HELP_BLUE: Array[String] = [
	"[↑][←][↓][→] move   [R Ctrl] fast",
	"Num [1][2][4][5][6] punches",
	"Num [7][8][9] kicks   [0] block",
	"[R Ctrl] + Num [1][2][7][8] special strikes",
	"Num [.] body level   Num [+] slip",
	"Num [/] clinch  [*] takedown  [-] advance",
	"ground: hold [0] + direction: block his move",
	"[R] reset  [F2] AI vs AI  [F3] perf  [F1] help",
]
## Controller help (PS4 / DualShock 4, see PadInput). `{sq}` `{tri}` `{x}` `{o}` become drawn
## face-button glyphs (font independent), `[L1]` etc. keycaps.
const HELP_PAD: Array[String] = [
	"[L-STICK] move   hold [R1] fast",
	"{sq} jab   {tri} cross   {x} leg kick   {o} body kick",
	"hold [L1] + {sq} lead hook   {tri} rear hook",
	"hold [L1] + {x} uppercut   {o} head kick",
	"hold [R1] + {sq} elbow   {tri} superman punch",
	"hold [R1] + {x} front kick   {o} spinning kick",
	"hold [R2] block   hold [L2] body shots",
	"[R-STICK] flick ↑ clinch   ↓ takedown / sprawl",
	"[R-STICK] flick ← → duck / lean back",
	"hold [R2] + [R-STICK] flick: slip any way",
	"he is down: strikes follow up   [R1] + {tri} diving punch",
	"clinch: [L-STICK] push to the cage   [R-STICK] ← → turn",
	"ground: [R-STICK] ← → pass / escape / hands",
	"ground: hold [R2] + [R-STICK] block his move",
	"submission: on top [R-STICK] ↓ (+ [L-STICK] → armbar)",
	"guard bottom: [R-STICK] ← guillotine   → triangle",
	"he shoots and is stopped: [R-STICK] ← → guillotine",
]
## Grapple hints (GrappleHints.hint) per input: [keyboard, controller].
const HINTS := {
	&"neck": ["HIS NECK IS OPEN!   [G] guillotine", "HIS NECK IS OPEN!   [R-STICK] ← → guillotine"],
	&"sprawl": ["TAKEDOWN!   [F] sprawl", "TAKEDOWN!   [R-STICK] ↓ sprawl"],
	&"clinch": ["move: push to the cage   [F] trip   [J] strike   [H] elbow   [E] break free", "[L-STICK] push to the cage   [R-STICK] ↓ trip   ↑ break free   {sq} strike   [R1] + {sq} elbow"],
	&"clinch_held": ["move: push to the cage   [G] better grip   [F] trip   [E] break free", "[L-STICK] push to the cage   [R-STICK] ← → better grip   ↓ trip   ↑ break free"],
	&"cage_press": ["keep pushing!   [J] punch   [H] elbow   [M] knee   [F] take his legs", "keep pushing!   {sq} punch   [R1] + {sq} elbow   {o} knee   [R-STICK] ↓ take his legs"],
	&"cage_pinned": ["OFF THE CAGE!   [G] + [A] [D] turn him   [E] break free", "OFF THE CAGE!   [R-STICK] ← → turn him   ↑ break free"],
	&"guard": ["[E] stand up   [F] sweep   [G] guillotine   [G] + [D] triangle   hold [Space] cover", "[R-STICK] ↑ stand up   ↓ sweep   ← guillotine   → triangle   hold [R2] cover"],
	&"half_guard": ["[G] escape   [F] sweep   hold [Space] cover", "[R-STICK] ← → escape   ↓ sweep   hold [R2] cover"],
	&"escape": ["[G] escape   hold [Space] cover", "[R-STICK] ← → escape   hold [R2] cover"],
	&"choke": ["SUBMISSION!   tap [G] fast   + hold [Space]", "SUBMISSION!   flick [R-STICK] ← → fast   + hold [R2]"],
	&"top": ["[J] strike   [G] better position   [E] stand up", "{sq} strike   [R-STICK] ← → better position   ↑ stand up"],
	&"top_sub": ["[J] strike   [G] better position   [F] submission   [E] stand up", "{sq} strike   [R-STICK] ← → better position   ↓ submission   ↑ stand up"],
	&"top_mount": ["[J] strike   [G] better position   [F] arm triangle   [F] + [D] armbar   [E] stand up", "{sq} strike   [R-STICK] ← → better position   ↓ arm triangle   ↓ + [L-STICK] → armbar   ↑ stand up"],
	&"sub_block": ["HE GOES FOR THE SUBMISSION!   hold [Space]", "HE GOES FOR THE SUBMISSION!   hold [R2]"],
	&"top_choke": ["[G] choke   [J] strike   [E] stand up", "[R-STICK] ← → choke   {sq} strike   ↑ stand up"],
	&"dive": ["[G] follow to the ground", "[R-STICK] ← → follow to the ground"],
	# The position duel: hold the direction the opponent moves in / the counter window.
	&"block_left": ["BLOCK IT!   hold [Space] + [A]", "BLOCK IT!   hold [R2] + [R-STICK] ←"],
	&"block_right": ["BLOCK IT!   hold [Space] + [D]", "BLOCK IT!   hold [R2] + [R-STICK] →"],
	&"block_up": ["BLOCK IT!   hold [Space] + [W]", "BLOCK IT!   hold [R2] + [R-STICK] ↑"],
	&"block_down": ["BLOCK IT!   hold [Space] + [S]", "BLOCK IT!   hold [R2] + [R-STICK] ↓"],
	&"counter": ["COUNTER!   [G] move now", "COUNTER!   [R-STICK] ← → move now"],
	&"counter_guard": ["COUNTER!   [E] stand up   [F] sweep", "COUNTER!   [R-STICK] ↑ stand up   ↓ sweep"],
}
## Hints that need an answer at once (red frame, pulsing).
const HINTS_URGENT: Array[StringName] = [&"neck", &"sprawl", &"choke", &"sub_block", &"block_left", &"block_right",
	&"block_up", &"block_down", &"counter", &"counter_guard", &"cage_pinned"]
const HELP_PAD_P1_GLOBAL := "[OPTIONS] reset  [SHARE] AI vs AI  [TOUCHPAD] help"
const HELP_KEYS_GLOBAL := "[R] reset  [F2] AI vs AI  [F3] perf  [F1] help"
const PAD_GLYPHS := {"sq": 0, "tri": 1, "x": 2, "o": 3}


## A DualShock face button: dark round cap with the coloured □ / △ / ✕ / ○ drawn as lines,
## so it does not depend on the font having those glyphs.
class PadGlyph extends Control:
	const COLORS: Array[Color] = [Color(0.96, 0.56, 0.78), Color(0.3, 0.88, 0.72),
		Color(0.5, 0.7, 1.0), Color(1.0, 0.42, 0.42)]
	var shape := 0

	func _init(s: int) -> void:
		shape = s
		custom_minimum_size = Vector2(22, 22)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		draw_circle(c, r, Color(0.12, 0.125, 0.155))
		draw_circle(c, r - 0.5, Color(1, 1, 1, 0.26), false, 1.0, true)
		var col := COLORS[shape]
		var k := r * 0.48
		match shape:
			0:
				draw_rect(Rect2(c - Vector2(k, k) * 0.9, Vector2(k, k) * 1.8), col, false, 1.8)
			1:
				var pts := PackedVector2Array([c + Vector2(0, -k * 1.05), c + Vector2(k * 1.0, k * 0.72),
					c + Vector2(-k * 1.0, k * 0.72), c + Vector2(0, -k * 1.05)])
				draw_polyline(pts, col, 1.8, true)
			2:
				draw_line(c + Vector2(-k, -k), c + Vector2(k, k), col, 2.0, true)
				draw_line(c + Vector2(k, -k), c + Vector2(-k, k), col, 2.0, true)
			3:
				draw_circle(c, k, col, false, 1.8, true)


## Per-zone bar state (damage trail etc.).
class ZoneBar:
	var bar: HudBar
	var value_label: Label
	var shown_value := -1
	var trail := 1000.0
	var last_pm := 1000
	var hold_until := 0.0
	var last_now := -1.0

	func update(value: float, now_ms: float, grad: Gradient) -> void:
		var pm := Hud.to_permille(value, Hud.MAX_HEALTH)
		var dt := 0.0 if last_now < 0.0 else maxf(0.0, now_ms - last_now)
		last_now = now_ms
		if pm < last_pm:
			hold_until = now_ms + Hud.TRAIL_HOLD_MS
		last_pm = pm
		if float(pm) >= trail:
			trail = float(pm)
		elif now_ms >= hold_until:
			trail = float(pm) + (trail - float(pm)) * exp(-dt / Hud.TRAIL_TAU_MS)
			if trail - float(pm) < 1.0:
				trail = float(pm)
		bar.set_values(pm, int(round(trail)), grad.sample(float(pm) / 1000.0))
		var shown := int(ceil(value)) if value > 0.0 else 0
		if shown != shown_value:
			shown_value = shown
			value_label.text = str(shown)


## Everything of one corner's plate.
class Plate:
	var root: Control
	var name_label: Label
	var arch_label: Label
	var zones: Array = [] # Array[ZoneBar]
	var stamina: HudBar
	var stamina_pm := -1
	var stamina_low := false
	var guard: PanelContainer
	var guard_label: Label
	var guard_on := false
	var popups: Array = [] # Array[HitPopup]
	var next_popup := 0
	var row_counter := 0


class HitPopup:
	var row: HBoxContainer
	var panel: PanelContainer
	var tag_panel: PanelContainer
	var tag: Label
	var name_label: Label
	var dmg: Label
	var age := -1.0 # < 0: inactive
	var base_y := 0.0


var perf_overlay: PerfOverlay

var _root: Control
var _theme: Theme
var _font_bold: Font
var _font_name: Font
var _font_reg: Font
var _font_caps: FontVariation
var _health_grad: Gradient
var _plates: Array = [] # [red Plate, blue Plate]
var _help: Control
var _help_keys: Array[Control] = [] # [red, blue] keyboard help lines
var _help_pad: Array[Control] = []  # [red, blue] controller help lines
var _quality: OptionButton
var _perf_btn: Button
var _settings_panel: Control
var _auto_block: CheckBox
var _p2_control: CheckBox
var _red_pick: OptionButton
var _blue_pick: OptionButton
var _ai_level: OptionButton
var _active_popups := 0
var _sb_guard_on: StyleBoxFlat
var _sb_guard_off: StyleBoxFlat
var _sb_tag_counter: StyleBoxFlat
var _sb_tag_blocked: StyleBoxFlat
var _sb_tag_corner: Array[StyleBoxFlat] = [] # [red, blue, referee]

# Phase 5 grapple position label + choke meter (cached: Controls only touched on change).
var _grapple_box: VBoxContainer
var _pos_panel: PanelContainer
var _pos_label: Label
var _pos_sb: Array[StyleBoxFlat] = [] # [red, blue, neutral]
var _choke_panel: PanelContainer
var _choke_bar: HudBar
var _choke_caption: Label
var _choke_tap: Label
var _g_state: StringName = &""
var _g_corner: StringName = &""
var _g_choke_pm := 0
var _g_sub_name := ""
var _g_choke_corner: StringName = &""
var _g_tap_hot := false

# Round and clock in the centre badge, the break, and the dark around its cuts.
var _round_label: Label
var _clock_label: Label
var _clock_key := -1
var _clock_s := -1
var _clock_hot := false
var _fade: ColorRect
var _round_panel: RoundPanel

# Grapple hint near the bottom centre: one prebuilt line per hint and input.
var _hint_panel: PanelContainer
var _hint_lines := {} # id -> [keyboard line, controller line]
var _hint_sb: Array[StyleBoxFlat] = [] # [normal, urgent]
var _hint: StringName = &""
var _hint_pad := false
## The position duel around the fighters.
var _duel: GroundDuelView


static func to_permille(v: float, max_v: float) -> int:
	var r := v / max_v if max_v > 0.0 else 0.0
	if r <= 0.0:
		return 0
	if r >= 1.0:
		return 1000
	return int(round(r * 1000.0))


func _ready() -> void:
	layer = 10
	_make_fonts()
	_make_theme()
	_health_grad = Gradient.new()
	_health_grad.offsets = PackedFloat32Array([0.0, 0.22, 0.45, 0.7, 1.0])
	_health_grad.colors = PackedColorArray([
		Color(0.92, 0.18, 0.16), Color(0.96, 0.47, 0.16), Color(0.95, 0.8, 0.26),
		Color(0.55, 0.86, 0.36), Color(0.42, 0.86, 0.4)])

	_root = Control.new()
	_root.name = "HudRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _theme
	add_child(_root)

	_fade = ColorRect.new()
	_fade.name = "Fade"
	_fade.color = Color.BLACK
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.visible = false
	_root.add_child(_fade)  # first: it darkens the picture, not the HUD
	_duel = GroundDuelView.new()
	_duel.name = "GroundDuel"
	_duel.colors = [RED, BLUE]
	_duel.font = _font_caps
	_root.add_child(_duel)
	_plates.append(_build_plate(false))
	_plates.append(_build_plate(true))
	_build_center_badge()
	_build_grapple()
	_build_hint()
	_round_panel = RoundPanel.new()
	_round_panel.name = "RoundPanel"
	_round_panel.setup(_font_name, _font_caps, _health_grad, _help_line("[Enter]  {x}  START NEXT ROUND", 16))
	_root.add_child(_round_panel)
	_build_help()
	_build_settings()

	perf_overlay = PerfOverlay.new()
	perf_overlay.name = "PerfOverlay"
	perf_overlay.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	perf_overlay.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	perf_overlay.offset_right = -MARGIN_X
	perf_overlay.offset_left = -MARGIN_X - 300.0
	perf_overlay.offset_top = POPUP_TOP + POPUP_ROW_H * POPUP_ROWS + 16.0
	_root.add_child(perf_overlay)
	perf_overlay.theme = _theme

	set_fighters({&"name": "Red Fighter", &"archetype": "striker"},
		{&"name": "Blue Fighter", &"archetype": "wrestler"})


# ---------------------------------------------------------------------------- public API

## `red` / `blue`: archetype dicts (`name`, `archetype`), StringName or String keys.
func set_fighters(red: Dictionary, blue: Dictionary) -> void:
	_set_plate_text(_plates[0], red, "RED CORNER")
	_set_plate_text(_plates[1], blue, "BLUE CORNER")
	_fit_names()
	for p: Plate in _plates:
		for z: ZoneBar in p.zones:
			z.trail = 1000.0
			z.last_pm = 1000
			z.last_now = -1.0
			z.hold_until = 0.0


## Duck-typed fighters: `.health` (head, body, leg_l, leg_r), `.stamina`, `.max_stamina`,
## `.block_weight()`. A node whose stamina lives in `.combat` (FighterCombatState) works too.
func update_combat(red: Object, blue: Object, now_ms: float) -> void:
	_update_plate(_plates[0], red, now_ms)
	_update_plate(_plates[1], blue, now_ms)


## Duck-typed CombatEvent: `type`, `attacker` (optional; -1 = referee), `strike`, `damage`,
## `counter`. `&"hit"` / `&"blocked"` show a hit popup under the defender's plate. Phase 5
## grapple types (GRAPPLE_EVENT_NAMES) show a short line, tagged with the corner that won the
## exchange, under the plate of the fighter it happened to (referee lines go to both feeds).
## Every other type (rocked, ko, submission, ...) is ignored: the FightBanner shows those.
func show_combat_event(e: Object, attacker_corner: StringName) -> void:
	var type: StringName = StringName(e.get(&"type"))
	if GRAPPLE_EVENT_NAMES.has(type):
		_show_grapple_event(e, type, attacker_corner)
		return
	if type != &"hit" and type != &"blocked":
		return
	var defender: Plate = _plates[1] if attacker_corner == &"red" else _plates[0]
	var p := _claim_popup(defender)

	var blocked: bool = type == &"blocked"
	var counter: bool = bool(e.get(&"counter"))
	var dmg: float = float(e.get(&"damage"))
	var strike: StringName = StringName(e.get(&"strike"))
	p.name_label.text = STRIKE_NAMES.get(strike, String(strike).to_upper())
	if blocked:
		p.tag.text = "BLOCKED"
		p.tag_panel.add_theme_stylebox_override(&"panel", _sb_tag_blocked)
		p.tag.add_theme_color_override(&"font_color", Color.WHITE)
		p.tag_panel.visible = true
	elif counter:
		p.tag.text = "COUNTER"
		p.tag_panel.add_theme_stylebox_override(&"panel", _sb_tag_counter)
		p.tag.add_theme_color_override(&"font_color", Color(0.08, 0.07, 0.05))
		p.tag_panel.visible = true
	else:
		p.tag_panel.visible = false
	p.dmg.visible = dmg > 0.0
	p.dmg.text = "-%.1f" % dmg
	p.dmg.add_theme_color_override(&"font_color",
		Color(0.67, 0.7, 0.78) if blocked else Color(1.0, 0.42, 0.36))
	_start_popup(p)


## Phase 5: grapple position label and RNC meter. Call every frame. `state` is
## GrappleSystem.state (&"" = free: hidden), `top_corner` &"red"/&"blue" (the top / control
## fighter), `choke` 0..1 (meter shown while > 0). Nothing is touched
## unless a shown value changed.
## `sub_name`: the submission that is on; `by_top`: its attacker is the top fighter.
func update_grapple(state: StringName, top_corner: StringName, choke: float, sub_name := "Choke", by_top := true) -> void:
	if state != _g_state or top_corner != _g_corner:
		_g_state = state
		_g_corner = top_corner
		_pos_panel.visible = state != &""
		if state != &"":
			_pos_label.text = grapple_label(state, top_corner)
			var ci := _corner_index(top_corner)
			_pos_panel.add_theme_stylebox_override(&"panel", _pos_sb[ci])
			_pos_label.add_theme_color_override(&"font_color",
				TEXT if ci == 2 else (RED if ci == 0 else BLUE).lightened(0.55))
	var pm := to_permille(choke, 1.0)
	if not by_top:
		top_corner = &"red" if top_corner == &"blue" else &"blue"
	if pm > 0 and sub_name != _g_sub_name:
		_g_sub_name = sub_name
		_choke_caption.text = sub_name.to_upper()
	if pm != _g_choke_pm or (pm > 0 and top_corner != _g_choke_corner):
		var was_on := _g_choke_pm > 0
		_g_choke_pm = pm
		_choke_panel.visible = pm > 0
		if pm > 0:
			if top_corner != _g_choke_corner or not was_on:
				_g_choke_corner = top_corner
				var c := BLUE if top_corner == &"blue" else RED
				_choke_bar.track_color = Color(c, 0.14)
				_choke_bar.queue_redraw()
			var col := BLUE if _g_choke_corner == &"blue" else RED
			# Attacker's colour, brightening as the tap gets close.
			_choke_bar.set_values(pm, pm, col.lightened(0.3 * clampf((choke - 0.5) / 0.5, 0.0, 1.0)))
			var hot := pm >= 750
			if hot != _g_tap_hot:
				_g_tap_hot = hot
				_choke_tap.add_theme_color_override(&"font_color", Color(1.0, 0.8, 0.25) if hot else TEXT_DIM)
	if _g_tap_hot and _g_choke_pm > 0:
		# Urgent pulse on the TAP end, from the shared clock.
		_choke_tap.modulate.a = lerpf(0.45, 1.0, 0.5 + 0.5 * cos(Time.get_ticks_msec() / 220.0 * PI))
	elif _choke_tap.modulate.a != 1.0:
		_choke_tap.modulate.a = 1.0


## Round, clock and the dark around the cuts between two rounds. Call every frame; Controls
## are only touched when the shown second (or what it counts) changes.
func update_round(f: FightManager) -> void:
	var rest := f.phase == FightManager.BREAK
	var key := f.round_no * 2 + int(rest)
	if key != _clock_key:
		_clock_key = key
		_round_label.text = "BREAK" if rest else "ROUND %d" % f.round_no
	var s := ceili(f.clock() - 1e-6)
	if s != _clock_s:
		_clock_s = s
		_clock_label.text = FightManager.clock_text(f.clock())
	var hot := s <= CLOCK_HOT and f.live()
	if hot != _clock_hot:
		_clock_hot = hot
		_clock_label.add_theme_color_override(&"font_color", CLOCK_HOT_COLOR if hot else TEXT)
		_clock_label.modulate.a = 1.0
	if hot:
		_clock_label.modulate.a = lerpf(0.55, 1.0, fposmod(f.clock(), 1.0))
	var dark := f.fade()
	if dark > 0.0 or _fade.visible:
		_fade.visible = dark > 0.0
		_fade.modulate.a = dark


## The break after the current round: its score and the condition of both. `names`: red, blue.
func show_break(f: FightManager, red: Object, blue: Object, names: Array[String]) -> void:
	_round_panel.show_break(f.card, f.round_no, f.rounds, red, blue, names)


## Every frame of the break. `players`: somebody is there to press a button.
func update_break(f: FightManager, red: Object, blue: Object, players: bool, delta: float) -> void:
	if _round_panel.visible:
		_round_panel.update_break(red, blue, players and f.can_skip(), delta)


func hide_break() -> void:
	_round_panel.hide_break()


## The pause screen takes the place of the break panel until the next update_break().
func cover_break() -> void:
	_round_panel.modulate.a = 0.0


func is_break_visible() -> bool:
	return _round_panel.visible


## Which buttons help right now (GrappleHints id, &"" hides it). Call every frame.
func set_hint(id: StringName, pad: bool) -> void:
	if id != _hint or pad != _hint_pad:
		if _hint != &"":
			(_hint_lines[_hint][1 if _hint_pad else 0] as Control).visible = false
		_hint = id
		_hint_pad = pad
		_hint_panel.visible = id != &""
		if id != &"":
			(_hint_lines[id][1 if pad else 0] as Control).visible = true
			_hint_panel.add_theme_stylebox_override(&"panel", _hint_sb[1 if id in HINTS_URGENT else 0])
			_hint_panel.reset_size()
	if _hint in HINTS_URGENT:
		_hint_panel.modulate.a = lerpf(0.65, 1.0, 0.5 + 0.5 * cos(Time.get_ticks_msec() / 180.0 * PI))
	elif _hint_panel.modulate.a != 1.0:
		_hint_panel.modulate.a = 1.0


func current_hint() -> StringName:
	return _hint


## The position duel on the ground (`on`) and in the clinch: arrows, shields and the counter window (GroundDuelView).
## Call every frame; `centre` = middle of the fighters on the screen, `players` = bit 0 red,
## bit 1 blue is played by a person.
func update_ground_duel(on: bool, centre: Vector2, red: FighterCombatState, blue: FighterCombatState,
		players: int, delta: float) -> void:
	# The turn in the clinch works the same way.
	var clinch := red.g_state == &"clinch" and not red.ko and not blue.ko
	_duel.update(on or clinch, centre, red, blue, players, delta)


## "GUARD · RED TOP", "BACK CONTROL · BLUE", "CLINCH", ... (allocates; only on change).
static func grapple_label(state: StringName, top_corner: StringName) -> String:
	var n: String = GRAPPLE_STATE_NAMES.get(state, String(state).replace("_", " ").to_upper())
	if top_corner == &"":
		return n
	var c := String(top_corner).to_upper()
	if state in GRAPPLE_TOP_STATES:
		return "%s  ·  %s TOP" % [n, c]
	if state == &"back":
		return "%s  ·  %s" % [n, c]
	if state == &"cage":
		return "%s  ·  %s" % [n, c]
	return n


## Reflects the current quality without emitting `quality_selected`.
func set_quality(q: int) -> void:
	_quality.set_block_signals(true)
	_quality.select(clampi(q, 0, QUALITY_NAMES.size() - 1))
	_quality.set_block_signals(false)


func set_auto_block(on: bool) -> void:
	_auto_block.set_pressed_no_signal(on)


func set_p2_control(on: bool) -> void:
	_p2_control.set_pressed_no_signal(on)
	_ai_level.disabled = on


## Show the current fight setup without emitting signals.
func set_fight_setup(red_id: StringName, blue_id: StringName, ai_level: int) -> void:
	_red_pick.select(FIGHTER_IDS.find(red_id))
	_blue_pick.select(FIGHTER_IDS.find(blue_id))
	_ai_level.select(ai_level)


func set_perf_visible(on: bool) -> void:
	perf_overlay.visible = on
	_perf_btn.set_pressed_no_signal(on)


func toggle_perf() -> void:
	set_perf_visible(not perf_overlay.visible)
	perf_toggled.emit()


## While a corner's gamepad is connected, its help column shows the controller layout.
func set_pad_connected(p1: bool, p2: bool) -> void:
	for side in 2:
		var pad := p1 if side == 0 else p2
		if _help_pad[side].visible != pad:
			_help_pad[side].visible = pad
			_help_keys[side].visible = not pad
	_help.reset_size()


func set_help_visible(on: bool) -> void:
	_help.visible = on


func is_help_visible() -> bool:
	return _help.visible


## Debug UI: the controls help (F1 / touchpad still toggle it), the settings bar (fighter /
## AI / quality dropdowns) and the perf overlay (F3 still toggles it). Game turns it off when
## the Phase 6 menu drives the fights; it stays on for --nomenu, --smoke, --benchmark, --demo.
func set_debug_ui(on: bool) -> void:
	_help.visible = on
	_settings_panel.visible = on
	set_perf_visible(on)


func is_settings_bar_visible() -> bool:
	return _settings_panel.visible


## Retires every hit / grapple popup at once (new fight: nothing from the last one lingers).
func clear_events() -> void:
	for plate: Plate in _plates:
		for p: HitPopup in plate.popups:
			p.age = -1.0
			p.row.visible = false
		plate.next_popup = 0
		plate.row_counter = 0
	_active_popups = 0
	_duel.clear()


## Number of popups currently showing (tests).
func active_popup_count() -> int:
	return _active_popups


# ------------------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	if _active_popups == 0:
		return
	for plate: Plate in _plates:
		for p: HitPopup in plate.popups:
			if p.age < 0.0:
				continue
			p.age += delta
			if p.age >= POPUP_LIFE_S:
				p.age = -1.0
				p.row.visible = false
				_active_popups -= 1
			else:
				_animate_popup(p)


func _animate_popup(p: HitPopup) -> void:
	var t := p.age / POPUP_LIFE_S
	var a := 1.0
	var s := 1.0
	var y := 0.0
	if t < 0.12:
		var k := t / 0.12
		a = k
		s = lerpf(1.14, 1.0, k)
		y = lerpf(-8.0, 0.0, k)
	elif t > 0.7:
		var k := (t - 0.7) / 0.3
		a = 1.0 - k
		y = 5.0 * k
	p.row.modulate.a = a
	p.row.position.y = p.base_y + y
	p.panel.pivot_offset = p.panel.size * 0.5
	p.panel.scale = Vector2(s, s)


## Next pooled popup of a plate's feed; retires whatever still sits in its row.
func _claim_popup(plate: Plate) -> HitPopup:
	var p: HitPopup = plate.popups[plate.next_popup]
	plate.next_popup = (plate.next_popup + 1) % POPUPS_PER_SIDE
	var row := plate.row_counter % POPUP_ROWS
	plate.row_counter += 1
	for other: HitPopup in plate.popups:
		if other != p and other.age >= 0.0 and is_equal_approx(other.base_y, row * POPUP_ROW_H):
			other.age = POPUP_LIFE_S
	p.base_y = row * POPUP_ROW_H
	return p


func _start_popup(p: HitPopup) -> void:
	if p.age < 0.0:
		_active_popups += 1
	p.age = 0.0
	p.row.visible = true
	_animate_popup(p)


static func _corner_index(corner: StringName) -> int:
	if corner == &"red":
		return 0
	if corner == &"blue":
		return 1
	return 2


func _show_grapple_event(e: Object, type: StringName, attacker_corner: StringName) -> void:
	var att: Variant = e.get(&"attacker")
	var referee := att != null and int(att) < 0
	var credit := 2 if referee else _corner_index(attacker_corner)
	if credit < 2 and type in GRAPPLE_EVENTS_CREDIT_OTHER:
		credit = 1 - credit
	var text: String = GRAPPLE_EVENT_NAMES[type]
	if type == &"position":
		var st := StringName(e.get(&"strike"))
		text = GRAPPLE_STATE_NAMES.get(st, text)
	elif type == &"turn" and StringName(e.get(&"strike")) == &"clinch":
		text = "BETTER GRIP"
	elif type == &"clinch_break" and referee:
		text = "BREAK"
	elif type == &"denied" or type == &"held":
		if type == &"denied" and bool(e.get(&"counter")):
			text = "COUNTERED"
		text = "%s %s" % [GRAPPLE_MOVE_NAMES.get(StringName(e.get(&"strike")), "MOVE"), text]
	_show_duel_end(type, credit)
	for i in 2:
		# Line goes under the plate of the fighter it happened to (like hits); referee: both.
		if credit < 2 and i == credit:
			continue
		var p := _claim_popup(_plates[i])
		p.name_label.text = text
		p.tag.text = CORNER_TAGS[credit]
		p.tag_panel.add_theme_stylebox_override(&"panel", _sb_tag_corner[credit])
		p.tag.add_theme_color_override(&"font_color", Color.WHITE if credit < 2 else Color(0.08, 0.07, 0.05))
		p.tag_panel.visible = true
		p.dmg.visible = false
		_start_popup(p)


## Tells the duel view how the transition behind a grapple event ended (credit: who won it).
func _show_duel_end(type: StringName, credit: int) -> void:
	if credit > 1:
		return
	match type:
		&"denied":
			_duel.ended(1 - credit, GroundDuelView.BLOCKED)
		&"held":
			_duel.ended(1 - credit, GroundDuelView.HELD)
		&"position", &"sweep", &"turn":
			_duel.ended(credit, GroundDuelView.THROUGH)
		&"takedown":
			if _duel.is_moving(credit):  # a leg attack: other takedowns have no arrow
				_duel.ended(credit, GroundDuelView.THROUGH)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed(&"toggle_help"):
		_help.visible = not _help.visible
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"toggle_perf"):
		toggle_perf()
		get_viewport().set_input_as_handled()


func _update_plate(p: Plate, f: Object, now_ms: float) -> void:
	if f == null:
		return
	var h: Object = f.get(&"health")
	if h != null:
		for i in 4:
			var z: ZoneBar = p.zones[i]
			z.update(float(h.get(ZONE_KEYS[i])), now_ms, _health_grad)

	var src: Object = f
	if f.get(&"stamina") == null and f.get(&"combat") != null:
		src = f.get(&"combat")
	var sta := float(src.get(&"stamina"))
	var max_sta := float(src.get(&"max_stamina"))
	var pm := to_permille(sta, max_sta)
	var low := sta < STAMINA_LOW
	if pm != p.stamina_pm or low != p.stamina_low:
		p.stamina_pm = pm
		p.stamina.set_values(pm, pm, STAMINA_LOW_COLOR if low else STAMINA_COLOR)
	if low:
		# 0.7 s ease in/out pulse, from the shared clock.
		var ph := 0.5 + 0.5 * cos(now_ms / 700.0 * PI)
		p.stamina.modulate.a = lerpf(0.35, 1.0, ph)
	elif p.stamina_low:
		p.stamina.modulate.a = 1.0
	p.stamina_low = low

	var g := false
	if src.has_method(&"block_weight"):
		g = float(src.call(&"block_weight")) > GUARD_ON
	elif f.has_method(&"block_weight"):
		g = float(f.call(&"block_weight")) > GUARD_ON
	if g != p.guard_on:
		p.guard_on = g
		p.guard.add_theme_stylebox_override(&"panel", _sb_guard_on if g else _sb_guard_off)
		p.guard_label.add_theme_color_override(&"font_color", Color.WHITE if g else Color(1, 1, 1, 0.3))


# --------------------------------------------------------------------------------- build

func _make_fonts() -> void:
	var names := PackedStringArray(["Bahnschrift", "Segoe UI", "Arial", "sans-serif"])
	var bold := SystemFont.new()
	bold.font_names = names
	bold.font_weight = 700
	_font_bold = bold
	var cond := SystemFont.new()
	cond.font_names = names
	cond.font_weight = 700
	cond.font_stretch = 75
	_font_name = cond
	var reg := SystemFont.new()
	reg.font_names = names
	reg.font_weight = 400
	_font_reg = reg
	_font_caps = FontVariation.new()
	_font_caps.base_font = bold
	_font_caps.spacing_glyph = 2


func _make_theme() -> void:
	_theme = Theme.new()
	_theme.default_font = _font_reg
	_theme.default_font_size = 16
	_theme.set_color(&"font_color", &"Label", TEXT)

	var btn := _flat(Color(0.11, 0.115, 0.14, 0.95), Color(1, 1, 1, 0.14), 1, 3)
	btn.content_margin_left = 12
	btn.content_margin_right = 12
	btn.content_margin_top = 5
	btn.content_margin_bottom = 5
	var hover := btn.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.17, 0.18, 0.22, 0.98)
	hover.border_color = Color(1, 1, 1, 0.28)
	var pressed := btn.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.2, 0.24, 0.34, 1.0)
	pressed.border_color = Color(0.45, 0.6, 1.0, 0.7)
	for t: StringName in [&"Button", &"OptionButton"]:
		_theme.set_stylebox(&"normal", t, btn)
		_theme.set_stylebox(&"hover", t, hover)
		_theme.set_stylebox(&"pressed", t, pressed)
		_theme.set_stylebox(&"hover_pressed", t, pressed)
		_theme.set_stylebox(&"focus", t, StyleBoxEmpty.new())
		_theme.set_color(&"font_color", t, TEXT)
		_theme.set_color(&"font_hover_color", t, Color.WHITE)
		_theme.set_color(&"font_pressed_color", t, Color.WHITE)
		_theme.set_color(&"font_hover_pressed_color", t, Color.WHITE)
		_theme.set_font(&"font", t, _font_bold)
		_theme.set_font_size(&"font_size", t, 15)
	var cb := StyleBoxEmpty.new()
	cb.content_margin_left = 4
	cb.content_margin_right = 4
	for s: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus"]:
		_theme.set_stylebox(s, &"CheckBox", cb)
	_theme.set_color(&"font_color", &"CheckBox", Color(1, 1, 1, 0.82))
	_theme.set_color(&"font_hover_color", &"CheckBox", Color.WHITE)
	_theme.set_color(&"font_pressed_color", &"CheckBox", Color.WHITE)
	_theme.set_color(&"font_hover_pressed_color", &"CheckBox", Color.WHITE)
	_theme.set_font_size(&"font_size", &"CheckBox", 15)
	_theme.set_icon(&"checked", &"CheckBox", _check_icon(true))
	_theme.set_icon(&"unchecked", &"CheckBox", _check_icon(false))

	var popup := _flat(Color(0.08, 0.085, 0.105, 0.98), Color(1, 1, 1, 0.16), 1, 3)
	popup.content_margin_left = 4
	popup.content_margin_right = 4
	popup.content_margin_top = 4
	popup.content_margin_bottom = 4
	_theme.set_stylebox(&"panel", &"PopupMenu", popup)
	var phover := _flat(Color(0.2, 0.26, 0.4, 1.0), Color(0, 0, 0, 0), 0, 2)
	_theme.set_stylebox(&"hover", &"PopupMenu", phover)
	_theme.set_font(&"font", &"PopupMenu", _font_bold)
	_theme.set_font_size(&"font_size", &"PopupMenu", 15)
	_theme.set_color(&"font_color", &"PopupMenu", TEXT)
	_theme.set_color(&"font_hover_color", &"PopupMenu", Color.WHITE)


func _check_icon(on: bool) -> Texture2D:
	var size := 18
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var border := Color(1, 1, 1, 0.45) if not on else Color(0.5, 0.68, 1.0)
	var fill := Color(0.1, 0.1, 0.13, 1.0) if not on else Color(0.2, 0.42, 0.95)
	for y in size:
		for x in size:
			var edge := x == 0 or y == 0 or x == size - 1 or y == size - 1
			img.set_pixel(x, y, border if edge else fill)
	if on:
		# Check mark.
		var pts: Array[Vector2i] = []
		for i in 4:
			pts.append(Vector2i(4 + i, 9 + i))
		for i in 8:
			pts.append(Vector2i(7 + i, 12 - i))
		for pt: Vector2i in pts:
			for dy in 2:
				img.set_pixel(pt.x, clampi(pt.y + dy, 0, size - 1), Color.WHITE)
	return ImageTexture.create_from_image(img)


func _setting_option(parent: Container, caption: String, items: Array[String], selected: int, width: float) -> OptionButton:
	var l := _label(caption, _font_caps, 12, TEXT_DIM)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(l)
	var o := OptionButton.new()
	for i in items.size():
		o.add_item(items[i], i)
	o.select(selected)
	o.focus_mode = Control.FOCUS_NONE
	o.custom_minimum_size.x = width
	parent.add_child(o)
	return o


static func _flat(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.anti_aliasing = true
	return s


func _label(text: String, font: Font, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override(&"font", font)
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _hbox(sep: int) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override(&"separation", sep)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


func _build_plate(mirrored: bool) -> Plate:
	var p := Plate.new()
	var accent := BLUE if mirrored else RED

	var root := Control.new()
	root.name = "PlateBlue" if mirrored else "PlateRed"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if mirrored:
		root.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		root.offset_left = -MARGIN_X - PLATE_W
		root.offset_right = -MARGIN_X
	else:
		root.set_anchors_preset(Control.PRESET_TOP_LEFT)
		root.offset_left = MARGIN_X
		root.offset_right = MARGIN_X + PLATE_W
	root.offset_top = MARGIN_Y
	_root.add_child(root)
	p.root = root

	# Panel: dark body with a corner-coloured bottom rule and soft shadow.
	var sb := _flat(Color(0.045, 0.05, 0.065, 0.88), accent, 0, 4)
	sb.border_width_bottom = 3
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 4)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size.x = PLATE_W
	root.add_child(panel)

	# Gradient wash from the outer edge in the corner colour, and a top highlight.
	var wash := TextureRect.new()
	var gt := GradientTexture2D.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	var c0 := Color(accent, 0.34)
	g.colors = PackedColorArray([c0, Color(accent, 0.05), Color(accent, 0.0)])
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	gt.fill_from = Vector2(1, 0) if mirrored else Vector2(0, 0)
	gt.fill_to = Vector2(0, 0) if mirrored else Vector2(1, 0)
	wash.texture = gt
	wash.stretch_mode = TextureRect.STRETCH_SCALE
	wash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wash.set_anchors_preset(Control.PRESET_FULL_RECT)
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wash.show_behind_parent = false

	var stack := Control.new() # gradient layer behind the content inside the panel
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(stack)
	stack.add_child(wash)

	var top := TextureRect.new()
	var gt2 := GradientTexture2D.new()
	var g2 := Gradient.new()
	g2.offsets = PackedFloat32Array([0.0, 1.0])
	g2.colors = PackedColorArray([Color(1, 1, 1, 0.07), Color(1, 1, 1, 0.0)])
	gt2.gradient = g2
	gt2.width = 4
	gt2.height = 64
	gt2.fill_from = Vector2(0, 0)
	gt2.fill_to = Vector2(0, 1)
	top.texture = gt2
	top.stretch_mode = TextureRect.STRETCH_SCALE
	top.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	top.set_anchors_preset(Control.PRESET_FULL_RECT)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(top)

	# Outer edge: solid corner stripe.
	var stripe := ColorRect.new()
	stripe.color = accent
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if mirrored:
		stripe.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
		stripe.offset_left = -8
	else:
		stripe.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		stripe.offset_right = 8
	stack.add_child(stripe)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override(&"margin_left", 18 if mirrored else 26)
	margin.add_theme_constant_override(&"margin_right", 26 if mirrored else 18)
	margin.add_theme_constant_override(&"margin_top", 10)
	margin.add_theme_constant_override(&"margin_bottom", 14)
	panel.add_child(margin)

	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 5)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(v)

	# Header: name + archetype / corner.
	var head := _hbox(14)
	head.alignment = BoxContainer.ALIGNMENT_END if mirrored else BoxContainer.ALIGNMENT_BEGIN
	v.add_child(head)
	p.name_label = _label("", _font_name, NAME_SIZE, TEXT)
	p.name_label.custom_minimum_size.y = _font_name.get_height(NAME_SIZE)
	p.name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.name_label.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.5))
	p.name_label.add_theme_constant_override(&"shadow_offset_y", 2)
	p.arch_label = _label("", _font_caps, ARCH_SIZE, Color(accent.lightened(0.45), 0.95))
	p.arch_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var arch_box := VBoxContainer.new()
	arch_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arch_box.alignment = BoxContainer.ALIGNMENT_CENTER
	arch_box.add_child(p.arch_label)
	p.arch_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if mirrored else HORIZONTAL_ALIGNMENT_LEFT
	if mirrored:
		head.add_child(arch_box)
		head.add_child(p.name_label)
	else:
		head.add_child(p.name_label)
		head.add_child(arch_box)

	# Health rows.
	v.add_child(_zone_row(p, 0, mirrored, 18, 26))
	v.add_child(_zone_row(p, 1, mirrored, 18, 26))
	var legs := _hbox(28)
	legs.add_child(_zone_row(p, 2, mirrored, 12, 20))
	legs.add_child(_zone_row(p, 3, mirrored, 12, 20))
	for c: Control in legs.get_children():
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if mirrored:
		legs.move_child(legs.get_child(1), 0)
	v.add_child(legs)

	# Stamina + guard.
	var srow := _hbox(10)
	var sl := _label("STA", _font_caps, 12, TEXT_DIM)
	sl.custom_minimum_size.x = 58
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if mirrored else HORIZONTAL_ALIGNMENT_LEFT
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.stamina = HudBar.new()
	p.stamina.mirrored = mirrored
	p.stamina.ticks = 0
	p.stamina.custom_minimum_size = Vector2(0, 7)
	p.stamina.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.stamina.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.stamina.set_values(1000, 1000, STAMINA_COLOR)
	p.guard = PanelContainer.new()
	p.guard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.guard_label = _label("GUARD", _font_caps, 12, Color(1, 1, 1, 0.3))
	p.guard.add_child(p.guard_label)
	if _sb_guard_off == null:
		_sb_guard_off = _flat(Color(1, 1, 1, 0.03), Color(1, 1, 1, 0.16), 1, 2)
		_sb_guard_off.content_margin_left = 8
		_sb_guard_off.content_margin_right = 8
		_sb_guard_off.content_margin_top = 1
		_sb_guard_off.content_margin_bottom = 1
		_sb_guard_on = _sb_guard_off.duplicate() as StyleBoxFlat
		_sb_guard_on.bg_color = Color(0.18, 0.56, 0.9)
		_sb_guard_on.border_color = Color(0.5, 0.78, 1.0)
		_sb_guard_on.shadow_color = Color(0.3, 0.65, 1.0, 0.6)
		_sb_guard_on.shadow_size = 6
	p.guard.add_theme_stylebox_override(&"panel", _sb_guard_off)
	var row_items: Array[Control] = [sl, p.stamina, p.guard]
	if mirrored:
		row_items.reverse()
	for c: Control in row_items:
		srow.add_child(c)
	v.add_child(srow)

	_build_popups(p, mirrored, accent)
	return p


func _zone_row(p: Plate, i: int, mirrored: bool, bar_h: int, label_w: int) -> HBoxContainer:
	var row := _hbox(10)
	var l := _label(ZONE_LABELS[i], _font_caps, 12, TEXT_DIM)
	l.custom_minimum_size.x = 58
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if mirrored else HORIZONTAL_ALIGNMENT_LEFT
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bar := HudBar.new()
	bar.mirrored = mirrored
	bar.custom_minimum_size = Vector2(0, bar_h)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.ticks = 4 if bar_h > 14 else 2
	var val := _label("100", _font_bold, 15 if bar_h > 14 else 13, TEXT)
	val.custom_minimum_size.x = label_w + 6
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if mirrored else HORIZONTAL_ALIGNMENT_RIGHT
	val.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var items: Array[Control] = [l, bar, val]
	if mirrored:
		items.reverse()
	for c: Control in items:
		row.add_child(c)
	var z := ZoneBar.new()
	z.bar = bar
	z.value_label = val
	bar.set_values(1000, 1000, _health_grad.sample(1.0))
	p.zones.append(z)
	return row


func _build_popups(p: Plate, mirrored: bool, defender_accent: Color) -> void:
	var lane := Control.new()
	lane.name = "PopupsBlue" if mirrored else "PopupsRed"
	lane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if mirrored:
		lane.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		lane.offset_left = -MARGIN_X - PLATE_W
		lane.offset_right = -MARGIN_X
	else:
		lane.set_anchors_preset(Control.PRESET_TOP_LEFT)
		lane.offset_left = MARGIN_X
		lane.offset_right = MARGIN_X + PLATE_W
	lane.offset_top = POPUP_TOP
	lane.offset_bottom = POPUP_TOP + POPUP_ROW_H * POPUP_ROWS
	_root.add_child(lane)

	if _sb_tag_counter == null:
		_sb_tag_counter = _flat(Color(0.95, 0.71, 0.11), Color(0, 0, 0, 0), 0, 2)
		_sb_tag_counter.content_margin_left = 7
		_sb_tag_counter.content_margin_right = 7
		_sb_tag_blocked = _sb_tag_counter.duplicate() as StyleBoxFlat
		_sb_tag_blocked.bg_color = Color(0.18, 0.43, 0.72)
		for c: Color in [RED, BLUE, Color(0.85, 0.85, 0.88)]:
			var t := _sb_tag_counter.duplicate() as StyleBoxFlat
			t.bg_color = c
			_sb_tag_corner.append(t)

	var sb := _flat(Color(0.04, 0.045, 0.06, 0.9), defender_accent, 0, 3)
	if mirrored:
		sb.border_width_right = 4
	else:
		sb.border_width_left = 4
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 6

	for i in POPUPS_PER_SIDE:
		var pp := HitPopup.new()
		pp.row = _hbox(0)
		pp.row.alignment = BoxContainer.ALIGNMENT_END if mirrored else BoxContainer.ALIGNMENT_BEGIN
		pp.row.size = Vector2(PLATE_W, POPUP_ROW_H - 6)
		pp.row.custom_minimum_size = Vector2(PLATE_W, POPUP_ROW_H - 6)
		pp.row.visible = false
		lane.add_child(pp.row)
		pp.panel = PanelContainer.new()
		pp.panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pp.panel.add_theme_stylebox_override(&"panel", sb)
		pp.row.add_child(pp.panel)
		var h := _hbox(12)
		pp.panel.add_child(h)
		pp.tag_panel = PanelContainer.new()
		pp.tag_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pp.tag_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pp.tag_panel.add_theme_stylebox_override(&"panel", _sb_tag_counter)
		pp.tag = _label("", _font_caps, 13, Color.WHITE)
		pp.tag_panel.add_child(pp.tag)
		pp.name_label = _label("", _font_name, 26, TEXT)
		pp.dmg = _label("", _font_name, 26, Color(1.0, 0.42, 0.36))
		var items: Array[Control] = [pp.tag_panel, pp.name_label, pp.dmg]
		if mirrored:
			items.reverse()
		for c: Control in items:
			h.add_child(c)
		p.popups.append(pp)


func _build_center_badge() -> void:
	var badge := PanelContainer.new()
	badge.name = "CenterBadge"
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.set_anchors_preset(Control.PRESET_CENTER_TOP)
	badge.grow_horizontal = Control.GROW_DIRECTION_BOTH
	badge.offset_top = MARGIN_Y
	var sb := _flat(Color(0.045, 0.05, 0.065, 0.9), Color(1, 1, 1, 0.12), 1, 4)
	sb.border_width_bottom = 3
	sb.border_color = Color(0.85, 0.85, 0.9, 0.5)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 4
	sb.content_margin_bottom = 6
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 10
	badge.add_theme_stylebox_override(&"panel", sb)
	var h := _hbox(10)
	badge.add_child(h)
	var r := ColorRect.new()
	r.color = RED
	r.custom_minimum_size = Vector2(6, 26)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_round_label = _label("ROUND 1", _font_caps, 15, TEXT_DIM)
	_round_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_round_label.custom_minimum_size.x = 84
	_round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Fixed width: the badge does not breathe with the digits.
	_clock_label = _label("3:00", _font_name, 30, TEXT)
	_clock_label.custom_minimum_size.x = 66
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var b := ColorRect.new()
	b.color = BLUE
	b.custom_minimum_size = Vector2(6, 26)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(r)
	h.add_child(_round_label)
	h.add_child(_clock_label)
	h.add_child(b)
	_root.add_child(badge)


## Position label + choke meter, centred under the clock (between the two plates).
func _build_grapple() -> void:
	_grapple_box = VBoxContainer.new()
	_grapple_box.name = "Grapple"
	_grapple_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grapple_box.add_theme_constant_override(&"separation", 8)
	_grapple_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_grapple_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_grapple_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_grapple_box.offset_top = GRAPPLE_TOP
	_root.add_child(_grapple_box)

	for c: Color in [RED, BLUE, Color(0.85, 0.85, 0.9)]:
		var sb := _flat(Color(0.045, 0.05, 0.065, 0.86), Color(c, 0.9), 0, 3)
		sb.border_width_bottom = 2
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 2
		sb.content_margin_bottom = 3
		sb.shadow_color = Color(0, 0, 0, 0.4)
		sb.shadow_size = 6
		_pos_sb.append(sb)
	_pos_panel = PanelContainer.new()
	_pos_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pos_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_pos_panel.add_theme_stylebox_override(&"panel", _pos_sb[2])
	_pos_label = _label("", _font_caps, 15, TEXT)
	_pos_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pos_panel.add_child(_pos_label)
	_pos_panel.visible = false
	_grapple_box.add_child(_pos_panel)

	_choke_panel = PanelContainer.new()
	_choke_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choke_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var csb := _flat(Color(0.045, 0.05, 0.065, 0.86), Color(1, 1, 1, 0.1), 1, 3)
	csb.content_margin_left = 12
	csb.content_margin_right = 12
	csb.content_margin_top = 5
	csb.content_margin_bottom = 6
	csb.shadow_color = Color(0, 0, 0, 0.4)
	csb.shadow_size = 6
	_choke_panel.add_theme_stylebox_override(&"panel", csb)
	var h := _hbox(10)
	_choke_panel.add_child(h)
	_choke_caption = _label("CHOKE", _font_caps, 12, TEXT_DIM)
	_choke_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_choke_bar = HudBar.new()
	_choke_bar.ticks = 4
	_choke_bar.custom_minimum_size = Vector2(CHOKE_W - 120.0, 12)
	_choke_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_choke_bar.set_values(0, 0, RED)
	_choke_tap = _label("TAP", _font_name, 22, TEXT_DIM)
	_choke_tap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_choke_caption)
	h.add_child(_choke_bar)
	h.add_child(_choke_tap)
	_choke_panel.visible = false
	_grapple_box.add_child(_choke_panel)


func _build_hint() -> void:
	for c: Color in [Color(1, 1, 1, 0.22), Color(1.0, 0.8, 0.25)]:
		var sb := _flat(Color(0.045, 0.05, 0.065, 0.88), c, 2, 5)
		sb.content_margin_left = 20
		sb.content_margin_right = 20
		sb.content_margin_top = 9
		sb.content_margin_bottom = 10
		_hint_sb.append(sb)
	_hint_panel = PanelContainer.new()
	_hint_panel.name = "Hint"
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_panel.offset_bottom = -HINT_BOTTOM
	_hint_panel.add_theme_stylebox_override(&"panel", _hint_sb[0])
	for id: StringName in HINTS:
		var both: Array[Control] = []
		for spec: String in HINTS[id]:
			var line := _help_line(spec, 24)
			line.visible = false
			_hint_panel.add_child(line)
			both.append(line)
		_hint_lines[id] = both
	_hint_panel.visible = false
	_root.add_child(_hint_panel)


func _set_plate_text(p: Plate, def: Dictionary, corner: String) -> void:
	var n: String = str(def.get(&"name", def.get("name", "Fighter")))
	var a: String = str(def.get(&"archetype", def.get("archetype", "")))
	p.name_label.text = n.to_upper()
	p.arch_label.text = ("%s  ·  %s" % [a.to_upper(), corner]) if a != "" else corner


## Long names get smaller instead of widening the plate over the clock or off the screen;
## both the same, so the plates look alike.
func _fit_names() -> void:
	var font_size := NAME_SIZE
	for p: Plate in _plates:
		var side := _font_caps.get_string_size(p.arch_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, ARCH_SIZE).x
		font_size = mini(font_size, fit_font_size(_font_name, p.name_label.text, NAME_SIZE, PLATE_W - PLATE_PAD - side))
	for p: Plate in _plates:
		p.name_label.add_theme_font_size_override(&"font_size", font_size)


## The largest font size up to `font_size` at which `text` is no wider than `width`: the
## system fonts differ from PC to PC.
static func fit_font_size(font: Font, text: String, font_size: int, width: float) -> int:
	var need := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	return font_size if need <= width else maxi(8, int(font_size * width / need))


func _keycap(text: String, font_size := 13) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _flat(Color(0.12, 0.125, 0.155), Color(1, 1, 1, 0.26), 1, 3)
	sb.border_width_bottom = 2
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	pc.add_theme_stylebox_override(&"panel", sb)
	pc.custom_minimum_size.x = 24
	var l := _label(text, _font_bold, font_size, TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pc.add_child(l)
	return pc


func _help_block(lines: Array[String]) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override(&"separation", 4)
	for line: String in lines:
		v.add_child(_help_line(line))
	return v


## `[Key]` becomes a keycap, `{sq}` / `{tri}` / `{x}` / `{o}` a drawn DualShock face button.
func _help_line(spec: String, font_size := 14) -> HBoxContainer:
	var h := _hbox(3)
	var i := 0
	var buf := ""
	while i < spec.length():
		var ch := spec[i]
		if ch == "[" or ch == "{":
			var j := spec.find("]" if ch == "[" else "}", i + 1)
			if buf.strip_edges() != "":
				h.add_child(_label(" " + buf.strip_edges() + " ", _font_reg, font_size, Color(1, 1, 1, 0.78)))
			elif buf != "" and h.get_child_count() > 0:
				h.add_child(_spacer(4))
			buf = ""
			var token := spec.substr(i + 1, j - i - 1)
			if ch == "{":
				h.add_child(PadGlyph.new(PAD_GLYPHS[token]))
			else:
				var cap := _keycap(token, font_size - 1)
				cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				h.add_child(cap)
			i = j + 1
		else:
			buf += ch
			i += 1
	if buf.strip_edges() != "":
		h.add_child(_label(" " + buf.strip_edges(), _font_reg, font_size, Color(1, 1, 1, 0.78)))
	return h


func _spacer(w: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.x = w
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _build_help() -> void:
	var panel := PanelContainer.new()
	panel.name = "Help"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = MARGIN_X
	panel.offset_bottom = -MARGIN_Y
	var sb := _flat(Color(0.035, 0.04, 0.05, 0.78), Color(1, 1, 1, 0.08), 1, 4)
	sb.content_margin_left = 14
	sb.content_margin_right = 16
	sb.content_margin_top = 8
	sb.content_margin_bottom = 10
	panel.add_theme_stylebox_override(&"panel", sb)
	var cols := _hbox(28)
	panel.add_child(cols)
	for side in 2:
		var v := VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override(&"separation", 4)
		cols.add_child(v)
		var th := _hbox(8)
		var dot := ColorRect.new()
		dot.color = RED if side == 0 else BLUE
		dot.custom_minimum_size = Vector2(4, 14)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		th.add_child(dot)
		th.add_child(_label("YOU · RED" if side == 0 else "OPPONENT · BLUE (DEBUG)", _font_caps, 12, TEXT_DIM))
		v.add_child(th)
		var keys := _help_block(HELP_RED if side == 0 else HELP_BLUE)
		v.add_child(keys)
		var pad_lines: Array[String] = HELP_PAD.duplicate()
		pad_lines.append(HELP_PAD_P1_GLOBAL if side == 0 else HELP_KEYS_GLOBAL)
		var pad := _help_block(pad_lines)
		pad.visible = false
		v.add_child(pad)
		_help_keys.append(keys)
		_help_pad.append(pad)
	_root.add_child(panel)
	_help = panel


func _build_settings() -> void:
	var panel := PanelContainer.new()
	panel.name = "Settings"
	_settings_panel = panel
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -MARGIN_X
	panel.offset_bottom = -MARGIN_Y
	var sb := _flat(Color(0.035, 0.04, 0.05, 0.82), Color(1, 1, 1, 0.08), 1, 4)
	sb.content_margin_left = 14
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override(&"panel", sb)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 8)
	panel.add_child(rows)

	# Row 1: fight setup.
	var f := _hbox(14)
	f.alignment = BoxContainer.ALIGNMENT_END
	rows.add_child(f)
	_red_pick = _setting_option(f, "YOU", FIGHTER_LABELS, 0, 230)
	_red_pick.item_selected.connect(func(i: int) -> void: fighter_selected.emit(&"red", FIGHTER_IDS[i]))
	_blue_pick = _setting_option(f, "OPPONENT", FIGHTER_LABELS, 1, 230)
	_blue_pick.item_selected.connect(func(i: int) -> void: fighter_selected.emit(&"blue", FIGHTER_IDS[i]))
	_ai_level = _setting_option(f, "AI", AI_LEVEL_NAMES, 1, 110)
	_ai_level.item_selected.connect(func(i: int) -> void: ai_level_selected.emit(i))

	# Row 2: graphics and debug options.
	var h := _hbox(14)
	rows.add_child(h)

	var ql := _label("GRAPHICS", _font_caps, 12, TEXT_DIM)
	ql.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ql)
	_quality = OptionButton.new()
	for i in QUALITY_NAMES.size():
		_quality.add_item(QUALITY_NAMES[i], i)
	_quality.select(2)
	_quality.focus_mode = Control.FOCUS_NONE
	_quality.custom_minimum_size.x = 120
	_quality.item_selected.connect(func(idx: int) -> void: quality_selected.emit(idx))
	h.add_child(_quality)

	_auto_block = CheckBox.new()
	_auto_block.text = "Opponent auto-block"
	_auto_block.focus_mode = Control.FOCUS_NONE
	_auto_block.toggled.connect(func(on: bool) -> void: auto_block_toggled.emit(on))
	h.add_child(_auto_block)

	_p2_control = CheckBox.new()
	_p2_control.text = "Arrows / numpad control opponent"
	_p2_control.button_pressed = false
	_p2_control.focus_mode = Control.FOCUS_NONE
	_p2_control.toggled.connect(func(on: bool) -> void:
		_ai_level.disabled = on
		p2_control_toggled.emit(on))
	h.add_child(_p2_control)

	_perf_btn = Button.new()
	_perf_btn.text = "Perf overlay"
	_perf_btn.toggle_mode = true
	_perf_btn.button_pressed = true
	_perf_btn.focus_mode = Control.FOCUS_NONE
	_perf_btn.toggled.connect(func(on: bool) -> void:
		perf_overlay.visible = on
		perf_toggled.emit())
	h.add_child(_perf_btn)

	var reset := Button.new()
	reset.text = "Reset"
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(func() -> void: reset_requested.emit())
	h.add_child(reset)
	_root.add_child(panel)
