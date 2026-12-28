class_name HudBar extends Control
## A single custom-drawn bar (track, damage trail, fill, gloss, ticks).
##
## Values are quantised to permille; `queue_redraw()` only runs when a quantised value or
## the colour changes, so an idle bar costs nothing per frame.

## Fill drains towards the screen centre on the blue plate.
@export var mirrored := false
@export var ticks := 4
@export var track_color := Color(1, 1, 1, 0.07)
@export var trail_color := Color(1.0, 0.95, 0.86, 0.92)

var fill_color := Color(0.5, 0.85, 0.37)

var _fill_pm := 1000
var _trail_pm := 1000


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Returns true when something changed (and a redraw was queued).
func set_values(fill_pm: int, trail_pm: int, color: Color) -> bool:
	if fill_pm == _fill_pm and trail_pm == _trail_pm and color == fill_color:
		return false
	_fill_pm = fill_pm
	_trail_pm = trail_pm
	fill_color = color
	queue_redraw()
	return true


func _span(pm: int) -> Rect2:
	var w := size.x * float(pm) / 1000.0
	var x := size.x - w if mirrored else 0.0
	return Rect2(x, 0.0, w, size.y)


func _draw() -> void:
	var full := Rect2(Vector2.ZERO, size)
	draw_rect(full, track_color)
	if _trail_pm > _fill_pm:
		draw_rect(_span(_trail_pm), trail_color)
	if _fill_pm > 0:
		var r := _span(_fill_pm)
		draw_rect(r, fill_color)
		# Gloss on the upper part, darker base line: reads as a lit bar, not a flat rect.
		var gloss := Rect2(r.position, Vector2(r.size.x, r.size.y * 0.42))
		draw_rect(gloss, Color(1, 1, 1, 0.28))
		var base := Rect2(r.position + Vector2(0, r.size.y * 0.8), Vector2(r.size.x, r.size.y * 0.2))
		draw_rect(base, Color(0, 0, 0, 0.22))
		# Bright leading edge.
		var edge_x := r.position.x if mirrored else r.end.x - 2.0
		draw_rect(Rect2(edge_x, 0.0, 2.0, size.y), Color(1, 1, 1, 0.55))
	if ticks > 1:
		for i in range(1, ticks):
			var x := roundf(size.x * float(i) / float(ticks))
			draw_rect(Rect2(x, 0.0, 1.0, size.y), Color(0, 0, 0, 0.45))
	draw_rect(full, Color(1, 1, 1, 0.1), false, 1.0)
