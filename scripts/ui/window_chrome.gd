class_name WindowChrome
extends Control
## The app draws its own window header, as desktop design tools do: the tab
## strip sits in the title bar instead of under it.
##
## Three styles, picked once at start-up for the platform:
## - "mac": the native title bar is made transparent (extend to title) and
##   the content runs up under it; the system's own close, minimize and
##   zoom buttons stay, centred in the tab strip, and the strip leaves room
##   for them (none in full screen, where macOS hides them).
## - "custom" (Windows and Linux): the window has no native frame. The tab
##   strip draws minimize, maximize and close (WindowControls), dragging its
##   empty space moves the window through the system (so snapping and
##   moving between screens behave as usual), and thin handles along the
##   window's edges resize it.
## - "native": the ordinary title bar, when the app runs embedded in the
##   Godot editor, headless, or the display server can't start window drags.
##
## This node covers the whole window and only catches input in the resize
## handles along its edges, so main.gd keeps it above everything else.

signal changed
signal close_requested

const STYLE_MAC := "mac"
const STYLE_CUSTOM := "custom"
const STYLE_NATIVE := "native"

## Width of the strip along each edge that resizes the window (custom style).
const EDGE := 5.0
## The corners take a little more room, as on native frames.
const CORNER := 12.0
## Room for the traffic lights when the system reports none.
const MAC_FALLBACK_INSET := 78.0
const MIN_WINDOW_SIZE := Vector2i(720, 480)

var style := STYLE_NATIVE
## Height of the header the system buttons are centred in (the tab strip's).
var header_height := 40.0

## Tests set this to try a style the headless display can't have.
static var forced_style := ""

var _handles: Array[Control] = []
## The mode to go back to when leaving full screen.
var _mode_before_fullscreen := Window.MODE_WINDOWED


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _ready() -> void:
	style = forced_style if forced_style != "" else detect_style()
	var w := get_window()
	_apply_style(w)
	if style == STYLE_CUSTOM:
		_build_handles()
	w.size_changed.connect(_refresh)
	w.titlebar_changed.connect(_refresh)
	w.focus_entered.connect(_refresh)
	w.focus_exited.connect(_refresh)
	_refresh.call_deferred()


## Which style this platform and run can have (see the class notes).
static func detect_style() -> String:
	if Engine.is_embedded_in_editor() or DisplayServer.get_name() == "headless":
		return STYLE_NATIVE
	if OS.get_name() == "macOS":
		return STYLE_MAC if DisplayServer.has_feature(DisplayServer.FEATURE_EXTEND_TO_TITLE) else STYLE_NATIVE
	if DisplayServer.has_feature(DisplayServer.FEATURE_WINDOW_DRAG):
		return STYLE_CUSTOM
	return STYLE_NATIVE


func _apply_style(w: Window) -> void:
	# project.godot already starts the window this way (so it doesn't
	# flash a frame first); this keeps the flags right if the style fell
	# back to native at run time.
	match style:
		STYLE_MAC:
			w.extend_to_title = true
			_place_mac_buttons()
		STYLE_CUSTOM:
			w.borderless = true
		_:
			if w.borderless and not Engine.is_embedded_in_editor() and DisplayServer.get_name() != "headless":
				w.borderless = false
	if DisplayServer.get_name() != "headless" and not Engine.is_embedded_in_editor():
		w.min_size = MIN_WINDOW_SIZE


## Centres the traffic lights vertically in the header, with the same room
## to their left as above them.
func _place_mac_buttons() -> void:
	var c := int(round(header_height * 0.5))
	DisplayServer.window_set_window_buttons_offset(Vector2i(c, c), get_window().get_window_id())


# --- State ------------------------------------------------------------------

func is_fullscreen() -> bool:
	var m := get_window().mode
	return m == Window.MODE_FULLSCREEN or m == Window.MODE_EXCLUSIVE_FULLSCREEN


func is_maximized() -> bool:
	return get_window().mode == Window.MODE_MAXIMIZED


func is_window_focused() -> bool:
	return get_window().has_focus()


## True when the header must draw its own minimize, maximize and close.
func shows_window_buttons() -> bool:
	return style == STYLE_CUSTOM and not is_fullscreen()


## Room to keep clear at the left of the header (the macOS traffic lights).
func left_inset() -> float:
	if style != STYLE_MAC or is_fullscreen():
		return 0.0
	var m := DisplayServer.window_get_safe_title_margins(get_window().get_window_id())
	return float(m.x) if m.x > 0 else MAC_FALLBACK_INSET


## Room to keep clear at the right of the header (nothing on macOS, where
## the buttons are on the left; custom buttons are drawn by the header).
func right_inset() -> float:
	if style != STYLE_MAC or is_fullscreen():
		return 0.0
	return float(DisplayServer.window_get_safe_title_margins(get_window().get_window_id()).y)


func _refresh() -> void:
	var show := style == STYLE_CUSTOM and get_window().mode == Window.MODE_WINDOWED
	for h in _handles:
		h.visible = show
	changed.emit()


