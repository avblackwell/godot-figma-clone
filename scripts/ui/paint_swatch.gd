class_name PaintSwatch
extends Button
## Small square showing a paint: a solid colour, or an image thumbnail
## (cropped to fill the square). Opens the paint popover when pressed.

var color := Color.WHITE:
	set(v):
		color = v
		queue_redraw()
var texture: Texture2D:
	set(v):
		texture = v
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(24, 24)
	flat = true
	focus_mode = FOCUS_NONE
	tooltip_text = "Fill"


func _draw() -> void:
	var r := Rect2(Vector2(4, 4), size - Vector2(8, 8))
	if texture:
		var tsz := Vector2(texture.get_size()).max(Vector2.ONE)
		var s := minf(tsz.x / r.size.x, tsz.y / r.size.y)
		var region := Rect2((tsz - r.size * s) * 0.5, r.size * s)
		draw_texture_rect_region(texture, r, region)
	else:
		draw_rect(r, color)
	draw_rect(r, Color(0, 0, 0, 0.1), false, 1.0)
