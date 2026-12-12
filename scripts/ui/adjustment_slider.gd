class_name AdjustmentSlider
extends Control
## A centred slider for one image adjustment (-100..100, 0 in the middle),
## in the image page of the paint picker. The track fills from the centre
## towards the value. Drag or click to set it, double-click to reset it to 0,
## and the arrow keys nudge it while it has focus.

## The value moved (live while dragging).
signal value_changed(value: float)
## A drag, click, reset or nudge started changing the value.
signal edit_started
## A drag or click finished.
signal edit_finished

const TRACK := 4.0
const KNOB := 12.0
const HEIGHT := 20.0

## -1..1.
var value := 0.0
var _dragging := false


func _init() -> void:
	custom_minimum_size = Vector2(0, HEIGHT)
	size_flags_horizontal = SIZE_EXPAND_FILL
	focus_mode = FOCUS_CLICK
	mouse_default_cursor_shape = CURSOR_POINTING_HAND


func set_value(v: float) -> void:
	if _dragging:
		return
	value = clampf(v, -1.0, 1.0)
	_refresh_tooltip()
	queue_redraw()


func _refresh_tooltip() -> void:
	tooltip_text = "%d (double-click to reset)" % roundi(value * 100.0)


func _track_rect() -> Rect2:
	return Rect2(Vector2(KNOB * 0.5, (size.y - TRACK) * 0.5), Vector2(maxf(size.x - KNOB, 1.0), TRACK))


func _x_for(v: float) -> float:
	var r := _track_rect()
	return r.position.x + r.size.x * (v + 1.0) * 0.5


func _value_at(x: float) -> float:
	var r := _track_rect()
	var v := (x - r.position.x) / r.size.x * 2.0 - 1.0
	v = clampf(snappedf(v, 0.01), -1.0, 1.0)
	# A little stickiness around the centre makes 0 easy to land on.
	return 0.0 if absf(v) < 0.03 else v


func _draw() -> void:
	var r := _track_rect()
	draw_rect(r, UiTheme.BORDER)
	var cx := _x_for(0.0)
	var vx := _x_for(value)
	if absf(vx - cx) > 0.5:
		draw_rect(Rect2(Vector2(minf(cx, vx), r.position.y), Vector2(absf(vx - cx), r.size.y)), UiTheme.ACCENT)
	draw_line(Vector2(cx, r.position.y - 3), Vector2(cx, r.end.y + 3), UiTheme.TEXT_SECONDARY, 1.0)
	var c := Vector2(vx, size.y * 0.5)
	draw_circle(c, KNOB * 0.5, UiTheme.PANEL)
	draw_arc(c, KNOB * 0.5, 0.0, TAU, 24, UiTheme.TEXT_SECONDARY if not has_focus() else UiTheme.ACCENT, 1.0, true)


func _apply(v: float) -> void:
	if is_equal_approx(v, value):
		return
	value = v
	_refresh_tooltip()
	queue_redraw()
	value_changed.emit(value)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and event.double_click:
			_dragging = false
			edit_started.emit()
			_apply(0.0)
			edit_finished.emit()
		elif event.pressed:
			_dragging = true
			edit_started.emit()
			_apply(_value_at(event.position.x))
		elif _dragging:
			_dragging = false
			edit_finished.emit()
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_apply(_value_at(event.position.x))
		accept_event()
	elif event is InputEventKey and event.pressed and (event.keycode == KEY_LEFT or event.keycode == KEY_RIGHT):
		var step := 0.1 if event.shift_pressed else 0.01
		edit_started.emit()
		_apply(clampf(snappedf(value + (step if event.keycode == KEY_RIGHT else -step), 0.01), -1.0, 1.0))
		edit_finished.emit()
		accept_event()
