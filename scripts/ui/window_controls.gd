class_name WindowControls
extends Control
## Minimize, maximize (or restore) and close, drawn at the right end of the
## header on Windows and Linux, where the window has no native frame. Each
## acts when the button is released over it, as system title bar buttons do.
## The glyphs are simple original line drawings.

const BUTTON_WIDTH := 46.0
const CLOSE_HOVER := Color("#d13438")
const HOVER := Color(1, 1, 1, 0.1)
const PRESSED := Color(1, 1, 1, 0.16)
const GLYPH := Color(1, 1, 1, 0.85)
const GLYPH_UNFOCUSED := Color(1, 1, 1, 0.45)

const BUTTONS := ["minimize", "maximize", "close"]

var chrome: WindowChrome

var _hover := -1
var _pressed := -1


func _init() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_NONE
	tooltip_text = " "


func _ready() -> void:
	custom_minimum_size = Vector2(BUTTON_WIDTH * BUTTONS.size(), 0)


func button_rect(i: int) -> Rect2:
	return Rect2(i * BUTTON_WIDTH, 0, BUTTON_WIDTH, size.y)


func _button_at(pos: Vector2) -> int:
	for i in BUTTONS.size():
		if button_rect(i).has_point(pos):
			return i
	return -1


func _get_tooltip(at_position: Vector2) -> String:
	match _button_at(at_position):
		0:
			return "Minimize"
		1:
			return "Restore down" if chrome and chrome.is_maximized() else "Maximize"
		2:
			return "Close"
	return ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var h := _button_at(event.position)
		if h != _hover:
			_hover = h
			queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if event.pressed:
			_pressed = _button_at(event.position)
		else:
			var released_on := _button_at(event.position)
			var was := _pressed
			_pressed = -1
			if was >= 0 and was == released_on:
				press(BUTTONS[was])
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hover = -1
		queue_redraw()


## Runs a button's action: "minimize", "maximize" or "close".
func press(button: String) -> void:
	if chrome == null:
		return
	match button:
		"minimize":
			chrome.minimize()
		"maximize":
			chrome.toggle_maximize()
		"close":
			chrome.request_close()


func _draw() -> void:
	var focused := chrome == null or chrome.is_window_focused()
	for i in BUTTONS.size():
		var r := button_rect(i)
		var is_close := i == 2
		var color := GLYPH if focused else GLYPH_UNFOCUSED
		if i == _hover:
			if is_close:
				draw_rect(r, CLOSE_HOVER.darkened(0.15) if i == _pressed else CLOSE_HOVER)
				color = Color.WHITE
			else:
				draw_rect(r, PRESSED if i == _pressed else HOVER)
				color = GLYPH
		var c := (r.get_center()).floor() + Vector2(0.5, 0.5)
		match BUTTONS[i]:
			"minimize":
				draw_line(c + Vector2(-5, 0), c + Vector2(5, 0), color, 1.0)
			"maximize":
				if chrome and chrome.is_maximized():
					# Two overlapping boxes: restore down.
					draw_rect(Rect2(c + Vector2(-5, -3), Vector2(8, 8)), color, false, 1.0)
					draw_polyline(PackedVector2Array([c + Vector2(-3, -3), c + Vector2(-3, -5), c + Vector2(5, -5), c + Vector2(5, 3), c + Vector2(3, 3)]), color, 1.0)
				else:
					draw_rect(Rect2(c + Vector2(-5, -5), Vector2(10, 10)), color, false, 1.0)
			"close":
				draw_line(c + Vector2(-5, -5), c + Vector2(5, 5), color, 1.0, true)
				draw_line(c + Vector2(5, -5), c + Vector2(-5, 5), color, 1.0, true)
