class_name BoxModelView
extends Control
## Dev Mode's box model diagram: the layer's offset from its frame around
## the outside, then its border, its padding (auto layout frames) and its
## size in the middle, with the gap between children under the size.

## A dictionary from DevInspect.box_model().
var model := {}:
	set(v):
		model = v
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(0, 150)
	mouse_filter = MOUSE_FILTER_PASS


static func _n(v: float) -> String:
	return DevInspect.num(v)


func _draw() -> void:
	if model.is_empty():
		return
	var font := get_theme_default_font()
	var fs := 10
	var r := Rect2(Vector2.ZERO, size).grow(-0.5)
	var outer := r
	var border := outer.grow(-18)
	var padding := border.grow(-16)
	var content := padding.grow(-18)

	# Position: dashed outline and the offsets from the frame.
	_dashed(outer, UiTheme.TEXT_SECONDARY)
	_label(font, fs, Vector2(outer.position.x + 6, outer.position.y + 2), "Position", UiTheme.TEXT_SECONDARY, false)
	_label(font, fs, Vector2(outer.get_center().x, outer.position.y + 9), _n(model["top"]), UiTheme.TEXT, true)
	_label(font, fs, Vector2(outer.position.x + 9, outer.get_center().y), _n(model["left"]), UiTheme.TEXT, true)

	# Border.
	draw_rect(border, UiTheme.HOVER)
	draw_rect(border, UiTheme.BORDER.darkened(0.15), false, 1.0)
	_label(font, fs, Vector2(border.position.x + 5, border.position.y + 1), "Border", UiTheme.TEXT_SECONDARY, false)
	var bw := _n(model["border"])
	_label(font, fs, Vector2(border.get_center().x, border.position.y + 8), bw if model["border"] > 0.0 else "–", UiTheme.TEXT, true)

	# Padding.
	draw_rect(padding, Color(UiTheme.SPACING, 0.12))
	_dashed(padding, Color(UiTheme.SPACING, 0.7))
	var pads: Array = model["padding"]
	_label(font, fs, Vector2(padding.position.x + 5, padding.position.y + 1), "Padding", UiTheme.SPACING.darkened(0.2), false)
	_label(font, fs, Vector2(padding.get_center().x, padding.position.y + 9), _pad(pads[0]), UiTheme.TEXT, true)
	_label(font, fs, Vector2(padding.end.x - 9, padding.get_center().y), _pad(pads[1]), UiTheme.TEXT, true)
	_label(font, fs, Vector2(padding.get_center().x, padding.end.y - 9), _pad(pads[2]), UiTheme.TEXT, true)
	_label(font, fs, Vector2(padding.position.x + 9, padding.get_center().y), _pad(pads[3]), UiTheme.TEXT, true)

	# Content: the layer's size, and the gap between auto layout children.
	draw_rect(content, UiTheme.PANEL)
	draw_rect(content, UiTheme.ACCENT, false, 1.0)
	var text := "%s × %s" % [_n(model["width"]), _n(model["height"])]
	if model["auto_layout"]:
		_label(font, fs, content.get_center() - Vector2(0, 6), text, UiTheme.TEXT, true)
		var gap: float = model["gap"]
		_label(font, fs, content.get_center() + Vector2(0, 7), "gap " + ("auto" if gap < 0.0 else _n(gap)), UiTheme.SPACING.darkened(0.2), true)
	else:
		_label(font, fs, content.get_center(), text, UiTheme.TEXT, true)


static func _pad(v: float) -> String:
	return "–" if is_zero_approx(v) else _n(v)


func _label(font: Font, fs: int, at: Vector2, text: String, color: Color, centered: bool) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pos := at
	if centered:
		pos -= Vector2(w * 0.5, -font.get_ascent(fs) * 0.5 + 1.0)
	else:
		pos.y += font.get_ascent(fs)
	draw_string(font, pos.round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


func _dashed(r: Rect2, color: Color) -> void:
	var c := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		draw_dashed_line(c[i], c[(i + 1) % 4], color, 1.0, 3.0)
