class_name JudgesRow
extends Control
## The three judges' scorecards on the results screen: the total of each, and his rounds below.

const H := 96.0
const CARD_W := 250.0
const GAP := 16.0

var font: Font
var font_caps: Font
## Per judge an Array[Vector2i] with (red, blue) per round.
var _judges: Array = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(900, H)
	visible = false


## Hidden without scorecards (KO, TKO, submission).
func show_cards(judges: Array) -> void:
	_judges = judges
	visible = not judges.is_empty()
	queue_redraw()


func _draw() -> void:
	if font == null:
		return
	var x := (size.x - _judges.size() * CARD_W - (_judges.size() - 1) * GAP) * 0.5
	for j in _judges.size():
		var total := Vector2i.ZERO
		var rounds: PackedStringArray = []
		for s: Vector2i in _judges[j]:
			total += s
			rounds.append("%d–%d" % [s.x, s.y])
		var color := MenuStyle.TEXT_DIM
		if total.x != total.y:
			color = MenuStyle.RED if total.x > total.y else MenuStyle.BLUE
		draw_rect(Rect2(x, 10.0, CARD_W, H - 10.0), Color(1, 1, 1, 0.045))
		draw_rect(Rect2(x, H - 3.0, CARD_W, 3.0), color)
		draw_string(font_caps, Vector2(x, 28.0), "JUDGE %d" % (j + 1), HORIZONTAL_ALIGNMENT_CENTER, CARD_W, 12, MenuStyle.TEXT_DIM)
		draw_string(font, Vector2(x, 62.0), "%d–%d" % [total.x, total.y], HORIZONTAL_ALIGNMENT_CENTER, CARD_W, 38, Color.WHITE)
		draw_string(font, Vector2(x, 84.0), "    ".join(rounds), HORIZONTAL_ALIGNMENT_CENTER, CARD_W, 18, Color(1, 1, 1, 0.7))
		x += CARD_W + GAP
