class_name PanelSplitter
extends Control
## An invisible strip along a side panel's inner edge. Drag it to resize the
## panel; double-click to reset the width.

const MIN_WIDTH := 200.0
const MAX_WIDTH := 480.0

var target: Control
## +1 when the panel is to the left of the strip, -1 when to the right.
var direction := 1
var _dragging := false


func _init(p_target: Control, p_direction: int) -> void:
	target = p_target
	direction = p_direction
	mouse_default_cursor_shape = CURSOR_HSIZE
	mouse_filter = MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(6, 0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.double_click:
			target.custom_minimum_size.x = UiTheme.PANEL_WIDTH
		_dragging = event.pressed
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var w := clampf(target.custom_minimum_size.x + event.relative.x * direction, MIN_WIDTH, MAX_WIDTH)
		target.custom_minimum_size.x = w
		accept_event()
