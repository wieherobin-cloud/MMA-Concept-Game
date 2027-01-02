class_name JudgesRow
extends Control
## The three judges' scorecards on the results screen: the total of each, and his rounds below.

const H := 96.0
const CARD_W := 250.0
## Over more than three rounds.
const CARD_WIDE := 289.0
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
	if _judges.is_empty():
		return
	var n: int = _judges[0].size()
	var w := CARD_W if n <= 3 else CARD_WIDE
	var x := (size.x - _judges.size() * w - (_judges.size() - 1) * GAP) * 0.5
	for j in _judges.size():
		draw_rect(Rect2(x, 10.0, w, H - 10.0), Color(1, 1, 1, 0.045))
		var total := Vector2i.ZERO
		# One column per round.
		var col := (w - 16.0) / maxi(n, 3)
		var cx := x + (w - col * n) * 0.5
		for s: Vector2i in _judges[j]:
			total += s
			draw_string(font, Vector2(cx, 84.0), "%d–%d" % [s.x, s.y], HORIZONTAL_ALIGNMENT_CENTER, col, 18 if n <= 3 else 16, Color(1, 1, 1, 0.7))
			cx += col
		var color := MenuStyle.TEXT_DIM
		if total.x != total.y:
			color = MenuStyle.RED if total.x > total.y else MenuStyle.BLUE
		draw_rect(Rect2(x, H - 3.0, w, 3.0), color)
		draw_string(font_caps, Vector2(x, 28.0), "JUDGE %d" % (j + 1), HORIZONTAL_ALIGNMENT_CENTER, w, 12, MenuStyle.TEXT_DIM)
		draw_string(font, Vector2(x, 62.0), "%d–%d" % [total.x, total.y], HORIZONTAL_ALIGNMENT_CENTER, w, 38, Color.WHITE)
		x += w + GAP
