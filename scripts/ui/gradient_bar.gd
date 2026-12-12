class_name GradientBar
extends Control
## The strip of a gradient with its colour stops, in the paint picker.
## Click the strip to add a stop, drag a stop to move it, press Delete to
## remove the selected stop (a gradient keeps at least two).

## Stops changed while dragging (live) or by adding and removing.
signal stops_changed(stops: Array, selected: int)
signal stop_selected(index: int)
## A drag that moved stops ended.
signal drag_finished

const BAR_HEIGHT := 16.0
const MARKER := 14.0

var stops: Array = []
var selected := 0
var _dragging := -1
var _drag_moved := false


func _init() -> void:
	custom_minimum_size = Vector2(0, BAR_HEIGHT + MARKER + 4)
	focus_mode = FOCUS_CLICK
	mouse_default_cursor_shape = CURSOR_POINTING_HAND


func set_stops(p_stops: Array, p_selected: int) -> void:
	if _dragging >= 0:
		return
	stops = p_stops.duplicate(true)
	selected = clampi(p_selected, 0, maxi(stops.size() - 1, 0))
	queue_redraw()


func _bar_rect() -> Rect2:
	return Rect2(Vector2(MARKER * 0.5, 2), Vector2(size.x - MARKER, BAR_HEIGHT))


func _stop_x(t: float) -> float:
	var r := _bar_rect()
	return r.position.x + r.size.x * t


func _t_at(x: float) -> float:
	var r := _bar_rect()
	return clampf((x - r.position.x) / maxf(r.size.x, 1.0), 0.0, 1.0)


func _stop_at(pos: Vector2) -> int:
	var best := -1
	var best_d := MARKER * 0.6
	for i in stops.size():
		var d := absf(_stop_x(float(stops[i]["position"])) - pos.x)
		if d <= best_d and (best == -1 or i == selected):
			best = i
			best_d = d
	return best


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var hit := _stop_at(event.position)
			if hit == -1:
				var t := _t_at(event.position.x)
				var paint := {"stops": stops}
				hit = Paint.add_stop(paint, t)
				stops = paint["stops"]
				selected = hit
				stops_changed.emit(stops.duplicate(true), selected)
			else:
				selected = hit
				stop_selected.emit(selected)
			_dragging = hit
			_drag_moved = false
			queue_redraw()
		elif _dragging >= 0:
			_dragging = -1
			if _drag_moved:
				drag_finished.emit()
		accept_event()
	elif event is InputEventMouseMotion and _dragging >= 0:
		var stop: Dictionary = stops[_dragging]
		stop["position"] = _t_at(event.position.x)
		Paint.sort_stops(stops)
		_dragging = stops.find(stop)
		selected = _dragging
		_drag_moved = true
		stops_changed.emit(stops.duplicate(true), selected)
		queue_redraw()
		accept_event()
	elif event is InputEventKey and event.pressed and (event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE):
		remove_selected()
		accept_event()


func remove_selected() -> void:
	if stops.size() <= 2:
		return
	stops.remove_at(selected)
	selected = clampi(selected - 1, 0, stops.size() - 1)
	stops_changed.emit(stops.duplicate(true), selected)
	queue_redraw()


func _draw() -> void:
	var r := _bar_rect()
	PaintChip.draw_checker(self, r)
	var paint := {"type": Paint.LINEAR, "stops": stops, "handles": [[0.0, 0.5], [1.0, 0.5], [0.0, 1.0]], "opacity": 1.0}
	var pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	PaintRenderer.draw_fill(self, paint, pts, Transform2D(Vector2(r.size.x, 0), Vector2(0, r.size.y), r.position))
	draw_rect(r, Color(0, 0, 0, 0.12), false, 1.0)
	for i in stops.size():
		if i != selected:
			_draw_marker(i)
	if selected < stops.size():
		_draw_marker(selected)


func _draw_marker(i: int) -> void:
	var s: Dictionary = stops[i]
	var x := _stop_x(float(s["position"]))
	var box := Rect2(Vector2(x - MARKER * 0.5, BAR_HEIGHT + 2), Vector2(MARKER, MARKER))
	var border := UiTheme.ACCENT if i == selected else Color(0, 0, 0, 0.35)
	draw_line(Vector2(x, 2), Vector2(x, BAR_HEIGHT + 2), border, 1.0)
	draw_style_box(UiTheme.bordered(Color.WHITE, border, 3, 2 if i == selected else 1), box)
	var inner := box.grow(-3)
	PaintChip.draw_checker(self, inner)
	draw_rect(inner, Color(Paint.to_color(s["color"]), float(s["opacity"])))