# --- Actions ----------------------------------------------------------------

## A drag from empty header space: the system moves the window, so snapping
## to screen edges and moving between screens and spaces work as usual.
func begin_window_drag() -> void:
	if style == STYLE_NATIVE or is_fullscreen():
		return
	get_window().start_drag()


## A double-click on empty header space does what a title bar does.
func header_double_clicked() -> void:
	if style == STYLE_NATIVE:
		return
	if style == STYLE_MAC:
		# Follows System Settings > Desktop & Dock > "Double-click a
		# window's title bar to": zoom, minimize or do nothing.
		if DisplayServer.window_maximize_on_title_dbl_click():
			toggle_maximize()
		elif DisplayServer.window_minimize_on_title_dbl_click():
			minimize()
	elif not is_fullscreen():
		toggle_maximize()


func minimize() -> void:
	get_window().mode = Window.MODE_MINIMIZED


func toggle_maximize() -> void:
	var w := get_window()
	if is_fullscreen():
		return
	w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_MAXIMIZED else Window.MODE_MAXIMIZED


func toggle_fullscreen() -> void:
	if Engine.is_embedded_in_editor():
		return
	var w := get_window()
	if is_fullscreen():
		w.mode = _mode_before_fullscreen
	else:
		_mode_before_fullscreen = Window.MODE_MAXIMIZED if w.mode == Window.MODE_MAXIMIZED else Window.MODE_WINDOWED
		w.mode = Window.MODE_FULLSCREEN


func request_close() -> void:
	close_requested.emit()


# --- Resize handles (custom style) ------------------------------------------

func _build_handles() -> void:
	var specs := [
		# edge, cursor, anchors (left, top, right, bottom), offsets
		[DisplayServer.WINDOW_EDGE_TOP, CURSOR_VSIZE, [0, 0, 1, 0], [CORNER, 0, -CORNER, EDGE]],
		[DisplayServer.WINDOW_EDGE_BOTTOM, CURSOR_VSIZE, [0, 1, 1, 1], [CORNER, -EDGE, -CORNER, 0]],
		[DisplayServer.WINDOW_EDGE_LEFT, CURSOR_HSIZE, [0, 0, 0, 1], [0, CORNER, EDGE, -CORNER]],
		[DisplayServer.WINDOW_EDGE_RIGHT, CURSOR_HSIZE, [1, 0, 1, 1], [-EDGE, CORNER, 0, -CORNER]],
		[DisplayServer.WINDOW_EDGE_TOP_LEFT, CURSOR_FDIAGSIZE, [0, 0, 0, 0], [0, 0, CORNER, EDGE]],
		[DisplayServer.WINDOW_EDGE_TOP_LEFT, CURSOR_FDIAGSIZE, [0, 0, 0, 0], [0, 0, EDGE, CORNER]],
		[DisplayServer.WINDOW_EDGE_TOP_RIGHT, CURSOR_BDIAGSIZE, [1, 0, 1, 0], [-CORNER, 0, 0, EDGE]],
		[DisplayServer.WINDOW_EDGE_TOP_RIGHT, CURSOR_BDIAGSIZE, [1, 0, 1, 0], [-EDGE, 0, 0, CORNER]],
		[DisplayServer.WINDOW_EDGE_BOTTOM_LEFT, CURSOR_BDIAGSIZE, [0, 1, 0, 1], [0, -EDGE, CORNER, 0]],
		[DisplayServer.WINDOW_EDGE_BOTTOM_LEFT, CURSOR_BDIAGSIZE, [0, 1, 0, 1], [0, -CORNER, EDGE, 0]],
		[DisplayServer.WINDOW_EDGE_BOTTOM_RIGHT, CURSOR_FDIAGSIZE, [1, 1, 1, 1], [-CORNER, -EDGE, 0, 0]],
		[DisplayServer.WINDOW_EDGE_BOTTOM_RIGHT, CURSOR_FDIAGSIZE, [1, 1, 1, 1], [-EDGE, -CORNER, 0, 0]],
	]
	for spec in specs:
		var h := Control.new()
		h.name = "ResizeHandle"
		h.mouse_filter = MOUSE_FILTER_STOP
		h.mouse_default_cursor_shape = spec[1]
		h.anchor_left = spec[2][0]
		h.anchor_top = spec[2][1]
		h.anchor_right = spec[2][2]
		h.anchor_bottom = spec[2][3]
		h.offset_left = spec[3][0]
		h.offset_top = spec[3][1]
		h.offset_right = spec[3][2]
		h.offset_bottom = spec[3][3]
		var edge: int = spec[0]
		h.gui_input.connect(func(event: InputEvent):
			var mb := event as InputEventMouseButton
			if mb and mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				h.accept_event()
				get_window().start_resize(edge))
		add_child(h)
		_handles.append(h)


func resize_handle_count() -> int:
	return _handles.size()
