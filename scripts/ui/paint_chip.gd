class_name PaintChip
extends Button
## A small square previewing one paint (solid or gradient) over a checker
## pattern, so transparency shows. Opens the paint picker when pressed.

const CHECKER := 4.0

var paint := {}:
	set(v):
		paint = v
		queue_redraw()
## Draw the whole paint without its opacity, the way swatches show colour.
var ignore_opacity := false


func _init(p_size := Vector2(24, 24)) -> void:
	custom_minimum_size = p_size
	flat = true
	focus_mode = FOCUS_NONE
	mouse_default_cursor_shape = CURSOR_POINTING_HAND


func _draw() -> void:
	var inset := maxf(2.0, floorf((size.y - 16.0) * 0.5))
	var r := Rect2(Vector2(inset, inset), size - Vector2(inset, inset) * 2.0)
	draw_checker(self, r)
	if not paint.is_empty():
		var p := paint
		if ignore_opacity:
			p = paint.duplicate()
			p["opacity"] = 1.0
		var pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
		PaintRenderer.draw_fill(self, p, pts, Transform2D(Vector2(r.size.x, 0), Vector2(0, r.size.y), r.position))
	draw_rect(r, Color(0, 0, 0, 0.1), false, 1.0)


static func draw_checker(ci: CanvasItem, r: Rect2) -> void:
	ci.draw_rect(r, Color.WHITE)
	var y := r.position.y
	var row := 0
	while y < r.end.y:
		var x := r.position.x + (CHECKER if row % 2 else 0.0)
		while x < r.end.x:
			var cell := Rect2(Vector2(x, y), Vector2(CHECKER, CHECKER)).intersection(r)
			ci.draw_rect(cell, Color(0, 0, 0, 0.08))
			x += CHECKER * 2.0
		y += CHECKER
		row += 1
