class_name ConstraintsWidget
extends Control
## A small diagram of a layer inside its frame. Click the line between the
## layer and a side to pin it to that side, the line through the middle to
## centre it; Shift-click the opposite side to pin both (stretch). Pinned
## sides show in the accent colour.

signal picked(horizontal: bool, value: String)

var constraint_h := DesignNode.CONSTRAINT_MIN
var constraint_v := DesignNode.CONSTRAINT_MIN
var _hover := ""


func _init() -> void:
	custom_minimum_size = Vector2(64, 64)
	mouse_filter = MOUSE_FILTER_STOP
	tooltip_text = "Constraints"
	mouse_exited.connect(func(): _hover = ""; queue_redraw())


func set_state(h: String, v: String) -> void:
	constraint_h = h
	constraint_v = v
	queue_redraw()


func _inner() -> Rect2:
	var s := size * 0.34
	return Rect2((size - s) * 0.5, s)


## Which hot spot is under `p`: left, right, top, bottom, hcenter, vcenter.
func _part_at(p: Vector2) -> String:
	var inner := _inner()
	var c := size * 0.5
	if inner.has_point(p):
		# Inside the layer: the nearer centre line.
		return "hcenter" if absf(p.x - c.x) < absf(p.y - c.y) else "vcenter"
	if absf(p.y - c.y) < 8.0:
		if p.x < inner.position.x:
			return "left"
		if p.x > inner.end.x:
			return "right"
	if absf(p.x - c.x) < 8.0:
		if p.y < inner.position.y:
			return "top"
		if p.y > inner.end.y:
			return "bottom"
	return ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var part := _part_at(event.position)
		if part != _hover:
			_hover = part
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var part := _part_at(event.position)
		if part == "":
			return
		accept_event()
		var shift: bool = event.shift_pressed
		match part:
			"left":
				picked.emit(true, DesignNode.CONSTRAINT_STRETCH if shift and constraint_h == DesignNode.CONSTRAINT_MAX else DesignNode.CONSTRAINT_MIN)
			"right":
				picked.emit(true, DesignNode.CONSTRAINT_STRETCH if shift and constraint_h == DesignNode.CONSTRAINT_MIN else DesignNode.CONSTRAINT_MAX)
			"hcenter":
				picked.emit(true, DesignNode.CONSTRAINT_CENTER)
			"top":
				picked.emit(false, DesignNode.CONSTRAINT_STRETCH if shift and constraint_v == DesignNode.CONSTRAINT_MAX else DesignNode.CONSTRAINT_MIN)
			"bottom":
				picked.emit(false, DesignNode.CONSTRAINT_STRETCH if shift and constraint_v == DesignNode.CONSTRAINT_MIN else DesignNode.CONSTRAINT_MAX)
			"vcenter":
				picked.emit(false, DesignNode.CONSTRAINT_CENTER)


func _color(part: String, on: bool) -> Color:
	if on:
		return UiTheme.ACCENT
	if part == _hover:
		return UiTheme.TEXT_SECONDARY
	return Color(UiTheme.TEXT_SECONDARY, 0.4)


func _draw() -> void:
	var outer := Rect2(Vector2(4, 4), size - Vector2(8, 8))
	draw_style_box(UiTheme.box(UiTheme.FIELD, 5), Rect2(Vector2.ZERO, size))
	draw_rect(outer, Color(UiTheme.TEXT_SECONDARY, 0.35), false, 1.0)
	var inner := _inner()
	draw_rect(inner, Color(UiTheme.TEXT_SECONDARY, 0.7), false, 1.0)
	var c := size * 0.5
	var h := constraint_h
	var v := constraint_v
	var w := 2.0
	draw_line(Vector2(outer.position.x + 3, c.y), Vector2(inner.position.x - 3, c.y), _color("left", h == DesignNode.CONSTRAINT_MIN or h == DesignNode.CONSTRAINT_STRETCH), w)
	draw_line(Vector2(inner.end.x + 3, c.y), Vector2(outer.end.x - 3, c.y), _color("right", h == DesignNode.CONSTRAINT_MAX or h == DesignNode.CONSTRAINT_STRETCH), w)
	draw_line(Vector2(c.x, outer.position.y + 3), Vector2(c.x, inner.position.y - 3), _color("top", v == DesignNode.CONSTRAINT_MIN or v == DesignNode.CONSTRAINT_STRETCH), w)
	draw_line(Vector2(c.x, inner.end.y + 3), Vector2(c.x, outer.end.y - 3), _color("bottom", v == DesignNode.CONSTRAINT_MAX or v == DesignNode.CONSTRAINT_STRETCH), w)
	draw_line(Vector2(c.x, inner.position.y + 3), Vector2(c.x, inner.end.y - 3), _color("hcenter", h == DesignNode.CONSTRAINT_CENTER), w)
	draw_line(Vector2(inner.position.x + 3, c.y), Vector2(inner.end.x - 3, c.y), _color("vcenter", v == DesignNode.CONSTRAINT_CENTER), w)
